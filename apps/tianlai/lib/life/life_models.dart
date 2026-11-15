import '../media/attachment_store.dart';

/// 天籁之声「生活」模块的数据模型。
///
/// 只记录自己的日常数值与饮食，不判断身体状态、不给健康建议。
/// 每项数值都带着来源与时间，来源决定它是否会被自动数据覆盖。

/// 一天一条记录的最小单位：本地时间的当天零点。
DateTime lifeDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

int lifeDayKey(DateTime value) => lifeDay(value).millisecondsSinceEpoch;

enum LifeMetricKind {
  weight,
  steps,
  bloodPressure;

  String get label => switch (this) {
    LifeMetricKind.weight => '体重',
    LifeMetricKind.steps => '步数',
    LifeMetricKind.bloodPressure => '血压',
  };

  String get unit => switch (this) {
    LifeMetricKind.weight => 'kg',
    LifeMetricKind.steps => '步',
    LifeMetricKind.bloodPressure => 'mmHg',
  };
}

/// 数值来源。自动来源（Health Connect、蓝牙秤）与 AI 识别的写入都通过这里区分，
/// 即使本轮还没有真正接入，表结构与来源标记已经固定。
enum LifeMetricSource {
  manual,
  healthConnect,
  bluetoothScale,
  aiRecognition;

  String get label => switch (this) {
    LifeMetricSource.manual => '手动',
    LifeMetricSource.healthConnect => '自动（Health Connect）',
    LifeMetricSource.bluetoothScale => '自动（蓝牙秤）',
    LifeMetricSource.aiRecognition => 'AI 识别',
  };

  bool get isAutomatic =>
      this == LifeMetricSource.healthConnect ||
      this == LifeMetricSource.bluetoothScale;

  bool get isAi => this == LifeMetricSource.aiRecognition;

  static LifeMetricSource? tryParse(Object? raw) {
    for (final value in LifeMetricSource.values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

enum DietMeal {
  breakfast,
  lunch,
  dinner,
  snack;

  String get label => switch (this) {
    DietMeal.breakfast => '早餐',
    DietMeal.lunch => '午餐',
    DietMeal.dinner => '晚餐',
    DietMeal.snack => '加餐',
  };

  static DietMeal fromName(Object? raw) => DietMeal.values.firstWhere(
    (value) => value.name == raw,
    orElse: () => DietMeal.breakfast,
  );

  /// 按时间给一个默认餐次，用户可以在录入时改。
  static DietMeal guess(DateTime time) {
    final hour = time.hour;
    if (hour < 10) return DietMeal.breakfast;
    if (hour < 15) return DietMeal.lunch;
    if (hour < 21) return DietMeal.dinner;
    return DietMeal.snack;
  }
}

/// 饮食条目的识别状态。识别结果一律先「待确认」，确认前不参与今日汇总。
enum DietRecognitionStatus {
  manual,
  pending,
  confirmed;

  bool get countsInSummary => this != DietRecognitionStatus.pending;

  String get label => switch (this) {
    DietRecognitionStatus.manual => '手动录入',
    DietRecognitionStatus.pending => '待确认',
    DietRecognitionStatus.confirmed => '已确认',
  };

  static DietRecognitionStatus fromName(Object? raw) =>
      DietRecognitionStatus.values.firstWhere(
        (value) => value.name == raw,
        orElse: () => DietRecognitionStatus.manual,
      );
}

class LifeBloodPressure {
  const LifeBloodPressure({
    required this.systolic,
    required this.diastolic,
    this.pulse,
  });

  final int systolic;
  final int diastolic;
  final int? pulse;

  String get label => pulse == null
      ? '$systolic/$diastolic'
      : '$systolic/$diastolic · $pulse 次/分';

  String get valueLabel => '$systolic/$diastolic';

  Map<String, Object?> toJson() => {
    'systolic': systolic,
    'diastolic': diastolic,
    'pulse': pulse,
  };

  @override
  bool operator ==(Object other) =>
      other is LifeBloodPressure &&
      other.systolic == systolic &&
      other.diastolic == diastolic &&
      other.pulse == pulse;

  @override
  int get hashCode => Object.hash(systolic, diastolic, pulse);
}

/// 一项当天数值：值本身加上来源、写入时间和「是否被手动改过」。
class LifeMetricReading<T extends Object> {
  const LifeMetricReading({
    required this.value,
    required this.source,
    required this.updatedAt,
    required this.manualEdited,
  });

  final T value;
  final LifeMetricSource source;
  final DateTime updatedAt;

  /// 手动改过当天数值后，自动来源不再覆盖它。
  final bool manualEdited;
}

class LifeDailyMetrics {
  const LifeDailyMetrics({
    required this.day,
    this.weight,
    this.steps,
    this.bloodPressure,
    this.note = '',
  });

  final DateTime day;
  final LifeMetricReading<double>? weight;
  final LifeMetricReading<int>? steps;
  final LifeMetricReading<LifeBloodPressure>? bloodPressure;
  final String note;

  bool get hasNumbers =>
      weight != null || steps != null || bloodPressure != null;

  bool get isEmpty => !hasNumbers && note.trim().isEmpty;
}

class LifeDietEntry {
  const LifeDietEntry({
    required this.id,
    required this.day,
    required this.eatenAt,
    required this.meal,
    required this.name,
    required this.portion,
    required this.status,
    required this.source,
    required this.createdAt,
    required this.updatedAt,
    this.calories,
    this.media,
  });

  final String id;
  final DateTime day;
  final DateTime eatenAt;
  final DietMeal meal;
  final String name;
  final String portion;
  final int? calories;
  final DietRecognitionStatus status;
  final LifeMetricSource source;
  final MediaAttachment? media;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get label => name.trim().isEmpty ? '未命名食物' : name.trim();

  String get detailLabel {
    final parts = <String>[
      meal.label,
      if (portion.trim().isNotEmpty) portion.trim(),
      if (calories != null) '$calories 千卡',
      status.label,
    ];
    return parts.join(' · ');
  }

  LifeDietEntry copyWith({
    String? name,
    String? portion,
    int? calories,
    bool clearCalories = false,
    DietMeal? meal,
    DietRecognitionStatus? status,
  }) => LifeDietEntry(
    id: id,
    day: day,
    eatenAt: eatenAt,
    meal: meal ?? this.meal,
    name: name ?? this.name,
    portion: portion ?? this.portion,
    calories: clearCalories ? null : (calories ?? this.calories),
    status: status ?? this.status,
    source: source,
    media: media,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

/// 一项数值的修订记录：何时、旧值、来源。旧值不覆盖历史，便于以后回溯。
class LifeMetricRevision {
  const LifeMetricRevision({
    required this.id,
    required this.day,
    required this.metric,
    required this.action,
    required this.newValue,
    required this.source,
    required this.revisedAt,
    this.oldValue,
    this.oldSource,
  });

  final String id;
  final DateTime day;
  final LifeMetricKind metric;

  /// insert（首次录入）或 update（修改）。
  final String action;
  final String? oldValue;
  final String newValue;
  final LifeMetricSource? oldSource;
  final LifeMetricSource source;
  final DateTime revisedAt;

  bool get isUpdate => action == 'update';
}

/// 按日列表的一行：当天数值 + 当天饮食张数 + 最近一张照片。
class LifeDaySummary {
  const LifeDaySummary({
    required this.metrics,
    this.dietCount = 0,
    this.dietPhotoPath,
  });

  final LifeDailyMetrics metrics;
  final int dietCount;
  final String? dietPhotoPath;

  DateTime get day => metrics.day;
}

/// 今日饮食汇总：已计入的条数、待确认条数、最近一条。
class LifeDietSummary {
  const LifeDietSummary({
    required this.counted,
    required this.pending,
    this.latest,
  });

  final int counted;
  final int pending;
  final LifeDietEntry? latest;

  bool get isEmpty => counted == 0 && pending == 0;
}

String lifeTimeLabel(DateTime value, {DateTime? now}) {
  final local = value.toLocal();
  final today = lifeDay(now ?? DateTime.now());
  final day = lifeDay(local);
  final time =
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  if (day == today) return '今天 $time';
  if (day == today.subtract(const Duration(days: 1))) return '昨天 $time';
  if (day.year == today.year) return '${local.month}月${local.day}日 $time';
  return '${local.year}年${local.month}月${local.day}日 $time';
}

String lifeDayLabel(DateTime day, {DateTime? now}) {
  final today = lifeDay(now ?? DateTime.now());
  final normalized = lifeDay(day);
  if (normalized == today) return '今天';
  if (normalized == today.subtract(const Duration(days: 1))) return '昨天';
  if (normalized.year == today.year) {
    return '${normalized.month}月${normalized.day}日';
  }
  return '${normalized.year}年${normalized.month}月${normalized.day}日';
}

String lifeWeekdayLabel(DateTime day) =>
    const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][day.weekday - 1];

String lifeWeightLabel(double kg) => '${kg.toStringAsFixed(1)} kg';

String lifeStepsDigits(int steps) => _groupDigits(steps);

String lifeStepsLabel(int steps) => '${lifeStepsDigits(steps)} 步';

String _groupDigits(int value) {
  final text = value.abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var index = 0; index < text.length; index++) {
    if (index > 0 && (text.length - index) % 3 == 0) buffer.write(',');
    buffer.write(text[index]);
  }
  return buffer.toString();
}
