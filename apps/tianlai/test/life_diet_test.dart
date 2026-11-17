import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/diet_recognition.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

/// 假的识别适配层：证明「换实现即接线」，本轮默认实现不会调用任何外部模型。
class _FakeRecognition implements DietRecognition {
  _FakeRecognition(this.outcome);

  final DietRecognitionOutcome outcome;
  int calls = 0;
  String? lastPath;

  @override
  Future<DietRecognitionOutcome> suggest({
    required String photoPath,
    required DateTime eatenAt,
  }) async {
    calls++;
    lastPath = photoPath;
    return outcome;
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  late LifeStore store;
  late Directory originals;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-diet-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfi,
    );
    store = LifeStore.of(repository);
    originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  /// 模拟系统选择器的行为：把同一张照片复制成新的唯一文件名。
  Future<MediaAttachment> pickedPhoto(String fileName, List<int> bytes) async {
    final file = File(path.join(originals.path, fileName))
      ..writeAsBytesSync(bytes);
    return MediaAttachment(
      id: 'pick-$fileName',
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      bytes: bytes.length,
      sha256: sha256.convert(bytes).toString(),
      displayName: fileName,
      path: file.path,
      sourceUri: null,
      width: 10,
      height: 10,
      durationMs: 0,
    );
  }

  test('照片落盘：文件名不重复，内容相同的只保留一份原件', () async {
    final first = await pickedPhoto('lunch-a.jpg', [1, 2, 3, 4]);
    final kept = await store.keepPhoto(first);
    expect(kept.reused, isFalse);
    expect(File(kept.media.path).existsSync(), isTrue);
    expect(kept.media.id, first.id);

    // 同一张照片再选一次：新的副本被丢弃，引用第一次的原件。
    final again = await pickedPhoto('lunch-b.jpg', [1, 2, 3, 4]);
    final reused = await store.keepPhoto(again);
    expect(reused.reused, isTrue);
    expect(reused.media.id, kept.media.id);
    expect(reused.media.path, kept.media.path);
    expect(File(again.path).existsSync(), isFalse);
    expect(File(kept.media.path).existsSync(), isTrue);

    final rows = await repository.database.query(
      'media_originals',
      where: 'kind = ?',
      whereArgs: ['image'],
    );
    expect(rows.length, 1);

    // 内容不同的照片另存一份，不覆盖原件。
    final other = await pickedPhoto('dinner.jpg', [9, 9, 9]);
    final keptOther = await store.keepPhoto(other);
    expect(keptOther.reused, isFalse);
    expect(keptOther.media.id, isNot(kept.media.id));
    expect(File(kept.media.path).existsSync(), isTrue);
  });

  test('用同一个 ID 再落盘会失败，不会覆盖已有原件', () async {
    final first = await pickedPhoto('lunch.jpg', [5, 6, 7]);
    await store.keepPhoto(first);
    final conflicting = MediaAttachment(
      id: first.id,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      bytes: 3,
      sha256: sha256.convert([7, 7, 7]).toString(),
      displayName: 'lunch.jpg',
      path: (File(
        path.join(originals.path, 'other.jpg'),
      )..writeAsBytesSync([7, 7, 7])).path,
      sourceUri: null,
      width: 10,
      height: 10,
      durationMs: 0,
    );
    await expectLater(
      store.keepPhoto(conflicting),
      throwsA(isA<DatabaseException>()),
    );
    final rows = await repository.database.query('media_originals');
    expect(rows.length, 1);
    expect(File(rows.single['path'] as String).readAsBytesSync(), [5, 6, 7]);
  });

  test('没有菜名只有照片时记为未识别，不计入今日汇总', () async {
    final day = DateTime(2026, 11, 16);
    final kept = await store.keepPhoto(
      await pickedPhoto('plate.jpg', [1, 1, 1]),
    );
    final entry = await store.addDiet(
      eatenAt: DateTime(2026, 11, 16, 12, 10),
      mediaId: kept.media.id,
    );
    expect(entry.status, DietRecognitionStatus.unrecognized);
    expect(entry.name, isEmpty);
    expect(entry.label, '未识别照片');

    final summary = await store.dietSummary(day);
    expect(summary.counted, 0);
    expect(summary.pending, 0);
    expect(summary.unrecognized, 1);
    expect(summary.hasUnconfirmed, isTrue);

    // 补上菜名并确认后才计入。
    await store.updateDiet(entry.id, name: '番茄炒蛋');
    final confirmed = await store.confirmDiet(entry.id);
    expect(confirmed.status, DietRecognitionStatus.confirmed);
    expect((await store.dietSummary(day)).counted, 1);
    expect((await store.dietSummary(day)).unrecognized, 0);
  });

  test('空条目既没有照片也没有菜名时直接拒绝', () async {
    await expectLater(
      store.addDiet(eatenAt: DateTime(2026, 11, 16, 9)),
      throwsA(
        isA<RecordConflict>().having(
          (error) => error.message,
          'message',
          contains('照片'),
        ),
      ),
    );
  });

  test('确认之后仍然可以改，且每次修改都保留旧值', () async {
    final entry = await store.addDiet(
      eatenAt: DateTime(2026, 11, 16, 12),
      name: '番茄炒蛋',
      portion: '一小碗',
      calories: 260,
    );
    expect(entry.status, DietRecognitionStatus.confirmed);

    await store.updateDiet(
      entry.id,
      name: '番茄炒蛋盖饭',
      portion: '一大盘',
      clearCalories: true,
    );
    final revisions = await store.dietRevisions(entryId: entry.id);
    final fields = revisions.map((revision) => revision.field).toList();
    expect(fields, containsAll(<String>['name', 'portion', 'calories']));
    final nameRevision = revisions.firstWhere(
      (revision) => revision.field == 'name',
    );
    expect(nameRevision.oldValue, '番茄炒蛋');
    expect(nameRevision.newValue, '番茄炒蛋盖饭');
    expect(nameRevision.fieldLabel, '菜名');
    expect(nameRevision.changeLabel, '菜名：番茄炒蛋 → 番茄炒蛋盖饭');

    final dayRevisions = await store.dietRevisions(day: DateTime(2026, 11, 16));
    expect(dayRevisions.length, revisions.length);
  });

  test('删除条目只删记录与修订，不删照片原件', () async {
    final kept = await store.keepPhoto(
      await pickedPhoto('keep.jpg', [4, 4, 4]),
    );
    final entry = await store.addDiet(
      eatenAt: DateTime(2026, 11, 16, 19),
      name: '小米粥',
      mediaId: kept.media.id,
    );
    await store.updateDiet(entry.id, name: '小米南瓜粥');

    await store.deleteDiet(entry.id);
    expect(await store.dietFor(DateTime(2026, 11, 16)), isEmpty);
    expect(await store.dietRevisions(entryId: entry.id), isEmpty);
    expect(File(kept.media.path).existsSync(), isTrue);
    final media = await repository.database.query(
      'media_originals',
      where: 'id = ?',
      whereArgs: [kept.media.id],
    );
    expect(media.length, 1);
  });

  test('未配置模型时识别只回一句状态，不改动照片和菜名', () async {
    final kept = await store.keepPhoto(
      await pickedPhoto('noodle.jpg', [2, 2, 2]),
    );
    final entry = await store.addDiet(
      eatenAt: DateTime(2026, 11, 16, 12),
      name: '面',
      mediaId: kept.media.id,
    );
    final result = await store.recognizeDiet(entry);
    expect(result.outcome.state, DietRecognitionState.notConfigured);
    expect(result.outcome.suggestion, isNull);
    expect(result.outcome.message, contains('配置'));
    expect(result.entry.id, entry.id);
    expect(result.entry.name, '面');
    expect(result.entry.status, DietRecognitionStatus.confirmed);
    expect(result.entry.media!.id, kept.media.id);
  });

  test('换了识别实现后，候选写成待确认，确认后才计入', () async {
    final kept = await store.keepPhoto(
      await pickedPhoto('photo-only.jpg', [3, 3, 3]),
    );
    final entry = await store.addDiet(
      eatenAt: DateTime(2026, 11, 16, 12),
      mediaId: kept.media.id,
    );
    expect(entry.status, DietRecognitionStatus.unrecognized);

    final fake = _FakeRecognition(
      const DietRecognitionOutcome(
        state: DietRecognitionState.suggested,
        message: '识别到一个候选，请你核对。',
        suggestion: DietSuggestion(name: '番茄炒蛋', portion: '一小碗', calories: 260),
      ),
    );
    final recognizing = LifeStore(
      repository.database,
      repository.attachments,
      recognition: fake,
    );

    final result = await recognizing.recognizeDiet(entry);
    expect(fake.calls, 1);
    expect(fake.lastPath, kept.media.path);
    expect(result.outcome.state, DietRecognitionState.suggested);
    expect(result.entry.status, DietRecognitionStatus.pending);
    expect(result.entry.name, '番茄炒蛋');
    expect(result.entry.portion, '一小碗');
    expect(result.entry.calories, 260);

    final pendingSummary = await recognizing.dietSummary(
      DateTime(2026, 11, 16),
    );
    expect(pendingSummary.counted, 0);
    expect(pendingSummary.pending, 1);

    final statusRevision = (await recognizing.dietRevisions(
      entryId: entry.id,
    )).firstWhere((revision) => revision.field == 'status');
    expect(statusRevision.oldValue, '未识别');
    expect(statusRevision.newValue, '待确认');

    final confirmed = await recognizing.confirmDiet(entry.id);
    expect(confirmed.status, DietRecognitionStatus.confirmed);
    expect((await recognizing.dietSummary(DateTime(2026, 11, 16))).counted, 1);
  });

  test('没有照片的条目识别时给出可操作说明', () async {
    final entry = await store.addDiet(
      eatenAt: DateTime(2026, 11, 16, 12),
      name: '白粥',
    );
    final result = await store.recognizeDiet(entry);
    expect(result.outcome.state, DietRecognitionState.unavailable);
    expect(result.outcome.message, contains('照片'));
    expect(result.entry.status, DietRecognitionStatus.confirmed);
  });

  test('v10 库升级到 v11：旧 manual 变成未识别，条目与照片不变', () async {
    await repository.close();
    final legacyPath = path.join(temporary.path, 'v10.sqlite');
    final legacy = await databaseFactoryFfi.openDatabase(
      legacyPath,
      options: OpenDatabaseOptions(
        version: 10,
        onCreate: (database, version) async {
          await database.execute(
            '''CREATE TABLE media_originals (
            id TEXT PRIMARY KEY, path TEXT NOT NULL UNIQUE, kind TEXT NOT NULL,
            mime TEXT NOT NULL, bytes INTEGER NOT NULL, sha256 TEXT NOT NULL,
            duration_ms INTEGER NOT NULL, created_at INTEGER NOT NULL,
            display_name TEXT NOT NULL DEFAULT '', source_uri TEXT,
            width INTEGER NOT NULL DEFAULT 0, height INTEGER NOT NULL DEFAULT 0)''',
          );
          await database.execute('''CREATE TABLE life_daily_metrics (
            day INTEGER PRIMARY KEY,
            weight_kg REAL, weight_source TEXT, weight_updated_at INTEGER,
            weight_manual_edited INTEGER NOT NULL DEFAULT 0,
            steps INTEGER, steps_source TEXT, steps_updated_at INTEGER,
            steps_manual_edited INTEGER NOT NULL DEFAULT 0,
            systolic INTEGER, diastolic INTEGER, pulse INTEGER,
            blood_pressure_source TEXT, blood_pressure_updated_at INTEGER,
            blood_pressure_manual_edited INTEGER NOT NULL DEFAULT 0,
            note TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''');
          await database.execute(
            '''CREATE TABLE life_metric_revisions (
            id TEXT PRIMARY KEY, day INTEGER NOT NULL,
            metric TEXT NOT NULL, action TEXT NOT NULL,
            old_value TEXT, new_value TEXT NOT NULL,
            old_source TEXT, source TEXT NOT NULL, revised_at INTEGER NOT NULL)''',
          );
          await database.execute('''CREATE TABLE life_diet_entries (
            id TEXT PRIMARY KEY, day INTEGER NOT NULL, eaten_at INTEGER NOT NULL,
            meal TEXT NOT NULL, media_id TEXT REFERENCES media_originals(id),
            name TEXT NOT NULL, portion TEXT NOT NULL DEFAULT '',
            calories INTEGER,
            recognition_status TEXT NOT NULL
              CHECK(recognition_status IN ('manual', 'pending', 'confirmed')),
            source TEXT NOT NULL, created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL)''');
          final day = DateTime(2026, 11, 16).millisecondsSinceEpoch;
          await database.insert('media_originals', {
            'id': 'v10-photo',
            'path': path.join(originals.path, 'v10.jpg'),
            'kind': 'image',
            'mime': 'image/jpeg',
            'bytes': 3,
            'sha256': 'abc',
            'duration_ms': 0,
            'created_at': day,
            'display_name': 'v10.jpg',
          });
          await database.insert('life_diet_entries', {
            'id': 'v10-manual',
            'day': day,
            'eaten_at': day + 12 * 3600000,
            'meal': 'lunch',
            'media_id': 'v10-photo',
            'name': '手填的午饭',
            'portion': '一碗',
            'calories': 300,
            'recognition_status': 'manual',
            'source': 'manual',
            'created_at': day,
            'updated_at': day,
          });
          await database.insert('life_diet_entries', {
            'id': 'v10-pending',
            'day': day,
            'eaten_at': day + 13 * 3600000,
            'meal': 'lunch',
            'media_id': null,
            'name': '待确认的加餐',
            'portion': '',
            'calories': null,
            'recognition_status': 'pending',
            'source': 'aiRecognition',
            'created_at': day,
            'updated_at': day,
          });
        },
      ),
    );
    await legacy.close();
    // v10 里引用的照片原件仍在磁盘上，升级后仍能解析到。
    File(path.join(originals.path, 'v10.jpg')).writeAsBytesSync([1, 2, 3]);

    repository = await RecordRepository.open(
      legacyPath,
      factory: databaseFactoryFfi,
    );
    store = LifeStore.of(repository);

    expect(
      await repository.database.getVersion(),
      RecordRepository.schemaVersion,
    );
    final entries = await store.dietFor(DateTime(2026, 11, 16));
    expect(entries.length, 2);
    final manual = entries.firstWhere((entry) => entry.id == 'v10-manual');
    expect(manual.status, DietRecognitionStatus.unrecognized);
    expect(manual.name, '手填的午饭');
    expect(manual.portion, '一碗');
    expect(manual.calories, 300);
    expect(manual.media!.id, 'v10-photo');
    final pending = entries.firstWhere((entry) => entry.id == 'v10-pending');
    expect(pending.status, DietRecognitionStatus.pending);

    await store.updateDiet(manual.id, name: '确认后的午饭');
    expect(await store.dietRevisions(entryId: manual.id), hasLength(1));
    expect(await store.confirmDiet(manual.id), isNotNull);
    expect((await store.dietSummary(DateTime(2026, 11, 16))).counted, 1);
  });
}
