/// 饮食识别的模型适配层。
///
/// 本轮**不接任何外部视觉模型**：默认实现只报「未配置」，照片与手填菜名照常保存。
/// 以后接入真实模型时只替换 [DietRecognition] 的实现，数据表、页面与
/// 待确认规则都不需要改。识别结果一律先成为「待确认」，用户核对后才计入统计。
enum DietRecognitionState {
  /// 没有可用模型（或没有配置凭据）。不是错误，只是当前状态。
  notConfigured,

  /// 拿到了候选，已交给用户核对。
  suggested,

  /// 有模型但这次失败（网络、额度、图片不可读）。保留照片与手填菜名。
  failed,

  /// 这条记录没有可识别的照片。
  unavailable;

  bool get hasSuggestion => this == DietRecognitionState.suggested;
}

/// 模型返回的候选：菜名、大致份量、可选估算热量。
class DietSuggestion {
  const DietSuggestion({required this.name, this.portion = '', this.calories});

  final String name;
  final String portion;
  final int? calories;
}

class DietRecognitionOutcome {
  const DietRecognitionOutcome({
    required this.state,
    required this.message,
    this.suggestion,
  });

  final DietRecognitionState state;

  /// 给人看的一句话，页面直接展示，不暴露技术错误。
  final String message;
  final DietSuggestion? suggestion;
}

/// 输入一张已经落在本机原件的照片，返回菜名与份量候选。
abstract interface class DietRecognition {
  Future<DietRecognitionOutcome> suggest({
    required String photoPath,
    required DateTime eatenAt,
  });
}

/// 本轮默认实现：没有配置模型，什么都不调用。
class NotConfiguredDietRecognition implements DietRecognition {
  const NotConfiguredDietRecognition();

  static const message = '还没有配置食物识别模型：照片和手填菜名会先保存在本机，等你确认后才计入今日汇总。';

  @override
  Future<DietRecognitionOutcome> suggest({
    required String photoPath,
    required DateTime eatenAt,
  }) async => const DietRecognitionOutcome(
    state: DietRecognitionState.notConfigured,
    message: message,
  );
}
