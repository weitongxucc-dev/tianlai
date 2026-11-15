import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record_repository.dart';

import 'life_health_support.dart';

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  final day = DateTime(2026, 11, 18);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-status-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfi,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  LifeStore storeWith(FakeHealthReader reader) => LifeStore(
    repository.database,
    repository.attachments,
    sources: FakeHealthSources(reader),
  );

  group('自动来源状态映射', () {
    test('未安装：状态为未安装，三项都不授权，并给出下一步', () async {
      final store = storeWith(
        FakeHealthReader(
          snapshot: const HealthConnectDay.unavailable(
            HealthConnectAvailability.notInstalled,
          ),
        ),
      );
      final status = (await store.sourceStatus(day))!;
      expect(status.state, LifeSourceStatusState.notInstalled);
      expect(status.state.label, '未安装');
      expect(status.granted, isEmpty);
      expect(status.authorizationLabel, contains('先解决'));
      expect(status.metricLabel(LifeMetricKind.steps), '未安装');
      expect(status.message, contains('安装'));
      expect(status.isAvailable, isFalse);
    });

    test('需要更新：状态为需要更新', () async {
      final store = storeWith(
        FakeHealthReader(
          snapshot: const HealthConnectDay.unavailable(
            HealthConnectAvailability.updateRequired,
          ),
        ),
      );
      final status = (await store.sourceStatus(day))!;
      expect(status.state, LifeSourceStatusState.updateRequired);
      expect(status.state.label, '需要更新');
      expect(status.message, contains('刷新'));
    });

    test('已安装但未授权：授权显示未授权，三项都是未授权', () async {
      final store = storeWith(
        FakeHealthReader(
          snapshot: const HealthConnectDay(
            availability: HealthConnectAvailability.available,
          ),
        ),
      );
      final status = (await store.sourceStatus(day))!;
      expect(status.state, LifeSourceStatusState.available);
      expect(status.state.label, '已安装');
      expect(status.authorizationLabel, '未授权');
      for (final kind in LifeMetricKind.values) {
        expect(status.metricLabel(kind), '未授权');
      }
      expect(store.canRequestSourcePermissions, isTrue);
    });

    test('已授权：区分今天有数据与今天没有数据', () async {
      final store = storeWith(
        FakeHealthReader(
          snapshot: HealthConnectDay(
            availability: HealthConnectAvailability.available,
            granted: allMetrics,
            steps: 5100,
            stepsAt: DateTime(2026, 11, 18, 9),
          ),
        ),
      );
      final status = (await store.sourceStatus(day))!;
      expect(status.authorizationLabel, contains('步数'));
      expect(status.authorizationLabel, contains('体重'));
      expect(status.metricLabel(LifeMetricKind.steps), '已授权，今天有数据');
      expect(status.metricLabel(LifeMetricKind.weight), '已授权，今天没有数据');
      expect(status.withData, {LifeMetricKind.steps});
    });

    test('读取失败：状态为读取失败，带可操作说明', () async {
      final store = storeWith(
        FakeHealthReader(failure: const HealthConnectReadFailure('系统服务暂时不可用。')),
      );
      final status = (await store.sourceStatus(day))!;
      expect(status.state, LifeSourceStatusState.failure);
      expect(status.message, contains('系统服务暂时不可用'));
    });

    test('没有自动来源时状态为空，不假装有数据', () async {
      final store = LifeStore.of(repository);
      expect(await store.sourceStatus(day), isNull);
      expect(store.canRequestSourcePermissions, isFalse);
    });

    test('打开系统设置会转发给读取器', () async {
      final reader = FakeHealthReader(
        snapshot: const HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: allMetrics,
        ),
      );
      final store = storeWith(reader);
      await store.openSourceSettings();
      expect(reader.settingsOpened, 1);
    });
  });

  group('撤销授权后的展示与数据', () {
    test('撤销授权：数值保留，来源按手动展示，历史不删', () async {
      final reader = FakeHealthReader(
        snapshot: HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: allMetrics,
          steps: 8200,
          stepsAt: DateTime(2026, 11, 18, 18),
        ),
      );
      final store = storeWith(reader);
      await store.syncAutomatic(day);
      var metrics = (await store.day(day))!;
      expect(metrics.steps!.value, 8200);
      expect(metrics.steps!.source, LifeMetricSource.healthConnect);
      expect(
        lifeDisplaySource(metrics.steps!.source, LifeSourceState.connected),
        LifeMetricSource.healthConnect,
      );

      // 用户在系统里撤销授权：来源报未授权，且没有采样值。
      reader.snapshot = const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      );
      final sync = await store.syncAutomatic(day);
      expect(sync.notices, isEmpty);
      metrics = (await store.day(day))!;
      expect(metrics.steps!.value, 8200);
      // 展示层改为手动，但历史记录的来源不被改写。
      expect(
        lifeDisplaySource(
          metrics.steps!.source,
          sync.readings.firstWhere((r) => r.kind == LifeMetricKind.steps).state,
        ),
        LifeMetricSource.manual,
      );
      expect(metrics.steps!.source, LifeMetricSource.healthConnect);
    });

    test('展示来源：自动来源不可用时一律按手动展示', () {
      expect(
        lifeDisplaySource(
          LifeMetricSource.healthConnect,
          LifeSourceState.denied,
        ),
        LifeMetricSource.manual,
      );
      expect(
        lifeDisplaySource(
          LifeMetricSource.healthConnect,
          LifeSourceState.notConnected,
        ),
        LifeMetricSource.manual,
      );
      expect(
        lifeDisplaySource(
          LifeMetricSource.healthConnect,
          LifeSourceState.failed,
        ),
        LifeMetricSource.manual,
      );
      expect(
        lifeDisplaySource(
          LifeMetricSource.healthConnect,
          LifeSourceState.connected,
        ),
        LifeMetricSource.healthConnect,
      );
      expect(
        lifeDisplaySource(LifeMetricSource.manual, LifeSourceState.denied),
        LifeMetricSource.manual,
      );
      expect(
        lifeDisplaySource(
          LifeMetricSource.bluetoothScale,
          LifeSourceState.notConnected,
        ),
        LifeMetricSource.manual,
      );
    });
  });

  group('四种状态的卡片文案', () {
    Future<List<LifeSourceReading>> readingsFor(
      HealthConnectDay snapshot,
    ) async => healthConnectReadings(snapshot, day);

    test('未授权：说明去点「授权」，期间可以手动录入', () async {
      final readings = await readingsFor(
        const HealthConnectDay(
          availability: HealthConnectAvailability.available,
        ),
      );
      for (final reading in readings) {
        expect(reading.state, LifeSourceState.denied);
        expect(reading.message, contains('授权'));
        expect(reading.message, contains('手动录入'));
      }
    });

    test('无数据：说明可以手动补录或刷新', () async {
      final readings = await readingsFor(
        const HealthConnectDay(
          availability: HealthConnectAvailability.available,
          granted: allMetrics,
        ),
      );
      for (final reading in readings) {
        expect(reading.state, LifeSourceState.connected);
        expect(reading.sample, isNull);
        expect(reading.message, contains('手动补录'));
        expect(reading.message, contains('刷新'));
      }
    });

    test('读取失败：说明可以刷新重试或手动录入', () async {
      final store = storeWith(
        FakeHealthReader(failure: const HealthConnectReadFailure('系统服务暂时不可用。')),
      );
      final readings = await store.readings(day);
      for (final reading in readings) {
        expect(reading.state, LifeSourceState.failed);
        expect(reading.message, contains('刷新'));
        expect(reading.message, contains('手动录入'));
      }
    });

    test('手动值优先：说明自动数据不覆盖以及怎么改用自动数据', () async {
      final store = storeWith(
        FakeHealthReader(
          snapshot: HealthConnectDay(
            availability: HealthConnectAvailability.available,
            granted: allMetrics,
            steps: 8200,
            stepsAt: DateTime(2026, 11, 18, 18),
          ),
        ),
      );
      await store.saveSteps(day, 9000);
      final sync = await store.syncAutomatic(day);
      expect(sync.notices.single, contains('手动录入'));
      expect(sync.notices.single, contains('刷新'));
    });
  });
}
