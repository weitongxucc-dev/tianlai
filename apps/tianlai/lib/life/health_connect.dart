import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'life_models.dart';
import 'life_sources.dart';

/// Health Connect 的可用性。
///
/// Android 14+ 把 Health Connect 放进系统（模块化更新）；更早的机型需要用户
/// 安装 Health Connect 应用。三种不可用情况都只影响自动读取，不影响手动录入。
enum HealthConnectAvailability {
  available,
  notInstalled,
  updateRequired,
  unsupported;

  String get message => switch (this) {
    HealthConnectAvailability.available => '已连接 Health Connect。',
    HealthConnectAvailability.notInstalled =>
      '还没有 Health Connect：到应用商店安装后点右上角「自动来源」授权；期间可手动录入。',
    HealthConnectAvailability.updateRequired =>
      'Health Connect 需要更新才能读取：先更新系统里的 Health Connect，'
          '再回来点右上角「自动来源」或「刷新」。',
    HealthConnectAvailability.unsupported =>
      '这台设备不支持 Health Connect：步数、体重、血压继续手动录入。',
  };
}

/// 一次按天读取 Health Connect 的结果。
///
/// 没有数据的字段就是 null，不会填 0：0 步和「没读到」是两件事。
class HealthConnectDay {
  const HealthConnectDay({
    required this.availability,
    this.granted = const <LifeMetricKind>{},
    this.steps,
    this.stepsAt,
    this.weightKg,
    this.weightAt,
    this.systolic,
    this.diastolic,
    this.bloodPressureAt,
  });

  const HealthConnectDay.unavailable(this.availability)
    : granted = const <LifeMetricKind>{},
      steps = null,
      stepsAt = null,
      weightKg = null,
      weightAt = null,
      systolic = null,
      diastolic = null,
      bloodPressureAt = null;

  final HealthConnectAvailability availability;

  /// 已授权的数据类型（只包含 steps / weight / bloodPressure）。
  final Set<LifeMetricKind> granted;

  final int? steps;
  final DateTime? stepsAt;
  final double? weightKg;
  final DateTime? weightAt;
  final int? systolic;
  final int? diastolic;
  final DateTime? bloodPressureAt;

  factory HealthConnectDay.fromChannel(Map<Object?, Object?> value) {
    final state = value['state'] as String?;
    final availability = switch (state) {
      'available' => HealthConnectAvailability.available,
      'updateRequired' => HealthConnectAvailability.updateRequired,
      'notInstalled' => HealthConnectAvailability.notInstalled,
      _ => HealthConnectAvailability.unsupported,
    };
    final granted = <LifeMetricKind>{};
    for (final raw in (value['granted'] as List<Object?>? ?? const [])) {
      final kind = kindFromName(raw);
      if (kind != null) granted.add(kind);
    }
    final steps = value['steps'] as Map<Object?, Object?>?;
    final weight = value['weight'] as Map<Object?, Object?>?;
    final pressure = value['bloodPressure'] as Map<Object?, Object?>?;
    return HealthConnectDay(
      availability: availability,
      granted: granted,
      steps: _intOrNull(steps?['count']),
      stepsAt: _timeOrNull(steps?['recordedAt']),
      weightKg: _doubleOrNull(weight?['kilograms']),
      weightAt: _timeOrNull(weight?['recordedAt']),
      systolic: _intOrNull(pressure?['systolic']),
      diastolic: _intOrNull(pressure?['diastolic']),
      bloodPressureAt: _timeOrNull(pressure?['recordedAt']),
    );
  }
}

/// 读取失败（授权被撤销、系统服务异常等）。页面只展示一句说明，不写任何数值。
class HealthConnectReadFailure implements Exception {
  const HealthConnectReadFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 原生 Health Connect 读取边界。测试用假实现替换。
abstract interface class HealthConnectReader {
  Future<HealthConnectDay> readDay(DateTime day);
  Future<Set<LifeMetricKind>> requestPermissions();

  /// 打开系统里 Health Connect 的权限管理页，用于撤销或调整授权。
  Future<void> openSettings();
}

/// 生活模块与原生 Health Connect 桥共用的通道名。
const healthConnectChannelName = 'app.yanzhen.tianlai/health';

class MethodChannelHealthConnectReader implements HealthConnectReader {
  const MethodChannelHealthConnectReader();

  static const _channel = MethodChannel(healthConnectChannelName);

  /// Do not fetch a day's measurements to render the app directory.
  static Future<List<String>?> grantedKinds() async {
    try {
      return await _channel.invokeListMethod<String>('grantedKinds');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<HealthConnectDay> readDay(DateTime day) async {
    final start = lifeDay(day);
    final end = DateTime(start.year, start.month, start.day + 1);
    try {
      final value = await _channel
          .invokeMapMethod<Object?, Object?>('readDay', {
            'startMillis': start.millisecondsSinceEpoch,
            'endMillis': end.millisecondsSinceEpoch,
          });
      if (value == null) {
        throw const HealthConnectReadFailure('健康数据没有返回内容');
      }
      return HealthConnectDay.fromChannel(value);
    } on MissingPluginException {
      // 没有 Android 通道（测试环境或旧安装包）时按「不支持」降级。
      return const HealthConnectDay.unavailable(
        HealthConnectAvailability.unsupported,
      );
    } on PlatformException {
      throw const HealthConnectReadFailure(
        '这次没有读到健康数据，可能是授权被撤销或系统服务暂时不可用。已有数值保留，手动录入可用。',
      );
    }
  }

  @override
  Future<Set<LifeMetricKind>> requestPermissions() async {
    try {
      final granted = await _channel.invokeListMethod<String>(
        'requestPermissions',
      );
      return {
        for (final raw in granted ?? const <String>[]) ?kindFromName(raw),
      };
    } on MissingPluginException {
      return const <LifeMetricKind>{};
    } on PlatformException {
      throw const HealthConnectReadFailure('没能打开 Health Connect 的授权页，稍后再试一次。');
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<bool>('openSettings');
    } on MissingPluginException {
      return;
    } on PlatformException {
      throw const HealthConnectReadFailure(
        '没能打开系统的健康数据设置页，可以在系统设置里手动找到「健康数据」。',
      );
    }
  }
}

/// Health Connect 作为步数、体重、血压的自动来源。
///
/// 规则：
/// - 没安装 / 需要更新 / 系统不支持 → 静默降级为手动录入，不报错；
/// - 已安装但没授权 → 状态为「未授权」，页面提供授权入口；
/// - 已授权但没有数据 → 状态为「已连接」且没有采样值，不写 0；
/// - 读到数据 → 交给数据层写入，写入规则见 `LifeStore.applyReading`：
///   当天已有手动修改时以用户值为准，自动数据不覆盖。
class HealthConnectSources
    implements LifeSources, LifeSourceControls, LifeSourceStatusProvider {
  const HealthConnectSources({HealthConnectReader? reader})
    : _reader = reader ?? const MethodChannelHealthConnectReader();

  final HealthConnectReader _reader;

  @override
  String get sourceLabel => 'Health Connect';

  @override
  Future<LifeSourceStatus> status(DateTime day) async {
    try {
      final snapshot = await _reader.readDay(day);
      final withData = <LifeMetricKind>{
        if (snapshot.steps != null) LifeMetricKind.steps,
        if (snapshot.weightKg != null) LifeMetricKind.weight,
        if (snapshot.systolic != null && snapshot.diastolic != null)
          LifeMetricKind.bloodPressure,
      };
      return LifeSourceStatus(
        source: sourceLabel,
        state: switch (snapshot.availability) {
          HealthConnectAvailability.available =>
            LifeSourceStatusState.available,
          HealthConnectAvailability.notInstalled =>
            LifeSourceStatusState.notInstalled,
          HealthConnectAvailability.updateRequired =>
            LifeSourceStatusState.updateRequired,
          HealthConnectAvailability.unsupported =>
            LifeSourceStatusState.unsupported,
        },
        granted: snapshot.granted,
        withData: withData,
        checkedAt: DateTime.now(),
        message: snapshot.availability.message,
      );
    } on HealthConnectReadFailure catch (failure) {
      return LifeSourceStatus(
        source: sourceLabel,
        state: LifeSourceStatusState.failure,
        checkedAt: DateTime.now(),
        message: failure.message,
      );
    }
  }

  @override
  Future<void> openSystemSettings() => _reader.openSettings();

  @override
  Future<List<LifeSourceReading>> readings(DateTime day) async {
    try {
      final snapshot = await _reader.readDay(day);
      return healthConnectReadings(snapshot, day);
    } on HealthConnectReadFailure catch (failure) {
      return [
        for (final kind in _kinds)
          LifeSourceReading(
            kind: kind,
            source: LifeMetricSource.healthConnect,
            state: LifeSourceState.failed,
            message:
                '${kind.label}这次没有自动读到：${failure.message}'
                '已有数值保留，可以点「刷新」重试或手动录入。',
          ),
      ];
    }
  }

  @override
  Future<void> requestPermissions() async {
    await _reader.requestPermissions();
  }
}

const _kinds = [
  LifeMetricKind.steps,
  LifeMetricKind.weight,
  LifeMetricKind.bloodPressure,
];

/// 把一次 Health Connect 读取映射成三条页面可直接展示的状态。
List<LifeSourceReading> healthConnectReadings(
  HealthConnectDay snapshot,
  DateTime day,
) {
  if (snapshot.availability != HealthConnectAvailability.available) {
    return [
      for (final kind in _kinds)
        LifeSourceReading(
          kind: kind,
          source: LifeMetricSource.healthConnect,
          state: LifeSourceState.notConnected,
          message: snapshot.availability.message,
        ),
    ];
  }
  return [
    _reading(
      kind: LifeMetricKind.steps,
      snapshot: snapshot,
      day: day,
      granted: snapshot.granted.contains(LifeMetricKind.steps),
      hasValue: snapshot.steps != null,
      emptyMessage:
          'Health Connect 已连接，今天还没有步数：手表或记步应用可能还没同步。'
          '可以先手动补录，晚一点再点「刷新」看看。',
      denialHint: '还没有授权读取步数：点下面的「授权」打开 Health Connect 权限；期间可以手动录入。',
      sample: snapshot.steps == null
          ? null
          : LifeMetricSample(
              kind: LifeMetricKind.steps,
              source: LifeMetricSource.healthConnect,
              recordedAt: snapshot.stepsAt ?? day,
              steps: snapshot.steps,
            ),
      at: snapshot.stepsAt,
    ),
    _reading(
      kind: LifeMetricKind.weight,
      snapshot: snapshot,
      day: day,
      granted: snapshot.granted.contains(LifeMetricKind.weight),
      hasValue: snapshot.weightKg != null,
      emptyMessage:
          'Health Connect 已连接，今天还没有体重：秤或健康应用可能还没同步。'
          '可以先手动补录，晚一点再点「刷新」看看。',
      denialHint: '还没有授权读取体重：点下面的「授权」打开 Health Connect 权限；期间可以手动录入。',
      sample: snapshot.weightKg == null
          ? null
          : LifeMetricSample(
              kind: LifeMetricKind.weight,
              source: LifeMetricSource.healthConnect,
              recordedAt: snapshot.weightAt ?? day,
              weightKg: snapshot.weightKg,
            ),
      at: snapshot.weightAt,
    ),
    _reading(
      kind: LifeMetricKind.bloodPressure,
      snapshot: snapshot,
      day: day,
      granted: snapshot.granted.contains(LifeMetricKind.bloodPressure),
      hasValue: snapshot.systolic != null && snapshot.diastolic != null,
      emptyMessage:
          'Health Connect 已连接，今天还没有血压：血压计或健康应用可能还没同步。'
          '可以先手动补录，晚一点再点「刷新」看看。',
      denialHint: '还没有授权读取血压：点下面的「授权」打开 Health Connect 权限；期间可以手动录入。',
      sample: snapshot.systolic == null || snapshot.diastolic == null
          ? null
          : LifeMetricSample(
              kind: LifeMetricKind.bloodPressure,
              source: LifeMetricSource.healthConnect,
              recordedAt: snapshot.bloodPressureAt ?? day,
              systolic: snapshot.systolic,
              diastolic: snapshot.diastolic,
            ),
      at: snapshot.bloodPressureAt,
    ),
  ];
}

LifeSourceReading _reading({
  required LifeMetricKind kind,
  required HealthConnectDay snapshot,
  required DateTime day,
  required bool granted,
  required bool hasValue,
  required String emptyMessage,
  required String denialHint,
  required LifeMetricSample? sample,
  required DateTime? at,
}) {
  if (!granted) {
    return LifeSourceReading(
      kind: kind,
      source: LifeMetricSource.healthConnect,
      state: LifeSourceState.denied,
      message: denialHint,
    );
  }
  if (!hasValue) {
    return LifeSourceReading(
      kind: kind,
      source: LifeMetricSource.healthConnect,
      state: LifeSourceState.connected,
      message: emptyMessage,
    );
  }
  return LifeSourceReading(
    kind: kind,
    source: LifeMetricSource.healthConnect,
    state: LifeSourceState.connected,
    message:
        'Health Connect 已连接，${at == null ? '今天没有时间戳' : '最近一条是 ${lifeTimeLabel(at)}'}。',
    sample: sample,
  );
}

LifeMetricKind? kindFromName(Object? raw) => switch (raw) {
  'steps' => LifeMetricKind.steps,
  'weight' => LifeMetricKind.weight,
  'bloodPressure' => LifeMetricKind.bloodPressure,
  _ => null,
};

int? _intOrNull(Object? value) => switch (value) {
  final int value => value,
  final num value => value.round(),
  _ => null,
};

double? _doubleOrNull(Object? value) => switch (value) {
  final double value => value,
  final num value => value.toDouble(),
  _ => null,
};

DateTime? _timeOrNull(Object? value) => switch (value) {
  final int value => DateTime.fromMillisecondsSinceEpoch(value),
  final num value => DateTime.fromMillisecondsSinceEpoch(value.round()),
  _ => null,
};

/// 卡片上展示的来源标签。
///
/// 自动来源当前不可用（授权被撤销、没安装、这次读失败）时，已经写下的数值
/// 保留不动，但按「手动」展示：历史上它是自动写入的，现在不再随自动数据变化。
LifeMetricSource lifeDisplaySource(
  LifeMetricSource stored,
  LifeSourceState? currentState,
) {
  if (!stored.isAutomatic) return stored;
  if (currentState == null || currentState.isConnected) return stored;
  return LifeMetricSource.manual;
}

/// 接收系统发来的「权限说明」请求。
///
/// Health Connect 会在用户查看权限时用 `ACTION_SHOW_PERMISSIONS_RATIONALE`
/// 打开本应用：冷启动时用 [takePending] 取一次，运行中用 [requests] 推送。
class HealthRationaleRequests {
  HealthRationaleRequests({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(healthConnectChannelName) {
    _channel.setMethodCallHandler(_handle);
  }

  final MethodChannel _channel;
  final StreamController<void> _controller = StreamController<void>.broadcast();

  Stream<void> get requests => _controller.stream;

  Future<void> _handle(MethodCall call) async {
    if (call.method == 'rationaleRequested') _controller.add(null);
  }

  /// 冷启动时是否有一次待展示的权限说明请求。
  Future<bool> takePending() async {
    try {
      return await _channel.invokeMethod<bool>('hasRationaleRequest') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _controller.close();
  }
}

/// 页面默认的自动来源：Android 上尝试 Health Connect，其他平台只保留手动录入。
LifeSources defaultLifeSources() =>
    defaultTargetPlatform == TargetPlatform.android
    ? const HealthConnectSources()
    : LifeSources.notConnected;
