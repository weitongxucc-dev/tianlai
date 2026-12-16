import 'dart:io';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../media/attachment_store.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import '../sync/agent_cloud_sync.dart';
import '../sync/local_sync.dart';
import 'diet_recognition.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_validation.dart';

/// 一次数值写入的结果。
///
/// [written] 为 false 有两种正常情况：值没有变化，或者当天已被手动改过、
/// 自动来源不允许覆盖。后一种会带上 [notice]，页面据此提示而不是报错。
class LifeMetricWriteResult {
  const LifeMetricWriteResult({
    required this.metrics,
    required this.written,
    this.notice,
  });

  final LifeDailyMetrics metrics;
  final bool written;
  final String? notice;
}

/// 「生活」模块的数据访问。
///
/// 复用记录库同一个 SQLite 文件（版本 10 起新增三张表），生活变更和同步操作在同一事务提交。
/// 饮食照片复用已有的 media_originals 原件表。
class LifeStore {
  LifeStore(
    this.database,
    this.attachments, {
    this.onChanged,
    this.sources = LifeSources.notConnected,
    this.recognition = const NotConfiguredDietRecognition(),
  });

  /// 从应用唯一的 [RecordRepository] 取得数据库与附件原件目录。
  factory LifeStore.of(
    RecordRepository repository, {
    LifeSources sources = LifeSources.notConnected,
    DietRecognition recognition = const NotConfiguredDietRecognition(),
  }) => LifeStore(
    repository.database,
    repository.attachments,
    sources: sources,
    onChanged: repository.notifyChanged,
    recognition: recognition,
  );

  final Database database;
  final AttachmentStore attachments;
  final LifeSources sources;
  final void Function()? onChanged;

  /// 饮食识别适配层。默认实现只报「未配置」，不会调用任何外部模型。
  final DietRecognition recognition;

  static Future<void> createSchema(DatabaseExecutor database) async {
    await LocalSyncStore.createSchema(database);
    await database.execute('''CREATE TABLE IF NOT EXISTS life_daily_metrics (
      day INTEGER PRIMARY KEY,
      weight_kg REAL, weight_source TEXT, weight_updated_at INTEGER,
      weight_manual_edited INTEGER NOT NULL DEFAULT 0
        CHECK(weight_manual_edited IN (0, 1)),
      steps INTEGER, steps_source TEXT, steps_updated_at INTEGER,
      steps_manual_edited INTEGER NOT NULL DEFAULT 0
        CHECK(steps_manual_edited IN (0, 1)),
      systolic INTEGER, diastolic INTEGER, pulse INTEGER,
      blood_pressure_source TEXT, blood_pressure_updated_at INTEGER,
      blood_pressure_manual_edited INTEGER NOT NULL DEFAULT 0
        CHECK(blood_pressure_manual_edited IN (0, 1)),
      note TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
      CHECK (weight_kg IS NULL OR (weight_kg >= 20 AND weight_kg <= 300)),
      CHECK (weight_source IS NULL
        OR weight_source IN ('manual', 'healthConnect', 'bluetoothScale', 'aiRecognition')),
      CHECK (steps IS NULL OR (steps >= 0 AND steps <= 100000)),
      CHECK (steps_source IS NULL
        OR steps_source IN ('manual', 'healthConnect', 'bluetoothScale', 'aiRecognition')),
      CHECK ((systolic IS NULL) = (diastolic IS NULL)),
      CHECK (systolic IS NULL OR systolic > diastolic),
      CHECK (systolic IS NULL OR (systolic >= 60 AND systolic <= 250)),
      CHECK (diastolic IS NULL OR (diastolic >= 40 AND diastolic <= 160)),
      CHECK (pulse IS NULL OR (pulse >= 30 AND pulse <= 220)),
      CHECK (blood_pressure_source IS NULL
        OR blood_pressure_source IN ('manual', 'healthConnect', 'bluetoothScale', 'aiRecognition'))
    )''');
    await database.execute('''CREATE TABLE IF NOT EXISTS life_metric_revisions (
      id TEXT PRIMARY KEY, day INTEGER NOT NULL,
      metric TEXT NOT NULL CHECK(metric IN ('weight', 'steps', 'bloodPressure')),
      action TEXT NOT NULL CHECK(action IN ('insert', 'update')),
      old_value TEXT, new_value TEXT NOT NULL,
      old_source TEXT, source TEXT NOT NULL, revised_at INTEGER NOT NULL
    )''');
    await database.execute(
      '''CREATE INDEX IF NOT EXISTS life_metric_revisions_day
      ON life_metric_revisions(day, revised_at)''',
    );
    await database.execute('''CREATE TABLE IF NOT EXISTS life_diet_entries (
      id TEXT PRIMARY KEY, day INTEGER NOT NULL, eaten_at INTEGER NOT NULL,
      meal TEXT NOT NULL CHECK(meal IN ('breakfast', 'lunch', 'dinner', 'snack')),
      media_id TEXT REFERENCES media_originals(id),
      name TEXT NOT NULL, portion TEXT NOT NULL DEFAULT '',
      calories INTEGER CHECK(calories IS NULL OR (calories >= 0 AND calories <= 10000)),
      recognition_status TEXT NOT NULL
        CHECK(recognition_status IN ('unrecognized', 'pending', 'confirmed')),
      source TEXT NOT NULL
        CHECK(source IN ('manual', 'healthConnect', 'bluetoothScale', 'aiRecognition')),
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
    )''');
    await database.execute('''CREATE INDEX IF NOT EXISTS life_diet_entries_day
      ON life_diet_entries(day, eaten_at)''');
    await _createDietRevisionSchema(database);
  }

  static Future<void> _createDietRevisionSchema(
    DatabaseExecutor database,
  ) async {
    await database.execute('''CREATE TABLE IF NOT EXISTS life_diet_revisions (
      id TEXT PRIMARY KEY,
      entry_id TEXT NOT NULL REFERENCES life_diet_entries(id) ON DELETE CASCADE,
      day INTEGER NOT NULL,
      field TEXT NOT NULL
        CHECK(field IN ('name', 'portion', 'calories', 'meal', 'status')),
      old_value TEXT, new_value TEXT NOT NULL,
      changed_at INTEGER NOT NULL
    )''');
    await database.execute(
      '''CREATE INDEX IF NOT EXISTS life_diet_revisions_entry
      ON life_diet_revisions(entry_id, changed_at)''',
    );
    await database.execute('''CREATE INDEX IF NOT EXISTS life_diet_revisions_day
      ON life_diet_revisions(day, changed_at)''');
  }

  /// v10 → v11：识别状态从 manual/pending/confirmed 改为
  /// unrecognized/pending/confirmed，并新增饮食修订表。
  ///
  /// 旧值 `manual`（当时表示「用户手填、没走识别」）与新的 `unrecognized` 同义；
  /// SQLite 不能就地修改 CHECK 约束，因此重建这张小表并逐行复制，其他表不动。
  static Future<void> migrateToV11(DatabaseExecutor database) async {
    await LocalSyncStore.createSchema(database);
    final tables = await database.query(
      'sqlite_master',
      columns: ['sql'],
      where: "type = 'table' AND name = 'life_diet_entries'",
    );
    if (tables.isEmpty) {
      // 表还没有建立（例如 v1 直升路径刚补齐生活表），直接按最新结构创建。
      await createSchema(database);
      return;
    }
    final schema = tables.single['sql'] as String? ?? '';
    if (!schema.contains("'unrecognized'")) {
      await database.execute('''CREATE TABLE life_diet_entries_v11 (
        id TEXT PRIMARY KEY, day INTEGER NOT NULL, eaten_at INTEGER NOT NULL,
        meal TEXT NOT NULL CHECK(meal IN ('breakfast', 'lunch', 'dinner', 'snack')),
        media_id TEXT REFERENCES media_originals(id),
        name TEXT NOT NULL, portion TEXT NOT NULL DEFAULT '',
        calories INTEGER CHECK(calories IS NULL OR (calories >= 0 AND calories <= 10000)),
        recognition_status TEXT NOT NULL
          CHECK(recognition_status IN ('unrecognized', 'pending', 'confirmed')),
        source TEXT NOT NULL
          CHECK(source IN ('manual', 'healthConnect', 'bluetoothScale', 'aiRecognition')),
        created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
      )''');
      await database.execute('''INSERT INTO life_diet_entries_v11
        (id, day, eaten_at, meal, media_id, name, portion, calories,
         recognition_status, source, created_at, updated_at)
        SELECT id, day, eaten_at, meal, media_id, name, portion, calories,
          CASE recognition_status
            WHEN 'manual' THEN 'unrecognized'
            ELSE recognition_status END,
          source, created_at, updated_at
        FROM life_diet_entries''');
      await database.execute('DROP TABLE life_diet_entries');
      await database.execute(
        'ALTER TABLE life_diet_entries_v11 RENAME TO life_diet_entries',
      );
      await database.execute('''CREATE INDEX IF NOT EXISTS life_diet_entries_day
        ON life_diet_entries(day, eaten_at)''');
    } else {
      await database.execute('''UPDATE life_diet_entries
        SET recognition_status = 'unrecognized'
        WHERE recognition_status = 'manual' ''');
    }
    await _createDietRevisionSchema(database);
  }

  Future<LifeDailyMetrics?> day(DateTime day) =>
      _readDay(database, lifeDayKey(day));

  Future<LifeMetricWriteResult> _metricTransaction(
    Future<LifeMetricWriteResult> Function(Transaction) save,
  ) async {
    final result = await database.transaction(save);
    if (result.written) onChanged?.call();
    return result;
  }

  /// 写入当天体重。`null` 表示清除当天体重。
  Future<LifeMetricWriteResult> saveWeight(
    DateTime day,
    double? kg, {
    LifeMetricSource source = LifeMetricSource.manual,
  }) => _metricTransaction(
    (transaction) => _saveWeight(transaction, day, kg, source),
  );

  Future<LifeMetricWriteResult> _saveWeight(
    Transaction transaction,
    DateTime day,
    double? kg,
    LifeMetricSource source,
  ) async {
    final dayKey = lifeDayKey(day);
    final value = kg == null ? null : LifeRules.weight(kg);
    final now = DateTime.now();
    final current =
        await _readDay(transaction, dayKey) ??
        LifeDailyMetrics(day: lifeDay(day));
    final previous = current.weight;
    if (source.isAutomatic && (previous?.manualEdited ?? false)) {
      return LifeMetricWriteResult(
        metrics: current,
        written: false,
        notice: _manualNotice(LifeMetricKind.weight),
      );
    }
    final manualEdited = source == LifeMetricSource.manual && value != null;
    final unchanged =
        previous != null &&
        value != null &&
        previous.value == value &&
        previous.source == source &&
        previous.manualEdited == manualEdited;
    if (unchanged || (previous == null && value == null)) {
      return LifeMetricWriteResult(metrics: current, written: false);
    }
    await _writeDay(transaction, dayKey, {
      'weight_kg': value,
      'weight_source': value == null ? null : source.name,
      'weight_updated_at': value == null ? null : now.millisecondsSinceEpoch,
      'weight_manual_edited': manualEdited ? 1 : 0,
    }, now);
    await _enqueueMetric(transaction, dayKey, LifeMetricKind.weight);
    await _recordRevision(
      transaction,
      day: dayKey,
      metric: LifeMetricKind.weight,
      previous: previous?.source,
      oldValue: previous == null ? null : lifeWeightLabel(previous.value),
      newValue: value == null ? '已清除' : lifeWeightLabel(value),
      source: source,
      now: now,
    );
    return LifeMetricWriteResult(
      metrics: (await _readDay(transaction, dayKey)) ?? current,
      written: true,
    );
  }

  /// 写入当天步数。`null` 表示清除当天步数。
  Future<LifeMetricWriteResult> saveSteps(
    DateTime day,
    int? steps, {
    LifeMetricSource source = LifeMetricSource.manual,
  }) => _metricTransaction(
    (transaction) => _saveSteps(transaction, day, steps, source),
  );

  Future<LifeMetricWriteResult> _saveSteps(
    Transaction transaction,
    DateTime day,
    int? steps,
    LifeMetricSource source,
  ) async {
    final dayKey = lifeDayKey(day);
    final value = steps == null ? null : LifeRules.steps(steps);
    final now = DateTime.now();
    final current =
        await _readDay(transaction, dayKey) ??
        LifeDailyMetrics(day: lifeDay(day));
    final previous = current.steps;
    if (source.isAutomatic && (previous?.manualEdited ?? false)) {
      return LifeMetricWriteResult(
        metrics: current,
        written: false,
        notice: _manualNotice(LifeMetricKind.steps),
      );
    }
    final manualEdited = source == LifeMetricSource.manual && value != null;
    final unchanged =
        previous != null &&
        value != null &&
        previous.value == value &&
        previous.source == source &&
        previous.manualEdited == manualEdited;
    if (unchanged || (previous == null && value == null)) {
      return LifeMetricWriteResult(metrics: current, written: false);
    }
    await _writeDay(transaction, dayKey, {
      'steps': value,
      'steps_source': value == null ? null : source.name,
      'steps_updated_at': value == null ? null : now.millisecondsSinceEpoch,
      'steps_manual_edited': manualEdited ? 1 : 0,
    }, now);
    await _enqueueMetric(transaction, dayKey, LifeMetricKind.steps);
    await _recordRevision(
      transaction,
      day: dayKey,
      metric: LifeMetricKind.steps,
      previous: previous?.source,
      oldValue: previous == null ? null : lifeStepsLabel(previous.value),
      newValue: value == null ? '已清除' : lifeStepsLabel(value),
      source: source,
      now: now,
    );
    return LifeMetricWriteResult(
      metrics: (await _readDay(transaction, dayKey)) ?? current,
      written: true,
    );
  }

  /// 写入当天血压。三个参数都为 null 表示清除；心率可选。
  Future<LifeMetricWriteResult> saveBloodPressure(
    DateTime day, {
    int? systolic,
    int? diastolic,
    int? pulse,
    LifeBloodPressure? expected,
    LifeMetricSource source = LifeMetricSource.manual,
  }) => _metricTransaction(
    (transaction) => _saveBloodPressure(
      transaction,
      day,
      systolic,
      diastolic,
      pulse,
      source,
      expected: expected,
    ),
  );

  Future<LifeMetricWriteResult> _saveBloodPressure(
    Transaction transaction,
    DateTime day,
    int? systolic,
    int? diastolic,
    int? pulse,
    LifeMetricSource source, {
    LifeBloodPressure? expected,
  }) async {
    final dayKey = lifeDayKey(day);
    final clearing = systolic == null && diastolic == null && pulse == null;
    if (!clearing && (systolic == null || diastolic == null)) {
      throw const RecordConflict('收缩压和舒张压需要一起填写。');
    }
    final LifeBloodPressure? value = clearing
        ? null
        : LifeBloodPressure(
            systolic: LifeRules.bloodPressure(
              systolic: systolic!,
              diastolic: diastolic!,
              pulse: pulse,
            ).systolic,
            diastolic: diastolic,
            pulse: pulse,
          );
    final now = DateTime.now();
    final current =
        await _readDay(transaction, dayKey) ??
        LifeDailyMetrics(day: lifeDay(day));
    final previous = current.bloodPressure;
    // Pulse and pressure share a row. A pulse edit must never restore an
    // older pressure pair after an intervening update.
    if (expected != null && previous?.value != expected) {
      throw const RecordConflict('这天的血压或心率已有变化，请重新打开记录核对。');
    }
    if (source.isAutomatic && (previous?.manualEdited ?? false)) {
      return LifeMetricWriteResult(
        metrics: current,
        written: false,
        notice: _manualNotice(LifeMetricKind.bloodPressure),
      );
    }
    final manualEdited = source == LifeMetricSource.manual && value != null;
    final unchanged =
        previous != null &&
        value != null &&
        previous.value == value &&
        previous.source == source &&
        previous.manualEdited == manualEdited;
    if (unchanged || (previous == null && value == null)) {
      return LifeMetricWriteResult(metrics: current, written: false);
    }
    await _writeDay(transaction, dayKey, {
      'systolic': value?.systolic,
      'diastolic': value?.diastolic,
      'pulse': value?.pulse,
      'blood_pressure_source': value == null ? null : source.name,
      'blood_pressure_updated_at': value == null
          ? null
          : now.millisecondsSinceEpoch,
      'blood_pressure_manual_edited': manualEdited ? 1 : 0,
    }, now);
    await _enqueueMetric(transaction, dayKey, LifeMetricKind.bloodPressure);
    await _recordRevision(
      transaction,
      day: dayKey,
      metric: LifeMetricKind.bloodPressure,
      previous: previous?.source,
      oldValue: previous?.value.label,
      newValue: value == null ? '已清除' : value.label,
      source: source,
      now: now,
    );
    return LifeMetricWriteResult(
      metrics: (await _readDay(transaction, dayKey)) ?? current,
      written: true,
    );
  }

  /// 一次性保存录入页改过的指标和新增的饮食简记。
  /// 未改动的字段保留数据库当时的值和来源，血压表单只编辑收缩压和舒张压。
  Future<void> saveDailyEntry({
    required LifeDailyMetrics initial,
    required double? weight,
    required int? steps,
    required LifeBloodPressure? pressure,
    required String meal,
    required DateTime eatenAt,
  }) async {
    await database.transaction((transaction) async {
      const source = LifeMetricSource.manual;
      final day = initial.day;
      if (weight != initial.weight?.value) {
        await _saveWeight(transaction, day, weight, source);
      }
      if (steps != initial.steps?.value) {
        await _saveSteps(transaction, day, steps, source);
      }
      final previousPressure = initial.bloodPressure?.value;
      if (pressure?.systolic != previousPressure?.systolic ||
          pressure?.diastolic != previousPressure?.diastolic) {
        final current = pressure == null
            ? null
            : await _readDay(transaction, lifeDayKey(day));
        await _saveBloodPressure(
          transaction,
          day,
          pressure?.systolic,
          pressure?.diastolic,
          current?.bloodPressure?.value.pulse,
          source,
          expected: pressure == null ? previousPressure : null,
        );
      }
      if (meal.trim().isNotEmpty) {
        await _insertDiet(
          transaction,
          eatenAt: eatenAt,
          name: meal,
          source: source,
        );
      }
    });
    onChanged?.call();
  }

  /// 写入一句当天备注。备注是短文本，不进入数值修订记录。
  Future<LifeDailyMetrics> saveNote(DateTime day, String note) async {
    final dayKey = lifeDayKey(day);
    final now = DateTime.now();
    final text = note.trim();
    await database.transaction((transaction) async {
      final current = await _readDay(transaction, dayKey);
      if (current != null && current.note == text) return;
      await _writeDay(transaction, dayKey, {'note': text}, now);
    });
    return (await _readDay(database, dayKey)) ??
        LifeDailyMetrics(day: lifeDay(day));
  }

  /// 自动来源的统一入口：有采样值时按来源写入，没有值时什么都不做。
  ///
  /// 规则（与手动录入的关系）：
  /// - 当天这一项已经手动改过（`manualEdited`）→ 自动数据不覆盖，返回说明；
  /// - 用户之后再手动改 → 永远以用户最后一次值为准，来源回到「手动」；
  /// - 自动数据不符合区间（例如反向血压、两位小数体重）→ 不写入并说明，
  ///   不把越界值塞进库里，也不把异常抛给页面；
  /// - 没有采样值（授权了但没数据、来源未安装）→ 什么都不写，不动已有数值。
  Future<LifeMetricWriteResult> applyReading(
    LifeSourceReading reading, {
    DateTime? day,
  }) async {
    final sample = reading.sample;
    final target = day ?? sample?.recordedAt ?? DateTime.now();
    final current =
        await this.day(target) ?? LifeDailyMetrics(day: lifeDay(target));
    if (sample == null || !reading.state.isConnected) {
      return LifeMetricWriteResult(metrics: current, written: false);
    }
    try {
      return await switch (sample.kind) {
        LifeMetricKind.weight => saveWeight(
          target,
          _roundToOneDecimal(sample.weightKg),
          source: sample.source,
        ),
        LifeMetricKind.steps => saveSteps(
          target,
          sample.steps,
          source: sample.source,
        ),
        LifeMetricKind.bloodPressure => saveBloodPressure(
          target,
          systolic: sample.systolic,
          diastolic: sample.diastolic,
          pulse: sample.pulse,
          source: sample.source,
        ),
      };
    } on RecordConflict catch (conflict) {
      return LifeMetricWriteResult(
        metrics: current,
        written: false,
        notice:
            '自动读取的${sample.kind.label}没有通过校验（${conflict.message}），'
            '没有写入；可以手动录入。',
      );
    }
  }

  /// 自动来源的体重按一位小数取整：设备常给 68.44 这样的值，
  /// 记录规则是一位小数，取整比拒绝更有用。
  static double? _roundToOneDecimal(double? value) =>
      value == null ? null : (value * 10).roundToDouble() / 10;

  /// 今天各项自动来源的实际状态。
  Future<List<LifeSourceReading>> readings(DateTime day) =>
      sources.readings(day);

  /// 页面是否能提供「授权自动来源」入口。
  bool get canRequestSourcePermissions => sources is LifeSourceControls;

  /// 打开系统授权页。没有可授权的来源时什么都不做。
  Future<void> requestSourcePermissions() async {
    final current = sources;
    if (current is LifeSourceControls) {
      await (current as LifeSourceControls).requestPermissions();
    }
  }

  /// 打开系统里管理自动来源的页面（例如撤销 Health Connect 授权）。
  Future<void> openSourceSettings() async {
    final current = sources;
    if (current is LifeSourceControls) {
      await (current as LifeSourceControls).openSystemSettings();
    }
  }

  /// 「自动来源」设置页要用的状态快照；没有可展示的来源时返回 null。
  Future<LifeSourceStatus?> sourceStatus(DateTime day) async {
    final current = sources;
    if (current is LifeSourceStatusProvider) {
      return (current as LifeSourceStatusProvider).status(day);
    }
    return null;
  }

  /// 读取所有自动来源，并把读到的数值按「手动优先」规则写入。
  ///
  /// 没有数据的来源不写 0；当天已有手动修改的数值不会被覆盖，
  /// 被跳过的原因放进 [LifeAutoSyncResult.notices] 供页面提示。
  Future<LifeAutoSyncResult> syncAutomatic(DateTime day) async {
    final readings = await sources.readings(day);
    final notices = <String>[];
    for (final reading in readings) {
      if (reading.sample == null) continue;
      final result = await applyReading(reading, day: day);
      final notice = result.notice;
      if (notice != null) notices.add(notice);
    }
    return LifeAutoSyncResult(readings: readings, notices: notices);
  }

  Future<List<LifeDietEntry>> dietFor(DateTime day) async {
    final rows = await database.query(
      'life_diet_entries',
      where: 'day = ?',
      whereArgs: [lifeDayKey(day)],
      orderBy: 'eaten_at, created_at',
    );
    return Future.wait(rows.map(_dietFromRow));
  }

  Future<LifeDietSummary> dietSummary(DateTime day) async {
    final entries = await dietFor(day);
    final counted = entries
        .where((entry) => entry.status == DietRecognitionStatus.confirmed)
        .length;
    final pending = entries
        .where((entry) => entry.status == DietRecognitionStatus.pending)
        .length;
    return LifeDietSummary(
      counted: counted,
      pending: pending,
      unrecognized: entries.length - counted - pending,
      latest: entries.isEmpty ? null : entries.last,
    );
  }

  /// 新增一条饮食记录。照片已经落在本机原件目录，这里只引用 media_id。
  ///
  /// 没有菜名但有照片时记为「未识别」，不参与统计；自己写了菜名即视为
  /// 用户已确认，记为「已确认」。识别候选由 [recognizeDiet] 写成「待确认」。
  Future<LifeDietEntry> addDiet({
    required DateTime eatenAt,
    String name = '',
    String portion = '',
    int? calories,
    DietMeal? meal,
    String? mediaId,
    DietRecognitionStatus? status,
    LifeMetricSource source = LifeMetricSource.manual,
  }) async {
    final id = await database.transaction(
      (txn) => _insertDiet(
        txn,
        eatenAt: eatenAt,
        name: name,
        portion: portion,
        calories: calories,
        meal: meal,
        mediaId: mediaId,
        status: status,
        source: source,
      ),
    );
    onChanged?.call();
    return getDiet(id);
  }

  Future<String> _insertDiet(
    Transaction executor, {
    required DateTime eatenAt,
    required String name,
    String portion = '',
    int? calories,
    DietMeal? meal,
    String? mediaId,
    DietRecognitionStatus? status,
    required LifeMetricSource source,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty && mediaId == null) {
      throw const RecordConflict('先写一个菜名，或者放一张照片。');
    }
    final resolvedStatus =
        status ??
        (trimmedName.isEmpty
            ? DietRecognitionStatus.unrecognized
            : DietRecognitionStatus.confirmed);
    if (resolvedStatus == DietRecognitionStatus.confirmed &&
        trimmedName.isEmpty) {
      throw const RecordConflict('确认前需要先写一个菜名。');
    }
    final now = DateTime.now();
    final id = const Uuid().v4();
    await executor.insert('life_diet_entries', {
      'id': id,
      'day': lifeDayKey(eatenAt),
      'eaten_at': eatenAt.millisecondsSinceEpoch,
      'meal': (meal ?? DietMeal.guess(eatenAt)).name,
      'media_id': mediaId,
      'name': trimmedName,
      'portion': portion.trim(),
      'calories': LifeRules.calories(calories),
      'recognition_status': resolvedStatus.name,
      'source': source.name,
      'created_at': now.millisecondsSinceEpoch,
      'updated_at': now.millisecondsSinceEpoch,
    });
    await _enqueueDiet(executor, id);
    return id;
  }

  /// 修改一条饮食记录；每个变化的字段都写一行修订（时间、旧值、新值）。
  Future<LifeDietEntry> updateDiet(
    String id, {
    String? name,
    String? portion,
    int? calories,
    bool clearCalories = false,
    DietMeal? meal,
    DietRecognitionStatus? status,
    String? replacementMediaId,
  }) async {
    final now = DateTime.now();
    await database.transaction((transaction) async {
      final rows = await transaction.query(
        'life_diet_entries',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const RecordConflict('这条饮食记录不存在，请返回列表重新打开。');
      }
      final current = rows.single;
      final values = <String, Object?>{};
      final changes = <({String field, String? oldValue, String newValue})>[];
      if (name != null) {
        final trimmed = name.trim();
        if (trimmed.isEmpty) {
          throw const RecordConflict('菜名不能为空；还没识别时请留作未识别照片。');
        }
        if (trimmed != current['name']) {
          values['name'] = trimmed;
          changes.add((
            field: 'name',
            oldValue: current['name'] as String?,
            newValue: trimmed,
          ));
        }
      }
      if (portion != null) {
        final trimmed = portion.trim();
        if (trimmed != current['portion']) {
          values['portion'] = trimmed;
          changes.add((
            field: 'portion',
            oldValue: current['portion'] as String?,
            newValue: trimmed,
          ));
        }
      }
      final currentCalories = current['calories'] as int?;
      final nextCalories = clearCalories ? null : LifeRules.calories(calories);
      if ((clearCalories || calories != null) &&
          nextCalories != currentCalories) {
        values['calories'] = nextCalories;
        changes.add((
          field: 'calories',
          oldValue: _caloriesText(currentCalories),
          newValue: _caloriesText(nextCalories),
        ));
      }
      if (meal != null && meal.name != current['meal']) {
        values['meal'] = meal.name;
        changes.add((
          field: 'meal',
          oldValue: DietMeal.fromName(current['meal']).label,
          newValue: meal.label,
        ));
      }
      if (status != null && status.name != current['recognition_status']) {
        values['recognition_status'] = status.name;
        changes.add((
          field: 'status',
          oldValue: DietRecognitionStatus.fromName(
            current['recognition_status'],
          ).label,
          newValue: status.label,
        ));
      }
      // Original photos are local and the existing revision fields cover text and status.
      final syncFieldsChanged = values.isNotEmpty;
      if (replacementMediaId != null &&
          replacementMediaId != current['media_id']) {
        final photos = await transaction.query(
          'media_originals',
          columns: ['id'],
          where: 'id = ? AND kind = ?',
          whereArgs: [replacementMediaId, AttachmentKind.image.name],
          limit: 1,
        );
        if (photos.isEmpty) {
          throw const RecordConflict('找不到新选的照片，请重新选择。');
        }
        values['media_id'] = replacementMediaId;
      }
      if (values.isEmpty) return;
      values['updated_at'] = now.millisecondsSinceEpoch;
      await transaction.update(
        'life_diet_entries',
        values,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (syncFieldsChanged) await _enqueueDiet(transaction, id);
      for (final change in changes) {
        await transaction.insert('life_diet_revisions', {
          'id': const Uuid().v4(),
          'entry_id': id,
          'day': current['day'],
          'field': change.field,
          'old_value': change.oldValue,
          'new_value': change.newValue,
          'changed_at': now.millisecondsSinceEpoch,
        });
      }
    });
    onChanged?.call();
    return getDiet(id);
  }

  /// 用户核对过识别候选（或自己补上菜名）后确认这一条。
  Future<LifeDietEntry> confirmDiet(String id) async {
    final entry = await getDiet(id);
    if (entry.name.trim().isEmpty) {
      throw const RecordConflict('确认前先写一个菜名。');
    }
    return updateDiet(id, status: DietRecognitionStatus.confirmed);
  }

  /// 删除一条饮食条目。照片原件属于个人数据，不在这里顺手删除；
  /// 修订记录随条目一起清理。
  Future<void> deleteDiet(String id) async {
    await database.transaction((transaction) async {
      await transaction.delete(
        'life_diet_revisions',
        where: 'entry_id = ?',
        whereArgs: [id],
      );
      final removed = await transaction.delete(
        'life_diet_entries',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (removed > 0) {
        await _publish(
          transaction,
          AgentCloudEntity.lifeDiet,
          id,
          {},
          deleted: true,
        );
      }
    });
    onChanged?.call();
  }

  Future<LifeDietEntry> getDiet(String id) async {
    final rows = await database.query(
      'life_diet_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw const RecordConflict('这条饮食记录不存在，请返回列表重新打开。');
    return _dietFromRow(rows.single);
  }

  /// 把相机/相册取到的照片落成本机原件，内容相同的照片只保留一份。
  ///
  /// 选取通道已经把文件复制进 `media-originals`，并用唯一 ID 命名，不会覆盖
  /// 既有文件；这里按 sha256 去重，重复的那份副本删掉，只引用第一次的原件。
  Future<DietPhotoResult> keepPhoto(MediaAttachment picked) async {
    if (picked.kind != AttachmentKind.image) {
      throw const RecordConflict('饮食记录只收照片，视频和链接请用记录模块。');
    }
    final rows = await database.query(
      'media_originals',
      where: 'sha256 = ? AND kind = ?',
      whereArgs: [picked.sha256, AttachmentKind.image.name],
      orderBy: 'created_at',
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final existing = MediaAttachment.fromRow(rows.single);
      if (await File(existing.path).exists()) {
        await _discardDuplicateCopy(picked.path, existing.path);
        return DietPhotoResult(media: existing, reused: true);
      }
    }
    final media = await attachments.registerCopied(
      id: picked.id,
      filePath: picked.path,
      kind: picked.kind,
      mime: picked.mime,
      displayName: picked.displayName,
      width: picked.width,
      height: picked.height,
      durationMs: picked.durationMs,
    );
    return DietPhotoResult(media: media, reused: false);
  }

  /// 只删除刚复制出来的重复副本，且必须仍在应用原件目录内。
  Future<void> _discardDuplicateCopy(String copyPath, String keptPath) async {
    if (copyPath == keptPath) return;
    final root = attachments.originalsDirectory.path;
    if (!copyPath.startsWith('$root${Platform.pathSeparator}')) return;
    final copy = File(copyPath);
    try {
      if (await copy.exists()) await copy.delete();
    } on FileSystemException {
      // 删不掉也不影响使用，原件仍然只有一份。
    }
  }

  /// 请识别适配层给出一组候选。没有照片时页面直接拦在前面。
  Future<DietRecognitionOutcome> suggestPhoto(
    String photoPath, {
    required DateTime eatenAt,
  }) => recognition.suggest(photoPath: photoPath, eatenAt: eatenAt);

  /// 对一条已有照片的饮食记录尝试识别。
  ///
  /// 拿到候选时写成「待确认」（不计入统计）；未配置或失败时原样保留
  /// 照片和手填菜名，只把状态说明交给页面。
  Future<DietRecognitionResult> recognizeDiet(LifeDietEntry entry) async {
    final path = entry.media?.path;
    if (path == null) {
      return DietRecognitionResult(
        entry: entry,
        outcome: const DietRecognitionOutcome(
          state: DietRecognitionState.unavailable,
          message: '这条记录没有照片，先补一张照片再识别。',
        ),
      );
    }
    final outcome = await recognition.suggest(
      photoPath: path,
      eatenAt: entry.eatenAt,
    );
    final suggestion = outcome.suggestion;
    if (outcome.state.hasSuggestion && suggestion != null) {
      final updated = await updateDiet(
        entry.id,
        name: suggestion.name.trim().isEmpty ? null : suggestion.name,
        portion: suggestion.portion,
        calories: suggestion.calories,
        clearCalories: suggestion.calories == null,
        status: DietRecognitionStatus.pending,
      );
      return DietRecognitionResult(entry: updated, outcome: outcome);
    }
    return DietRecognitionResult(entry: entry, outcome: outcome);
  }

  /// 饮食修订记录，最近的在前面；可按条目或日期过滤。
  Future<List<LifeDietRevision>> dietRevisions({
    String? entryId,
    DateTime? day,
    int limit = 40,
  }) async {
    final conditions = <String>[];
    final arguments = <Object?>[];
    if (entryId != null) {
      conditions.add('entry_id = ?');
      arguments.add(entryId);
    }
    if (day != null) {
      conditions.add('day = ?');
      arguments.add(lifeDayKey(day));
    }
    final rows = await database.query(
      'life_diet_revisions',
      where: conditions.isEmpty ? null : conditions.join(' AND '),
      whereArgs: arguments.isEmpty ? null : arguments,
      orderBy: 'changed_at DESC, rowid DESC',
      limit: limit,
    );
    return rows
        .map(
          (row) => LifeDietRevision(
            id: row['id'] as String,
            entryId: row['entry_id'] as String,
            field: row['field'] as String,
            oldValue: row['old_value'] as String?,
            newValue: row['new_value'] as String,
            changedAt: DateTime.fromMillisecondsSinceEpoch(
              row['changed_at'] as int,
            ),
          ),
        )
        .toList();
  }

  // Notes, raw media, file paths and revision history stay on the device.
  // Separate heads let devices edit different metrics on the same day.
  static List<String> _valueColumns(LifeMetricKind kind) => switch (kind) {
    LifeMetricKind.weight => ['weight_kg'],
    LifeMetricKind.steps => ['steps'],
    LifeMetricKind.bloodPressure => ['systolic', 'diastolic', 'pulse'],
  };

  static String _metricPrefix(LifeMetricKind kind) =>
      kind == LifeMetricKind.bloodPressure ? 'blood_pressure' : kind.name;

  static List<String> _metricColumns(LifeMetricKind kind) {
    final prefix = _metricPrefix(kind);
    return [
      ..._valueColumns(kind),
      '${prefix}_source',
      '${prefix}_updated_at',
      '${prefix}_manual_edited',
    ];
  }

  static const _dietColumns = [
    'eaten_at',
    'meal',
    'name',
    'portion',
    'calories',
    'recognition_status',
    'source',
    'created_at',
    'updated_at',
  ];
  static String _date(int day) => DateTime.fromMillisecondsSinceEpoch(
    day,
  ).toIso8601String().split('T').first;

  static Future<void> _enqueueMetric(
    Transaction txn,
    int day,
    LifeMetricKind kind,
  ) async {
    final row = (await txn.query(
      'life_daily_metrics',
      columns: _metricColumns(kind),
      where: 'day = ?',
      whereArgs: [day],
    )).single;
    final date = _date(day);
    await _publish(txn, AgentCloudEntity.lifeMetric, '$date:${kind.name}', {
      'schema': 1,
      'date': date,
      'metric': kind.name,
      ...row,
    });
  }

  static Future<void> _enqueueDiet(Transaction txn, String id) async {
    final row = (await txn.query(
      'life_diet_entries',
      columns: ['day', ..._dietColumns],
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    await _publish(txn, AgentCloudEntity.lifeDiet, id, {
      'schema': 1,
      'date': _date(row['day'] as int),
      for (final column in _dietColumns) column: row[column],
    });
  }

  static Future<void> _publish(
    Transaction txn,
    AgentCloudEntity type,
    String id,
    Map<String, Object?> payload, {
    bool deleted = false,
  }) async {
    final head = await AgentCloudSync.snapshotOn(txn, type, id);
    if (deleted && head == null) return; // A pre-sync entry was only local.
    final sequence = ((head?.revision ?? 0) + 1).toString().padLeft(12, '0');
    await AgentCloudSync.enqueueOn(
      txn,
      type: type,
      id: id,
      operationId: 'life:$sequence:${const Uuid().v4()}',
      baseRevision: head?.revision,
      payload: payload,
      deleted: deleted,
    );
  }

  /// Materialize versioned domain snapshots in the inbox transaction. Legacy
  /// generic exchange payloads remain accessible through AgentCloudSync.snapshot.
  static Future<bool> applyIncoming(
    Transaction txn,
    AgentCloudEntity type,
    String id,
    Map<String, Object?> data,
    AgentCloudSnapshot? previous,
    bool deleted,
  ) async {
    if (type != AgentCloudEntity.lifeDiet &&
        type != AgentCloudEntity.lifeMetric) {
      return true;
    }
    if ((deleted ? previous?.payload : data)?['schema'] != 1) return true;
    if (deleted) {
      if (type != AgentCloudEntity.lifeDiet) return false;
      await txn.delete(
        'life_diet_revisions',
        where: 'entry_id = ?',
        whereArgs: [id],
      );
      await txn.delete('life_diet_entries', where: 'id = ?', whereArgs: [id]);
      return true;
    }
    final date = data['date'];
    final day = date is String ? DateTime.tryParse(date) : null;
    if (day == null || _date(lifeDayKey(day)) != date) return false;
    if (type == AgentCloudEntity.lifeDiet) {
      final existing = await txn.query(
        'life_diet_entries',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (existing.isNotEmpty && previous == null) return false;
      if (!_dietColumns.every(data.containsKey) ||
          data['name'] is! String ||
          data['portion'] is! String ||
          data['created_at'] is! int ||
          data['updated_at'] is! int ||
          data['eaten_at'] is! int ||
          !DietMeal.values.any((v) => v.name == data['meal']) ||
          !DietRecognitionStatus.values.any(
            (v) => v.name == data['recognition_status'],
          ) ||
          LifeMetricSource.tryParse(data['source']) == null ||
          (data['calories'] != null &&
              (data['calories'] is! int ||
                  (data['calories'] as int) < 0 ||
                  (data['calories'] as int) > 10000))) {
        return false;
      }
      final values = {
        'day': lifeDayKey(day),
        for (final column in _dietColumns) column: data[column],
      };
      if (existing.isEmpty) {
        await txn.insert('life_diet_entries', {'id': id, ...values});
      } else {
        await txn.update(
          'life_diet_entries',
          values,
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      return true;
    }
    final kind = LifeMetricKind.values
        .where((k) => k.name == data['metric'])
        .firstOrNull;
    if (kind == null || id != '$date:${kind.name}') return false;
    final columns = _metricColumns(kind);
    if (!columns.every(data.containsKey)) return false;
    final latest = await txn.query(
      'life_daily_metrics',
      columns: [columns.first],
      where: 'day = ?',
      whereArgs: [lifeDayKey(day)],
    );
    if (previous == null && latest.firstOrNull?[columns.first] != null) {
      return false;
    }
    final prefix = _metricPrefix(kind);
    final source = data['${prefix}_source'];
    final updated = data['${prefix}_updated_at'];
    final manual = data['${prefix}_manual_edited'];
    final value = data[columns.first];
    if (value == null) {
      if (source != null ||
          updated != null ||
          manual != 0 ||
          _valueColumns(kind).any((key) => data[key] != null)) {
        return false;
      }
    } else {
      if (LifeMetricSource.tryParse(source) == null ||
          updated is! int ||
          manual != (source == 'manual' ? 1 : 0)) {
        return false;
      }
      try {
        switch (kind) {
          case LifeMetricKind.weight:
            if (value is! num) return false;
            LifeRules.weight(value.toDouble());
          case LifeMetricKind.steps:
            if (value is! int) return false;
            LifeRules.steps(value);
          case LifeMetricKind.bloodPressure:
            if (value is! int ||
                data['diastolic'] is! int ||
                (data['pulse'] != null && data['pulse'] is! int)) {
              return false;
            }
            LifeRules.bloodPressure(
              systolic: value,
              diastolic: data['diastolic'] as int,
              pulse: data['pulse'] as int?,
            );
        }
      } on RecordConflict {
        return false;
      }
    }
    await _writeDay(txn, lifeDayKey(day), {
      for (final column in columns) column: data[column],
    }, DateTime.now());
    return true;
  }

  static String _caloriesText(int? calories) =>
      calories == null ? '（留空）' : '$calories 千卡';

  /// 只在近期没有该指标时补查最近的一条历史值。
  Future<LifeDailyMetrics?> latestHealthMetric(
    LifeHealthMetric metric, {
    required DateTime endDay,
  }) async {
    final column = switch (metric) {
      LifeHealthMetric.pressure => 'systolic',
      LifeHealthMetric.pulse => 'pulse',
      LifeHealthMetric.weight => 'weight_kg',
      LifeHealthMetric.steps => 'steps',
    };
    final rows = await database.query(
      'life_daily_metrics',
      where: 'day <= ? AND $column IS NOT NULL',
      whereArgs: [lifeDayKey(endDay)],
      orderBy: 'day DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  /// 近 [days] 天（含今天）的按日数据，按日期升序；没有数据的日期不占位。
  Future<List<LifeDaySummary>> history({
    int days = 30,
    DateTime? endDay,
  }) async {
    final end = lifeDay(endDay ?? DateTime.now());
    final start = DateTime(end.year, end.month, end.day - (days - 1));
    final metricRows = await database.query(
      'life_daily_metrics',
      where: 'day >= ? AND day <= ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'day',
    );
    final dietRows = await database.rawQuery(
      '''SELECT diet.day AS day, original.path AS photo_path
      FROM life_diet_entries diet
      LEFT JOIN media_originals original ON original.id = diet.media_id
      WHERE diet.day >= ? AND diet.day <= ?
      ORDER BY diet.eaten_at, diet.created_at''',
      [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
    );
    final metrics = <int, LifeDailyMetrics>{};
    for (final row in metricRows) {
      final parsed = _fromRow(row);
      metrics[lifeDayKey(parsed.day)] = parsed;
    }
    final counts = <int, int>{};
    final photos = <int, String?>{};
    for (final row in dietRows) {
      final key = row['day'] as int;
      counts[key] = (counts[key] ?? 0) + 1;
      final path = row['photo_path'] as String?;
      if (path != null) photos[key] = path;
    }
    final dayKeys = {...metrics.keys, ...counts.keys}.toList()..sort();
    return [
      for (final key in dayKeys)
        LifeDaySummary(
          metrics:
              metrics[key] ??
              LifeDailyMetrics(day: DateTime.fromMillisecondsSinceEpoch(key)),
          dietCount: counts[key] ?? 0,
          dietPhotoPath: photos[key],
        ),
    ];
  }

  /// 修订记录，最近的在前面。可按日期或指标过滤。
  Future<List<LifeMetricRevision>> revisions({
    DateTime? day,
    LifeMetricKind? metric,
    int limit = 40,
  }) async {
    final conditions = <String>[];
    final arguments = <Object?>[];
    if (day != null) {
      conditions.add('day = ?');
      arguments.add(lifeDayKey(day));
    }
    if (metric != null) {
      conditions.add('metric = ?');
      arguments.add(metric.name);
    }
    final rows = await database.query(
      'life_metric_revisions',
      where: conditions.isEmpty ? null : conditions.join(' AND '),
      whereArgs: arguments.isEmpty ? null : arguments,
      orderBy: 'revised_at DESC, rowid DESC',
      limit: limit,
    );
    return rows.map(_revisionFromRow).toList();
  }

  static String _manualNotice(LifeMetricKind kind) =>
      '今天的${kind.label}是你手动录入的，自动数据不会覆盖它；'
      '如果要改用自动数据，先清除这一项再点「刷新」。';

  Future<LifeDailyMetrics?> _readDay(
    DatabaseExecutor executor,
    int dayKey,
  ) async {
    final rows = await executor.query(
      'life_daily_metrics',
      where: 'day = ?',
      whereArgs: [dayKey],
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  static Future<void> _writeDay(
    DatabaseExecutor executor,
    int dayKey,
    Map<String, Object?> values,
    DateTime now,
  ) async {
    final existing = await executor.query(
      'life_daily_metrics',
      columns: ['day'],
      where: 'day = ?',
      whereArgs: [dayKey],
      limit: 1,
    );
    if (existing.isEmpty) {
      await executor.insert('life_daily_metrics', {
        'day': dayKey,
        'created_at': now.millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
        ...values,
      });
      return;
    }
    await executor.update(
      'life_daily_metrics',
      {...values, 'updated_at': now.millisecondsSinceEpoch},
      where: 'day = ?',
      whereArgs: [dayKey],
    );
  }

  Future<void> _recordRevision(
    DatabaseExecutor executor, {
    required int day,
    required LifeMetricKind metric,
    required LifeMetricSource? previous,
    required String? oldValue,
    required String newValue,
    required LifeMetricSource source,
    required DateTime now,
  }) async {
    await executor.insert('life_metric_revisions', {
      'id': const Uuid().v4(),
      'day': day,
      'metric': metric.name,
      'action': oldValue == null ? 'insert' : 'update',
      'old_value': oldValue,
      'new_value': newValue,
      'old_source': previous?.name,
      'source': source.name,
      'revised_at': now.millisecondsSinceEpoch,
    });
  }

  LifeDailyMetrics _fromRow(Map<String, Object?> row) {
    LifeMetricReading<double>? weight;
    final weightKg = row['weight_kg'];
    final weightSource = LifeMetricSource.tryParse(row['weight_source']);
    if (weightKg is num && weightSource != null) {
      weight = LifeMetricReading(
        value: weightKg.toDouble(),
        source: weightSource,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['weight_updated_at'] as int? ?? 0,
        ),
        manualEdited: (row['weight_manual_edited'] as int? ?? 0) == 1,
      );
    }
    LifeMetricReading<int>? steps;
    final stepCount = row['steps'];
    final stepSource = LifeMetricSource.tryParse(row['steps_source']);
    if (stepCount is int && stepSource != null) {
      steps = LifeMetricReading(
        value: stepCount,
        source: stepSource,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['steps_updated_at'] as int? ?? 0,
        ),
        manualEdited: (row['steps_manual_edited'] as int? ?? 0) == 1,
      );
    }
    LifeMetricReading<LifeBloodPressure>? bloodPressure;
    final systolic = row['systolic'];
    final diastolic = row['diastolic'];
    final pressureSource = LifeMetricSource.tryParse(
      row['blood_pressure_source'],
    );
    if (systolic is int && diastolic is int && pressureSource != null) {
      bloodPressure = LifeMetricReading(
        value: LifeBloodPressure(
          systolic: systolic,
          diastolic: diastolic,
          pulse: row['pulse'] as int?,
        ),
        source: pressureSource,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['blood_pressure_updated_at'] as int? ?? 0,
        ),
        manualEdited: (row['blood_pressure_manual_edited'] as int? ?? 0) == 1,
      );
    }
    return LifeDailyMetrics(
      day: DateTime.fromMillisecondsSinceEpoch(row['day'] as int),
      weight: weight,
      steps: steps,
      bloodPressure: bloodPressure,
      note: row['note'] as String? ?? '',
    );
  }

  Future<LifeDietEntry> _dietFromRow(Map<String, Object?> row) async {
    final mediaId = row['media_id'] as String?;
    MediaAttachment? media;
    if (mediaId != null) {
      try {
        media = await attachments.get(mediaId);
        if (!await File(media.path).exists()) media = null;
      } on RecordConflict {
        media = null;
      }
    }
    return LifeDietEntry(
      id: row['id'] as String,
      day: DateTime.fromMillisecondsSinceEpoch(row['day'] as int),
      eatenAt: DateTime.fromMillisecondsSinceEpoch(row['eaten_at'] as int),
      meal: DietMeal.fromName(row['meal']),
      name: row['name'] as String,
      portion: row['portion'] as String? ?? '',
      calories: row['calories'] as int?,
      status: DietRecognitionStatus.fromName(row['recognition_status']),
      source:
          LifeMetricSource.tryParse(row['source']) ?? LifeMetricSource.manual,
      media: media,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    );
  }

  LifeMetricRevision _revisionFromRow(
    Map<String, Object?> row,
  ) => LifeMetricRevision(
    id: row['id'] as String,
    day: DateTime.fromMillisecondsSinceEpoch(row['day'] as int),
    metric: LifeMetricKind.values.firstWhere(
      (value) => value.name == row['metric'],
      orElse: () => LifeMetricKind.weight,
    ),
    action: row['action'] as String,
    oldValue: row['old_value'] as String?,
    newValue: row['new_value'] as String,
    oldSource: LifeMetricSource.tryParse(row['old_source']),
    source: LifeMetricSource.tryParse(row['source']) ?? LifeMetricSource.manual,
    revisedAt: DateTime.fromMillisecondsSinceEpoch(row['revised_at'] as int),
  );
}

/// 照片落盘结果。[reused] 为 true 表示内容相同的照片已经在原件里，直接复用。
class DietPhotoResult {
  const DietPhotoResult({required this.media, required this.reused});

  final MediaAttachment media;
  final bool reused;
}

/// 一次识别尝试的结果：可能已写入候选（待确认），也可能只是状态说明。
class DietRecognitionResult {
  const DietRecognitionResult({required this.entry, required this.outcome});

  final LifeDietEntry entry;
  final DietRecognitionOutcome outcome;
}

/// 一次自动来源同步的结果：页面用它展示来源状态与冲突提示。
class LifeAutoSyncResult {
  const LifeAutoSyncResult({required this.readings, required this.notices});

  final List<LifeSourceReading> readings;

  /// 因为「当天已有手动值」而没有写入的说明；空表示没有冲突。
  final List<String> notices;

  bool get hasConflict => notices.isNotEmpty;
}
