import 'life_models.dart';

/// 自动来源的读取状态。
///
/// 页面只消费这个状态：能读到数据（connected）、没授权（denied）、
/// 设备上根本没有这个来源（notConnected）、这次读失败（failed）。
/// 任何一种情况都不阻塞手动录入。
enum LifeSourceState {
  notConnected,
  denied,
  connected,
  failed;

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

/// 需要用户操作授权或去系统设置的自动来源。
abstract interface class LifeSourceControls {
  /// 打开系统授权页；已经拒绝过的也可以再请求一次。
  Future<void> requestPermissions();

  /// 打开系统里管理这个来源的页面，方便撤销或调整授权。
  Future<void> openSystemSettings();
}

/// 自动来源的当前状态，用于「自动来源」设置页。
enum LifeSourceStatusState {
  notInstalled,
  updateRequired,
  available,
  failure,
  unsupported;

  String get label => switch (this) {
    LifeSourceStatusState.notInstalled => '未安装',
    LifeSourceStatusState.updateRequired => '需要更新',
    LifeSourceStatusState.available => '已安装',
    LifeSourceStatusState.failure => '这次读取失败',
    LifeSourceStatusState.unsupported => '这台设备不支持',
  };
}

class LifeSourceStatus {
  const LifeSourceStatus({
    required this.source,
    required this.state,
    this.granted = const <LifeMetricKind>{},
    this.withData = const <LifeMetricKind>{},
    this.checkedAt,
    this.message,
  });

  final String source;
  final LifeSourceStatusState state;

  /// 已经授权的数据类型。
  final Set<LifeMetricKind> granted;

  /// 今天确实读到了数据的数据类型。
  final Set<LifeMetricKind> withData;
  final DateTime? checkedAt;

  /// 读取失败时的可操作说明。
  final String? message;

  bool get isAvailable => state == LifeSourceStatusState.available;

  String get authorizationLabel {
    if (!isAvailable) return '先解决上面的状态再授权';
    if (granted.isEmpty) return '未授权';
    return '已授权：${granted.map((kind) => kind.label).join('、')}';
  }

  String metricLabel(LifeMetricKind kind) {
    if (!isAvailable) return state.label;
    if (!granted.contains(kind)) return '未授权';
    return withData.contains(kind) ? '已授权，今天有数据' : '已授权，今天没有数据';
  }
}

/// 能给出状态快照与系统设置入口的来源集合。
abstract interface class LifeSourceStatusProvider {
  String get sourceLabel;

  Future<LifeSourceStatus> status(DateTime day);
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

/// 页面与数据层使用的自动来源集合。
///
/// 默认实现是「全部未接入」：生活页照样可以手动录入，
/// 接上 Health Connect 时换成 [HealthConnectSources]。
abstract interface class LifeSources {
  factory LifeSources([List<LifeAutomaticSource> sources]) = StaticLifeSources;

  /// 默认集合：明确说明每一种自动来源为什么还没有数据。
  static const notConnected = StaticLifeSources([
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

  Future<List<LifeSourceReading>> readings(DateTime day);
}

/// 固定列表的来源集合，用于「未接入」和测试替身。
class StaticLifeSources implements LifeSources {
  const StaticLifeSources([List<LifeAutomaticSource> sources = const []])
    : _sources = sources;

  final List<LifeAutomaticSource> _sources;

  @override
  Future<List<LifeSourceReading>> readings(DateTime day) async {
    final result = <LifeSourceReading>[];
    for (final source in _sources) {
      result.add(await source.readToday(day));
    }
    return result;
  }
}
