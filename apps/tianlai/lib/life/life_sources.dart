import 'life_models.dart';

/// 自动来源的读取状态。
///
/// 本轮没有接入 Health Connect、蓝牙秤或饮食识别，页面只能拿到
/// [LifeSourceState.notConnected] 和一句下一步说明；接上真实来源后只需实现
/// [LifeAutomaticSource]，表结构与页面都不必改。
enum LifeSourceState {
  notConnected,
  denied,
  connected;

  bool get isConnected => this == LifeSourceState.connected;
}

/// 一次自动读取的结果：采到数据时带 [sample]，没采到时说明原因。
class LifeSourceReading {
  const LifeSourceReading({
    required this.kind,
    required this.source,
    required this.state,
    required this.message,
    this.sample,
  });

  final LifeMetricKind kind;
  final LifeMetricSource source;
  final LifeSourceState state;
  final String message;
  final LifeMetricSample? sample;
}

/// 自动来源读到的一条数值，写入数据库前仍要过 [LifeRules] 校验。
class LifeMetricSample {
  const LifeMetricSample({
    required this.kind,
    required this.source,
    required this.recordedAt,
    this.weightKg,
    this.steps,
    this.systolic,
    this.diastolic,
    this.pulse,
  });

  final LifeMetricKind kind;
  final LifeMetricSource source;
  final DateTime recordedAt;
  final double? weightKg;
  final int? steps;
  final int? systolic;
  final int? diastolic;
  final int? pulse;
}

/// 一种可自动读取的来源。实现方负责权限与设备细节，页面只消费结果。
abstract interface class LifeAutomaticSource {
  LifeMetricKind get kind;
  LifeMetricSource get source;
  Future<LifeSourceReading> readToday(DateTime day);
}

/// 尚未接入的来源，只报告状态与下一步，不弹错误、不静默重试。
class NotConnectedSource implements LifeAutomaticSource {
  const NotConnectedSource({
    required this.kind,
    required this.source,
    required this.message,
  });

  @override
  final LifeMetricKind kind;
  @override
  final LifeMetricSource source;
  final String message;

  @override
  Future<LifeSourceReading> readToday(DateTime day) async => LifeSourceReading(
    kind: kind,
    source: source,
    state: LifeSourceState.notConnected,
    message: message,
  );
}

/// 本轮的自动来源集合：三项都是「未接入」，手动录入始终可用。
class LifeSources {
  const LifeSources([List<LifeAutomaticSource> sources = const []])
    : _sources = sources;

  final List<LifeAutomaticSource> _sources;

  /// 默认集合：明确说明每一种自动来源为什么还没有数据。
  static const notConnected = LifeSources([
    NotConnectedSource(
      kind: LifeMetricKind.steps,
      source: LifeMetricSource.healthConnect,
      message: '步数自动读取尚未接入：以后从 Health Connect 读取，需要先授权。现在可以手动补录。',
    ),
    NotConnectedSource(
      kind: LifeMetricKind.weight,
      source: LifeMetricSource.bluetoothScale,
      message: '蓝牙秤自动读取尚未接入：秤的广播格式还未在本机验证。现在可以手动补录。',
    ),
    NotConnectedSource(
      kind: LifeMetricKind.bloodPressure,
      source: LifeMetricSource.healthConnect,
      message: '血压自动读取尚未接入：以手动录入为准，蓝牙血压计按型号后续接入。',
    ),
  ]);

  Future<List<LifeSourceReading>> readings(DateTime day) async {
    final result = <LifeSourceReading>[];
    for (final source in _sources) {
      result.add(await source.readToday(day));
    }
    return result;
  }
}
