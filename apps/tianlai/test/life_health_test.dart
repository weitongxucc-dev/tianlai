import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record_repository.dart';

/// 假的 Health Connect 读取边界：本机没有设备，只能用固定快照验证映射与写入规则。
class _FakeHealthReader implements HealthConnectReader {
  _FakeHealthReader({this.snapshot, this.failure});

  HealthConnectDay? snapshot;
  HealthConnectReadFailure? failure;
  Set<LifeMetricKind> granted = <LifeMetricKind>{};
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
    return granted;
  }

  @override
  Future<void> openSettings() async {
    settingsOpened++;
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  final day = DateTime(2026, 11, 17);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-health-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfi,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  LifeStore storeWith(_FakeHealthReader reader) => LifeStore(
    repository.database,
    repository.attachments,
    sources: HealthConnectSources(reader: reader),
  );

  test('没有安装 Health Connect：静默降级为手动，不报错也不写 0', () async {
    final store = storeWith(
      _FakeHealthReader(
        snapshot: const HealthConnectDay.unavailable(
          HealthConnectAvailability.notInstalled,
        ),
      ),
    );
    final sync = await store.syncAutomatic(day);
    expect(sync.readings.length, 3);
    for (final reading in sync.readings) {
      expect(reading.state, LifeSourceState.notConnected);
      expect(reading.sample, isNull);
      expect(reading.message, contains('手动录入'));
    }
    expect(sync.notices, isEmpty);
    final metrics = await store.day(day);
    expect(metrics, isNull);

    // 手动录入照样可用，来源标为手动。
    await store.saveSteps(day, 3200);
    final saved = (await store.day(day))!;
    expect(saved.steps!.value, 3200);
    expect(saved.steps!.source, LifeMetricSource.manual);
    expect(saved.steps!.manualEdited, isTrue);
  });

  test('已安装但未授权：报未授权并可请求权限，不写数值', () async {
    final reader = _FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      ),
    );
    final store = storeWith(reader);
    final sync = await store.syncAutomatic(day);
    for (final reading in sync.readings) {
      expect(reading.state, LifeSourceState.denied);
      expect(reading.sample, isNull);
    }
    expect(store.canRequestSourcePermissions, isTrue);
    await store.requestSourcePermissions();
    expect(reader.permissionRequests, 1);
    expect(await store.day(day), isNull);
  });

  test('已授权但没有数据：状态已连接、不写 0', () async {
    final store = storeWith(
      _FakeHealthReader(
        snapshot: const HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: {
            LifeMetricKind.steps,
            LifeMetricKind.weight,
            LifeMetricKind.bloodPressure,
          },
        ),
      ),
    );
    final sync = await store.syncAutomatic(day);
    for (final reading in sync.readings) {
      expect(reading.state, LifeSourceState.connected);
      expect(reading.sample, isNull);
      expect(reading.message, contains('还没有'));
    }
    expect(await store.day(day), isNull);
  });

  test('读到步数：写入并标为自动', () async {
    final recordedAt = DateTime(2026, 11, 17, 18, 20);
    final store = storeWith(
      _FakeHealthReader(
        snapshot: HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: const {LifeMetricKind.steps},
          steps: 8200,
          stepsAt: recordedAt,
        ),
      ),
    );
    final sync = await store.syncAutomatic(day);
    final steps = sync.readings.firstWhere(
      (reading) => reading.kind == LifeMetricKind.steps,
    );
    expect(steps.state, LifeSourceState.connected);
    expect(steps.sample!.steps, 8200);

    final metrics = (await store.day(day))!;
    expect(metrics.steps!.value, 8200);
    expect(metrics.steps!.source, LifeMetricSource.healthConnect);
    expect(metrics.steps!.manualEdited, isFalse);
    expect(metrics.weight, isNull);
    expect(metrics.bloodPressure, isNull);
    expect(sync.notices, isEmpty);
  });

  test('当天已有手动值：自动数据不覆盖，并给出说明', () async {
    final store = storeWith(
      _FakeHealthReader(
        snapshot: HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: const {LifeMetricKind.steps},
          steps: 8200,
          stepsAt: DateTime(2026, 11, 17, 18),
        ),
      ),
    );
    await store.saveSteps(day, 9000);
    final sync = await store.syncAutomatic(day);
    expect(sync.notices, isNotEmpty);
    expect(sync.notices.first, contains('手动录入'));
    final metrics = (await store.day(day))!;
    expect(metrics.steps!.value, 9000);
    expect(metrics.steps!.source, LifeMetricSource.manual);

    // 用户之后再改一次，仍然以用户值为准。
    await store.saveSteps(day, 9500);
    await store.syncAutomatic(day);
    expect((await store.day(day))!.steps!.value, 9500);
  });

  test('用户先手动改过，再读自动数据：保持手动值', () async {
    final store = storeWith(
      _FakeHealthReader(
        snapshot: HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: const {LifeMetricKind.weight},
          weightKg: 66.4,
          weightAt: DateTime(2026, 11, 17, 7),
        ),
      ),
    );
    await store.saveWeight(day, 67.2);
    await store.syncAutomatic(day);
    final weight = (await store.day(day))!.weight!;
    expect(weight.value, 67.2);
    expect(weight.source, LifeMetricSource.manual);
  });

  test('读取失败：不写任何数值，返回可操作说明', () async {
    final store = storeWith(
      _FakeHealthReader(failure: const HealthConnectReadFailure('系统服务暂时不可用。')),
    );
    final sync = await store.syncAutomatic(day);
    for (final reading in sync.readings) {
      expect(reading.state, LifeSourceState.failed);
      expect(reading.message, contains('系统服务暂时不可用'));
    }
    expect(await store.day(day), isNull);

    // 失败之后手动录入不受影响。
    await store.saveWeight(day, 66.0);
    expect((await store.day(day))!.weight!.value, 66.0);
  });

  test('体重按一位小数取整，血压必须成对且收缩压大于舒张压', () async {
    final safe = storeWith(
      _FakeHealthReader(
        snapshot: HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: const {LifeMetricKind.weight, LifeMetricKind.bloodPressure},
          weightKg: 68.44,
          weightAt: DateTime(2026, 11, 17, 7),
          systolic: 118,
          diastolic: 76,
          bloodPressureAt: DateTime(2026, 11, 17, 8),
        ),
      ),
    );
    await safe.syncAutomatic(day);
    final metrics = (await safe.day(day))!;
    expect(metrics.weight!.value, 68.4);
    expect(metrics.bloodPressure!.value.systolic, 118);
    expect(metrics.bloodPressure!.value.diastolic, 76);
    expect(metrics.bloodPressure!.value.pulse, isNull);

    // 反向血压：拒绝写入并说明，不抛到页面。
    final broken = storeWith(
      _FakeHealthReader(
        snapshot: HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: const {LifeMetricKind.bloodPressure},
          systolic: 80,
          diastolic: 90,
          bloodPressureAt: DateTime(2026, 11, 17, 8),
        ),
      ),
    );
    final sync = await broken.syncAutomatic(day);
    expect(sync.notices, isNotEmpty);
    expect(sync.notices.first, contains('没有通过校验'));
    // 反向血压没有被写入，上午那条正常记录原样保留。
    final kept = (await broken.day(day))!;
    expect(kept.bloodPressure!.value.systolic, 118);
    expect(kept.bloodPressure!.value.diastolic, 76);
  });

  test('Health Connect 需要更新时也只提示，不影响手动录入', () async {
    final store = storeWith(
      _FakeHealthReader(
        snapshot: const HealthConnectDay.unavailable(
          HealthConnectAvailability.updateRequired,
        ),
      ),
    );
    final sync = await store.syncAutomatic(day);
    expect(sync.readings.first.message, contains('更新'));
    expect(sync.readings.first.state, LifeSourceState.notConnected);
  });

  test('默认来源集合没有可授权入口，只说明未接入', () async {
    final store = LifeStore.of(repository);
    expect(store.canRequestSourcePermissions, isFalse);
    await store.requestSourcePermissions();
    final readings = await store.readings(day);
    expect(readings.length, 3);
    expect(
      readings.every(
        (reading) => reading.state == LifeSourceState.notConnected,
      ),
      isTrue,
    );
  });

  test('Health Connect 读取器的通道映射与失败降级', () async {
    // 直接验证渠道返回值解析：state、granted、三类数值与时间戳。
    final snapshot = HealthConnectDay.fromChannel({
      'state': 'available',
      'granted': ['steps', 'bloodPressure'],
      'steps': {'count': 4321, 'recordedAt': day.millisecondsSinceEpoch},
      'weight': null,
      'bloodPressure': {
        'systolic': 122,
        'diastolic': 78,
        'recordedAt': day.millisecondsSinceEpoch,
      },
    });
    expect(snapshot.availability, HealthConnectAvailability.available);
    expect(snapshot.granted, {
      LifeMetricKind.steps,
      LifeMetricKind.bloodPressure,
    });
    expect(snapshot.steps, 4321);
    expect(snapshot.weightKg, isNull);
    expect(snapshot.systolic, 122);
    expect(snapshot.diastolic, 78);

    final readings = healthConnectReadings(snapshot, day);
    expect(readings.length, 3);
    expect(readings[0].sample!.steps, 4321);
    expect(readings[1].state, LifeSourceState.denied);
    expect(readings[2].sample!.systolic, 122);
  });
}
