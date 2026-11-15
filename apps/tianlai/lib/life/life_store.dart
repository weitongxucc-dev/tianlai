import 'dart:io';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../media/attachment_store.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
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
/// 复用记录库同一个 SQLite 文件（版本 10 起新增三张表），但不改动记录、
/// 音乐与同步表；饮食照片复用已有的 media_originals 原件表。
class LifeStore {
  LifeStore(
    this.database,
    this.attachments, {
    this.sources = LifeSources.notConnected,
  });

  /// 从应用唯一的 [RecordRepository] 取得数据库与附件原件目录。
  factory LifeStore.of(
    RecordRepository repository, {
    LifeSources sources = LifeSources.notConnected,
  }) =>
      LifeStore(repository.database, repository.attachments, sources: sources);

  final Database database;
  final AttachmentStore attachments;
  final LifeSources sources;

  static Future<void> createSchema(DatabaseExecutor database) async {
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
        CHECK(recognition_status IN ('manual', 'pending', 'confirmed')),
      source TEXT NOT NULL
        CHECK(source IN ('manual', 'healthConnect', 'bluetoothScale', 'aiRecognition')),
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
    )''');
    await database.execute('''CREATE INDEX IF NOT EXISTS life_diet_entries_day
      ON life_diet_entries(day, eaten_at)''');
  }

  Future<LifeDailyMetrics?> day(DateTime day) =>
      _readDay(database, lifeDayKey(day));

  /// 写入当天体重。`null` 表示清除当天体重。
  Future<LifeMetricWriteResult> saveWeight(
    DateTime day,
    double? kg, {
    LifeMetricSource source = LifeMetricSource.manual,
  }) async {
    final dayKey = lifeDayKey(day);
    final value = kg == null ? null : LifeRules.weight(kg);
    final now = DateTime.now();
    return database.transaction((transaction) async {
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
    });
  }

  /// 写入当天步数。`null` 表示清除当天步数。
  Future<LifeMetricWriteResult> saveSteps(
    DateTime day,
    int? steps, {
    LifeMetricSource source = LifeMetricSource.manual,
  }) async {
    final dayKey = lifeDayKey(day);
    final value = steps == null ? null : LifeRules.steps(steps);
    final now = DateTime.now();
    return database.transaction((transaction) async {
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
    });
  }

  /// 写入当天血压。三个参数都为 null 表示清除；心率可选。
  Future<LifeMetricWriteResult> saveBloodPressure(
    DateTime day, {
    int? systolic,
    int? diastolic,
    int? pulse,
    LifeMetricSource source = LifeMetricSource.manual,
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
    return database.transaction((transaction) async {
      final current =
          await _readDay(transaction, dayKey) ??
          LifeDailyMetrics(day: lifeDay(day));
      final previous = current.bloodPressure;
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
    });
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

  /// 未来自动来源的统一入口：有采样值时按来源写入，没有值时什么都不做。
  ///
  /// 来源未接入时页面拿不到采样值，因此本轮不会走到写入分支；接上真实来源
  /// 后不需要改表结构或页面规则。
  Future<LifeMetricWriteResult> applyReading(
    LifeSourceReading reading, {
    DateTime? day,
  }) async {
    final sample = reading.sample;
    final current =
        await this.day(day ?? DateTime.now()) ??
        LifeDailyMetrics(day: lifeDay(day ?? DateTime.now()));
    if (sample == null || !reading.state.isConnected) {
      return LifeMetricWriteResult(metrics: current, written: false);
    }
    final target = day ?? sample.recordedAt;
    return switch (sample.kind) {
      LifeMetricKind.weight => saveWeight(
        target,
        sample.weightKg,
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
  }

  /// 今天各项自动来源的实际状态（本轮恒为「未接入」）。
  Future<List<LifeSourceReading>> readings(DateTime day) =>
      sources.readings(day);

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
        .where((entry) => entry.status.countsInSummary)
        .toList();
    return LifeDietSummary(
      counted: counted.length,
      pending: entries.length - counted.length,
      latest: counted.isEmpty ? null : counted.last,
    );
  }

  /// 新增一条饮食记录。照片已经落在本机原件目录，这里只引用 media_id。
  Future<LifeDietEntry> addDiet({
    required DateTime eatenAt,
    required String name,
    String portion = '',
    int? calories,
    DietMeal? meal,
    String? mediaId,
    DietRecognitionStatus status = DietRecognitionStatus.manual,
    LifeMetricSource source = LifeMetricSource.manual,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const RecordConflict('先写一个菜名，照片和份量可以之后再补。');
    }
    final now = DateTime.now();
    final id = const Uuid().v4();
    await database.insert('life_diet_entries', {
      'id': id,
      'day': lifeDayKey(eatenAt),
      'eaten_at': eatenAt.millisecondsSinceEpoch,
      'meal': (meal ?? DietMeal.guess(eatenAt)).name,
      'media_id': mediaId,
      'name': trimmedName,
      'portion': portion.trim(),
      'calories': LifeRules.calories(calories),
      'recognition_status': status.name,
      'source': source.name,
      'created_at': now.millisecondsSinceEpoch,
      'updated_at': now.millisecondsSinceEpoch,
    });
    return getDiet(id);
  }

  Future<LifeDietEntry> updateDiet(
    String id, {
    String? name,
    String? portion,
    int? calories,
    bool clearCalories = false,
    DietMeal? meal,
    DietRecognitionStatus? status,
  }) async {
    final values = <String, Object?>{};
    if (name != null) {
      final trimmed = name.trim();
      if (trimmed.isEmpty) {
        throw const RecordConflict('菜名不能为空。');
      }
      values['name'] = trimmed;
    }
    if (portion != null) values['portion'] = portion.trim();
    if (clearCalories) {
      values['calories'] = null;
    } else if (calories != null) {
      values['calories'] = LifeRules.calories(calories);
    }
    if (meal != null) values['meal'] = meal.name;
    if (status != null) values['recognition_status'] = status.name;
    if (values.isEmpty) return getDiet(id);
    values['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    final affected = await database.update(
      'life_diet_entries',
      values,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (affected != 1) throw const RecordConflict('这条饮食记录不存在，请返回列表重新打开。');
    return getDiet(id);
  }

  /// 删除一条饮食条目。照片原件属于个人数据，不在这里顺手删除。
  Future<void> deleteDiet(String id) async {
    await database.delete(
      'life_diet_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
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
      '今天的${kind.label}是手动录入的，自动数据不会覆盖它。';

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

  Future<void> _writeDay(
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
