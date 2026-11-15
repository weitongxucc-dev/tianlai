import '../records/record.dart';

/// 生活模块的输入校验。
///
/// 越界一律拒绝并说明可填范围，不做静默截断或猜测修正。
abstract final class LifeRules {
  static const double weightMin = 20;
  static const double weightMax = 300;

  static const int stepsMin = 0;
  static const int stepsMax = 100000;

  static const int systolicMin = 60;
  static const int systolicMax = 250;
  static const int diastolicMin = 40;
  static const int diastolicMax = 160;
  static const int pulseMin = 30;
  static const int pulseMax = 220;

  static const String weightRangeText = '体重需要在 20–300 kg 之间，最多一位小数。';
  static const String stepsRangeText = '步数需要在 0–100000 之间的整数。';
  static const String systolicRangeText = '收缩压需要在 60–250 mmHg 之间的整数。';
  static const String diastolicRangeText = '舒张压需要在 40–160 mmHg 之间的整数。';
  static const String pulseRangeText = '心率需要在 30–220 次/分之间的整数。';
  static const String pressureOrderText = '收缩压必须大于舒张压，请核对后重新录入。';

  /// 体重：20–300 kg，一位小数。
  static double weight(double value) {
    if (value.isNaN || value.isInfinite) {
      throw const RecordConflict(weightRangeText);
    }
    final rounded = (value * 10).roundToDouble() / 10;
    if ((value - rounded).abs() > 0.0001) {
      throw const RecordConflict('体重最多保留一位小数，例如 68.4。');
    }
    if (rounded < weightMin || rounded > weightMax) {
      throw const RecordConflict(weightRangeText);
    }
    return rounded;
  }

  /// 步数：0–100000 的整数。
  static int steps(int value) {
    if (value < stepsMin || value > stepsMax) {
      throw const RecordConflict(stepsRangeText);
    }
    return value;
  }

  /// 血压：收缩压 60–250、舒张压 40–160、收缩压必须大于舒张压；心率可选 30–220。
  static ({int systolic, int diastolic, int? pulse}) bloodPressure({
    required int systolic,
    required int diastolic,
    int? pulse,
  }) {
    if (systolic < systolicMin || systolic > systolicMax) {
      throw const RecordConflict(systolicRangeText);
    }
    if (diastolic < diastolicMin || diastolic > diastolicMax) {
      throw const RecordConflict(diastolicRangeText);
    }
    if (systolic <= diastolic) throw const RecordConflict(pressureOrderText);
    if (pulse != null && (pulse < pulseMin || pulse > pulseMax)) {
      throw const RecordConflict(pulseRangeText);
    }
    return (systolic: systolic, diastolic: diastolic, pulse: pulse);
  }

  /// 可选热量：非负整数，超过 10000 千卡视为误填。
  static int? calories(int? value) {
    if (value == null) return null;
    if (value < 0 || value > 10000) {
      throw const RecordConflict('热量需要在 0–10000 千卡之间，也可以留空。');
    }
    return value;
  }

  static double? parseWeight(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null) throw const RecordConflict('请填写数字，例如 68.4。');
    return weight(value);
  }

  static int? parseSteps(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final value = int.tryParse(text);
    if (value == null) throw const RecordConflict('步数请填写整数，例如 7200。');
    return steps(value);
  }

  static int? parsePressure(String raw, {required String label}) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final value = int.tryParse(text);
    if (value == null) throw RecordConflict('$label请填写整数。');
    return value;
  }

  static int? parseCalories(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final value = int.tryParse(text);
    if (value == null) throw const RecordConflict('热量请填写整数，也可以留空。');
    return calories(value)!;
  }
}
