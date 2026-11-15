import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_models.dart';

/// 假的 Health Connect 读取边界，供生活模块的测试共用。
class FakeHealthReader implements HealthConnectReader {
  FakeHealthReader({this.snapshot, this.failure});

  HealthConnectDay? snapshot;
  HealthConnectReadFailure? failure;
  Set<LifeMetricKind> permissionGranted = <LifeMetricKind>{};
  int reads = 0;
  int permissionRequests = 0;
  int settingsOpened = 0;

  @override
  Future<HealthConnectDay> readDay(DateTime day) async {
    reads++;
    final failure = this.failure;
    if (failure != null) throw failure;
    return snapshot ??
        const HealthConnectDay.unavailable(
          HealthConnectAvailability.unsupported,
        );
  }

  @override
  Future<Set<LifeMetricKind>> requestPermissions() async {
    permissionRequests++;
    return permissionGranted;
  }

  @override
  Future<void> openSettings() async {
    settingsOpened++;
  }
}

/// 用假读取器搭出的来源集合，行为与真实实现一致。
class FakeHealthSources extends HealthConnectSources {
  FakeHealthSources(this.reader) : super(reader: reader);

  final FakeHealthReader reader;
}

const allMetrics = {
  LifeMetricKind.steps,
  LifeMetricKind.weight,
  LifeMetricKind.bloodPressure,
};
