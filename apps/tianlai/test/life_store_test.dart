import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

/// 模拟一个已经接入的步数来源，用来验证「自动数据不覆盖手动值」的规则。
class _FakeStepsSource implements LifeAutomaticSource {
  _FakeStepsSource({required this.sample});

  final LifeMetricSample? sample;

  @override
  LifeMetricKind get kind => LifeMetricKind.steps;

  @override
  LifeMetricSource get source => LifeMetricSource.healthConnect;

  @override
  Future<LifeSourceReading> readToday(DateTime day) async => LifeSourceReading(
    kind: kind,
    source: source,
    state: sample == null
        ? LifeSourceState.notConnected
        : LifeSourceState.connected,
    message: sample == null ? '没有读到步数' : '读到今天的步数',
    sample: sample,
  );
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late String databasePath;
  late RecordRepository repository;
  late LifeStore store;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-life-');
    databasePath = path.join(temporary.path, 'records.sqlite');
    repository = await RecordRepository.open(
      databasePath,
      factory: databaseFactoryFfi,
    );
    store = LifeStore.of(repository);
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test('生活本地写入与白名单快照一起提交，重复和回滚不会多发', () async {
    final day = DateTime(2026, 12, 8);
    await store.saveNote(day, '私有备注');
    await store.saveWeight(day, 66.5);
    await store.saveWeight(day, 66.5);
    await store.saveSteps(day, 4821);
    await store.saveBloodPressure(day, systolic: 120, diastolic: 80);
    final entry = await store.addDiet(
      eatenAt: day,
      name: '米饭',
      status: DietRecognitionStatus.pending,
    );
    await store.updateDiet(entry.id, portion: '一碗');
    await store.confirmDiet(entry.id);
    final ops = await repository.sync.pending();
    expect(ops.length, 6);
    final meals = ops.where((op) => op.entityId == entry.id).toList()
      ..sort((a, b) => a.localRevision!.compareTo(b.localRevision!));
    expect(meals.map((op) => op.baseRevision), [null, 1, 2]);
    final last = jsonDecode(meals.last.payload) as Map;
    expect(last['parent_operation_id'], meals[1].operationId);
    expect(last['data']['recognition_status'], 'confirmed');
    for (final op in ops) {
      expect(op.payload, isNot(contains('私有备注')));
      expect(op.payload, isNot(contains('media_id')));
      expect(op.payload, isNot(contains('path')));
    }
    await repository.database.execute(
      '''CREATE TRIGGER reject_outbox BEFORE INSERT ON sync_operations
        BEGIN SELECT RAISE(ABORT, 'test rollback'); END''',
    );
    await expectLater(
      store.saveSteps(day, 99),
      throwsA(isA<DatabaseException>()),
    );
    expect((await store.day(day))!.steps!.value, 4821);
    expect((await repository.sync.pending()).length, 6);
  });

  test('v9 数据库升级到 v11：新增生活表且旧记录无损', () async {
    await repository.close();
    final legacyPath = path.join(temporary.path, 'legacy.sqlite');
    final legacy = await databaseFactoryFfi.openDatabase(
      legacyPath,
      options: OpenDatabaseOptions(
        version: 9,
        onCreate: (database, version) async {
          await database.execute('''CREATE TABLE entries (
            id TEXT PRIMARY KEY, parent_id TEXT REFERENCES entries(id),
            created_at INTEGER NOT NULL, occurred_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL, revision INTEGER NOT NULL,
            title TEXT NOT NULL, body TEXT NOT NULL,
            for_xiaotong INTEGER NOT NULL CHECK(for_xiaotong IN (0, 1)),
            allow_ai INTEGER NOT NULL CHECK(allow_ai IN (0, 1)),
            song_id TEXT, song_json TEXT,
            album_photo_id TEXT)''');
          await database.execute('''CREATE TABLE revisions (
            entry_id TEXT NOT NULL, number INTEGER NOT NULL,
            title TEXT NOT NULL, body TEXT NOT NULL, saved_at INTEGER NOT NULL,
            for_xiaotong INTEGER NOT NULL, allow_ai INTEGER NOT NULL,
            occurred_at INTEGER NOT NULL, PRIMARY KEY(entry_id, number))''');
          // Version 9 already supported recording segments and attachments.
          await RecordingStore.createSchema(database);
          await database.insert('entries', {
            'id': 'legacy-entry',
            'parent_id': null,
            'created_at': DateTime(2026, 11, 1).millisecondsSinceEpoch,
            'occurred_at': DateTime(2026, 11, 1).millisecondsSinceEpoch,
            'updated_at': DateTime(2026, 11, 1).millisecondsSinceEpoch,
            'revision': 1,
            'title': '',
            'body': '升级前的记录',
            'for_xiaotong': 1,
            'allow_ai': 1,
          });
        },
      ),
    );
    await legacy.close();

    repository = await RecordRepository.open(
      legacyPath,
      factory: databaseFactoryFfi,
    );
    store = LifeStore.of(repository);

    expect(
      await repository.database.getVersion(),
      RecordRepository.schemaVersion,
    );
    final entries = await repository.list();
    expect(entries.single.body, '升级前的记录');
    final tables = await repository.database.query(
      'sqlite_master',
      where: "type = 'table' AND name LIKE 'life_%'",
    );
    expect(
      tables.map((row) => row['name']).toList(),
      containsAll(<String>[
        'life_daily_metrics',
        'life_metric_revisions',
        'life_diet_entries',
      ]),
    );
    expect(await store.day(DateTime(2026, 11, 1)), isNull);
    final written = await store.saveWeight(DateTime(2026, 11, 1), 66.5);
    expect(written.written, isTrue);
  });

  test('v1 库直接升级到 v11：提前返回的分支也会补齐生活表', () async {
    await repository.close();
    final legacyPath = path.join(temporary.path, 'v1.sqlite');
    final legacy = await databaseFactoryFfi.openDatabase(
      legacyPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (database, version) async {
          await database.execute('''CREATE TABLE entries (
            id TEXT PRIMARY KEY, parent_id TEXT,
            created_at INTEGER NOT NULL, occurred_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL, revision INTEGER NOT NULL,
            title TEXT NOT NULL, body TEXT NOT NULL,
            for_xiaotong INTEGER NOT NULL, allow_ai INTEGER NOT NULL,
            song_id TEXT, song_json TEXT)''');
          await database.execute('''CREATE TABLE revisions (
            entry_id TEXT NOT NULL, number INTEGER NOT NULL,
            title TEXT NOT NULL, body TEXT NOT NULL, saved_at INTEGER NOT NULL,
            for_xiaotong INTEGER NOT NULL, allow_ai INTEGER NOT NULL,
            occurred_at INTEGER NOT NULL, PRIMARY KEY(entry_id, number))''');
          await database.execute('''CREATE TABLE operations (
            id TEXT PRIMARY KEY, payload TEXT NOT NULL,
            entry_id TEXT NOT NULL, revision INTEGER NOT NULL)''');
          await database.execute('''CREATE TABLE drafts (
            id TEXT PRIMARY KEY, scope TEXT UNIQUE NOT NULL,
            payload TEXT NOT NULL)''');
          await database.insert('entries', {
            'id': 'first-version-entry',
            'parent_id': null,
            'created_at': DateTime(2026, 10, 1).millisecondsSinceEpoch,
            'occurred_at': DateTime(2026, 10, 1).millisecondsSinceEpoch,
            'updated_at': DateTime(2026, 10, 1).millisecondsSinceEpoch,
            'revision': 1,
            'title': '',
            'body': '第一版的记录',
            'for_xiaotong': 1,
            'allow_ai': 1,
          });
        },
      ),
    );
    await legacy.close();

    repository = await RecordRepository.open(
      legacyPath,
      factory: databaseFactoryFfi,
    );
    store = LifeStore.of(repository);

    expect(
      await repository.database.getVersion(),
      RecordRepository.schemaVersion,
    );
    expect((await repository.list()).single.body, '第一版的记录');
    final result = await store.saveSteps(DateTime(2026, 11, 15), 1200);
    expect(result.written, isTrue);
    expect((await store.day(DateTime(2026, 11, 15)))!.steps!.value, 1200);
  });

  test('今日录入整笔回滚，重试保留表单打开后同步的未修改字段', () async {
    final day = DateTime(2026, 11, 29, 18);
    await store.saveSteps(day, 5000, source: LifeMetricSource.healthConnect);
    final initial = (await store.day(day))!;
    await store.saveSteps(day, 6000, source: LifeMetricSource.healthConnect);
    await store.saveBloodPressure(day, systolic: 116, diastolic: 74, pulse: 68);
    await repository.database.execute('''CREATE TRIGGER fail_daily_meal
      BEFORE INSERT ON life_diet_entries
      BEGIN SELECT RAISE(ABORT, 'test meal failure'); END''');
    Future<void> save() => store.saveDailyEntry(
      initial: initial,
      weight: 68.4,
      steps: 5000,
      pressure: const LifeBloodPressure(systolic: 118, diastolic: 76),
      meal: '  番茄炒蛋  ',
      eatenAt: day,
    );
    await expectLater(save(), throwsA(isA<DatabaseException>()));
    final rolledBack = (await store.day(day))!;
    expect(rolledBack.weight, isNull);
    expect(rolledBack.bloodPressure?.value.valueLabel, '116/74');
    expect(
      await store.revisions(day: day, metric: LifeMetricKind.weight),
      isEmpty,
    );
    expect(await store.dietFor(day), isEmpty);

    await repository.database.execute('DROP TRIGGER fail_daily_meal');
    await save();
    final written = (await store.day(day))!;
    expect(written.steps?.value, 6000);
    expect(written.steps?.source, LifeMetricSource.healthConnect);
    expect(written.weight?.value, 68.4);
    expect(written.bloodPressure?.value.valueLabel, '118/76');
    expect(written.bloodPressure?.value.pulse, 68);
    expect((await store.dietFor(day)).single.name, '番茄炒蛋');
  });

  test('同一天只保留一条数值，修改保留旧值与来源', () async {
    final day = DateTime(2026, 11, 15, 21, 30);
    final first = await store.saveWeight(day, 68.4);
    expect(first.written, isTrue);
    expect(first.metrics.weight!.value, 68.4);
    expect(first.metrics.weight!.source, LifeMetricSource.manual);
    expect(first.metrics.weight!.manualEdited, isTrue);
    expect(first.metrics.day, DateTime(2026, 11, 15));

    final repeated = await store.saveWeight(DateTime(2026, 11, 15, 7), 68.4);
    expect(repeated.written, isFalse);
    final rows = await repository.database.query('life_daily_metrics');
    expect(rows.length, 1);

    final second = await store.saveWeight(DateTime(2026, 11, 15), 69.0);
    expect(second.written, isTrue);
    expect(second.metrics.weight!.value, 69.0);

    final revisions = await store.revisions(day: day);
    expect(revisions.length, 2);
    expect(revisions.first.isUpdate, isTrue);
    expect(revisions.first.oldValue, '68.4 kg');
    expect(revisions.first.newValue, '69.0 kg');
    expect(revisions.first.source, LifeMetricSource.manual);
    expect(revisions.last.isUpdate, isFalse);
  });

  test('步数与血压各自独立记录，来源与时间都会写下', () async {
    final day = DateTime(2026, 11, 15);
    await store.saveSteps(day, 7200);
    final pressure = await store.saveBloodPressure(
      day,
      systolic: 120,
      diastolic: 80,
      pulse: 72,
    );
    expect(pressure.metrics.bloodPressure!.value.systolic, 120);
    expect(pressure.metrics.bloodPressure!.value.pulse, 72);
    expect(pressure.metrics.bloodPressure!.value.label, '120/80 · 72 次/分');

    final row = (await store.day(day))!;
    expect(row.steps!.value, 7200);
    expect(row.steps!.source, LifeMetricSource.manual);
    expect(row.weight, isNull);
    expect(row.hasNumbers, isTrue);
  });

  test('越界数值被拒绝，库里不留半条记录', () async {
    final day = DateTime(2026, 11, 15);
    await expectLater(
      store.saveWeight(day, 19.9),
      throwsA(
        isA<RecordConflict>().having(
          (error) => error.message,
          'message',
          contains('20–300'),
        ),
      ),
    );
    await expectLater(
      store.saveSteps(day, 100001),
      throwsA(isA<RecordConflict>()),
    );
    await expectLater(
      store.saveBloodPressure(day, systolic: 70, diastolic: 90),
      throwsA(isA<RecordConflict>()),
    );
    await expectLater(
      store.saveBloodPressure(day, systolic: 120),
      throwsA(isA<RecordConflict>()),
    );
    expect(await store.day(day), isNull);
  });

  test('饮食一天多条，照片、份量、热量与识别状态分别保存', () async {
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final imageFile = File(path.join(originals.path, 'lunch.jpg'))
      ..writeAsBytesSync([1, 2, 3]);
    final image = await repository.attachments.registerCopied(
      id: 'diet-image',
      filePath: imageFile.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: '午餐.jpg',
      width: 10,
      height: 10,
      durationMs: 0,
    );
    final day = DateTime(2026, 11, 15);
    final lunch = await store.addDiet(
      eatenAt: DateTime(2026, 11, 15, 12, 30),
      name: '番茄炒蛋',
      portion: '一小碗',
      calories: 260,
      mediaId: image.id,
    );
    expect(lunch.meal, DietMeal.lunch);
    expect(lunch.media!.path, image.path);
    expect(lunch.status, DietRecognitionStatus.confirmed);

    final dinner = await store.addDiet(
      eatenAt: DateTime(2026, 11, 15, 19, 10),
      name: '小米粥',
    );
    expect(dinner.meal, DietMeal.dinner);
    expect(dinner.media, isNull);

    final summary = await store.dietSummary(day);
    expect(summary.counted, 2);
    expect(summary.pending, 0);
    expect(summary.latest!.id, dinner.id);
    expect((await store.dietFor(day)).length, 2);

    final edited = await store.updateDiet(
      lunch.id,
      name: '番茄炒蛋盖饭',
      portion: '一大盘',
      clearCalories: true,
    );
    expect(edited.name, '番茄炒蛋盖饭');
    expect(edited.calories, isNull);
    expect(edited.media!.id, image.id);

    await store.deleteDiet(dinner.id);
    final remaining = await store.dietFor(day);
    expect(remaining.length, 1);
    expect(remaining.single.id, lunch.id);
  });

  test('识别结果待确认时不计入今日汇总', () async {
    final day = DateTime(2026, 11, 15);
    final pending = await store.addDiet(
      eatenAt: DateTime(2026, 11, 15, 8, 3),
      name: '待确认的早餐',
      status: DietRecognitionStatus.pending,
      source: LifeMetricSource.aiRecognition,
    );
    final summary = await store.dietSummary(day);
    expect(summary.counted, 0);
    expect(summary.pending, 1);
    // 最近一条仍然可展示，但未确认的条目不算「已计入」。
    expect(summary.latest!.id, pending.id);

    await store.updateDiet(
      pending.id,
      name: '豆浆和鸡蛋',
      status: DietRecognitionStatus.confirmed,
    );
    final confirmed = await store.dietSummary(day);
    expect(confirmed.counted, 1);
    expect(confirmed.pending, 0);
    expect(confirmed.latest!.name, '豆浆和鸡蛋');
  });

  test('数据在关闭并重新打开数据库后仍然存在', () async {
    final day = DateTime(2026, 11, 15);
    await store.saveWeight(day, 67.8);
    await store.saveSteps(day, 4321);
    await store.saveBloodPressure(day, systolic: 118, diastolic: 76);
    await store.saveNote(day, '  今天走了很久  ');
    await store.addDiet(
      eatenAt: DateTime(2026, 11, 15, 12),
      name: '青菜面',
      portion: '一碗',
    );

    await repository.close();
    repository = await RecordRepository.open(
      databasePath,
      factory: databaseFactoryFfi,
    );
    store = LifeStore.of(repository);

    final restored = (await store.day(day))!;
    expect(restored.weight!.value, 67.8);
    expect(restored.steps!.value, 4321);
    expect(restored.bloodPressure!.value.diastolic, 76);
    expect(restored.note, '今天走了很久');
    expect((await store.dietFor(day)).single.name, '青菜面');
  });

  test('默认没有任何自动来源，读取接口只报告「未接入」', () async {
    final readings = await store.readings(DateTime(2026, 11, 15));
    expect(readings.length, 3);
    for (final reading in readings) {
      expect(reading.state, LifeSourceState.notConnected);
      expect(reading.sample, isNull);
      expect(reading.message, isNotEmpty);
    }
    expect(
      readings.map((reading) => reading.source),
      containsAll(<LifeMetricSource>[
        LifeMetricSource.healthConnect,
        LifeMetricSource.bluetoothScale,
      ]),
    );
  });

  test('自动来源写入后，当天手动修改过的数值不再被覆盖', () async {
    final day = DateTime(2026, 11, 15);
    final fake = _FakeStepsSource(
      sample: LifeMetricSample(
        kind: LifeMetricKind.steps,
        source: LifeMetricSource.healthConnect,
        recordedAt: DateTime(2026, 11, 15, 18),
        steps: 8200,
      ),
    );
    store = LifeStore(
      repository.database,
      repository.attachments,
      sources: LifeSources([fake]),
    );

    final readings = await store.readings(day);
    expect(readings.single.state, LifeSourceState.connected);
    final applied = await store.applyReading(readings.single, day: day);
    expect(applied.written, isTrue);
    expect(applied.metrics.steps!.value, 8200);
    expect(applied.metrics.steps!.source, LifeMetricSource.healthConnect);
    expect(applied.metrics.steps!.manualEdited, isFalse);

    await store.saveSteps(day, 9000);
    final manual = (await store.day(day))!.steps!;
    expect(manual.manualEdited, isTrue);

    final afterManual = await store.applyReading(readings.single, day: day);
    expect(afterManual.written, isFalse);
    expect(afterManual.notice, contains('手动录入'));
    expect((await store.day(day))!.steps!.value, 9000);

    final revisions = await store.revisions(
      day: day,
      metric: LifeMetricKind.steps,
    );
    expect(revisions.length, 2);
    expect(revisions.last.source, LifeMetricSource.healthConnect);
    expect(revisions.first.oldSource, LifeMetricSource.healthConnect);
    expect(revisions.first.source, LifeMetricSource.manual);
  });

  test('按日列表包含饮食条数，按日期升序', () async {
    await store.saveWeight(DateTime(2026, 11, 13), 68.0);
    await store.saveSteps(DateTime(2026, 11, 14), 1200);
    await store.addDiet(eatenAt: DateTime(2026, 11, 14, 12), name: '饺子');
    await store.addDiet(eatenAt: DateTime(2026, 11, 14, 19), name: '粥');

    final history = await store.history(
      days: 30,
      endDay: DateTime(2026, 11, 15),
    );
    expect(history.map((summary) => summary.day).toList(), [
      DateTime(2026, 11, 13),
      DateTime(2026, 11, 14),
    ]);
    expect(history.first.metrics.weight!.value, 68.0);
    expect(history.last.metrics.steps!.value, 1200);
    expect(history.last.dietCount, 2);
    expect(history.last.dietPhotoPath, isNull);
  });

  test('30 天窗口外的数据不会出现在趋势里', () async {
    await store.saveWeight(DateTime(2026, 9, 1), 70.0);
    await store.saveWeight(DateTime(2026, 11, 15), 68.0);
    final history = await store.history(
      days: 30,
      endDay: DateTime(2026, 11, 15),
    );
    expect(history.length, 1);
    expect(history.single.day, DateTime(2026, 11, 15));
  });
}
