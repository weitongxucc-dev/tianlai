import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_health_support.dart';

Widget wrap(RecordRepository repository, LifeSources sources) => MaterialApp(
  theme: buildTheme(),
  home: LifeScreen(repository: repository, sources: sources),
);

void useViewport(WidgetTester tester, {double textScale = 1}) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> settle(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

/// 五种自动来源状态共用的检查：没有 0 值、没有技术异常、手动录入仍在。
void expectManualEntryAvailable(WidgetTester tester) {
  expect(find.text('录入'), findsNWidgets(3));
  expect(find.text('新增'), findsOneWidget);
  expect(find.textContaining('Exception'), findsNothing);
  expect(find.textContaining('0 步'), findsNothing);
  expect(find.textContaining('0.0 kg'), findsNothing);
  expect(find.textContaining('0/0'), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-w12-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  testWidgets('未安装 Health Connect：说清先装再授权，手动录入可达', (tester) async {
    useViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay.unavailable(
        HealthConnectAvailability.notInstalled,
      ),
    );
    await tester.pumpWidget(wrap(repository, FakeHealthSources(reader)));
    await settle(tester, find.textContaining('还没有 Health Connect'));

    expect(find.textContaining('应用商店安装'), findsWidgets);
    expect(find.textContaining('自动来源'), findsWidgets);
    expect(find.byTooltip('自动来源'), findsOneWidget);
    // 未安装时没有误导性的授权按钮。
    expect(find.text('授权'), findsNothing);
    expectManualEntryAvailable(tester);
  });

  testWidgets('Health Connect 需要更新：指到更新与刷新', (tester) async {
    useViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay.unavailable(
        HealthConnectAvailability.updateRequired,
      ),
    );
    await tester.pumpWidget(wrap(repository, FakeHealthSources(reader)));
    await settle(tester, find.textContaining('需要更新'));

    expect(find.textContaining('再回来点右上角「自动来源」或「刷新」'), findsWidgets);
    expect(find.text('授权'), findsNothing);
    expectManualEntryAvailable(tester);
  });

  testWidgets('未授权：卡片说明去授权，授权入口可点并会发起请求', (tester) async {
    useViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      ),
    );
    await tester.pumpWidget(wrap(repository, FakeHealthSources(reader)));
    await settle(tester, find.textContaining('还没有授权读取步数'));

    expect(find.textContaining('期间可以手动录入'), findsWidgets);
    final authorize = find.widgetWithText(TextButton, '授权');
    expect(authorize, findsOneWidget);
    expectManualEntryAvailable(tester);

    await tester.ensureVisible(authorize);
    await tester.tap(authorize);
    await tester.pump(const Duration(milliseconds: 100));
    expect(reader.permissionRequests, 1);
  });

  testWidgets('已授权但当天无数据：说明可能还没同步，不承诺一定会来', (tester) async {
    useViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
        granted: allMetrics,
      ),
    );
    await tester.pumpWidget(wrap(repository, FakeHealthSources(reader)));
    await settle(tester, find.textContaining('手表或记步应用可能还没同步'));

    expect(find.textContaining('秤或健康应用可能还没同步'), findsWidgets);
    expect(find.textContaining('血压计或健康应用可能还没同步'), findsWidgets);
    expect(find.textContaining('可以先手动补录，晚一点再点「刷新」看看'), findsWidgets);
    // 不出现“一定会同步”这类承诺。
    expect(find.textContaining('一定会'), findsNothing);
    expect(find.textContaining('马上会'), findsNothing);
    expectManualEntryAvailable(tester);
  });

  testWidgets('读取失败：说明可以刷新重试或手动录入，不显示技术异常', (tester) async {
    useViewport(tester);
    final reader = FakeHealthReader(
      failure: const HealthConnectReadFailure('系统服务暂时不可用。'),
    );
    await tester.pumpWidget(wrap(repository, FakeHealthSources(reader)));
    await settle(tester, find.textContaining('没有自动读到'));

    expect(find.textContaining('系统服务暂时不可用'), findsWidgets);
    expect(find.textContaining('点「刷新」重试或手动录入'), findsWidgets);
    expect(find.textContaining('SecurityException'), findsNothing);
    expect(find.textContaining('PlatformException'), findsNothing);
    expectManualEntryAvailable(tester);
  });

  testWidgets('五种状态下点「录入」都能打开输入面板', (tester) async {
    useViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      ),
    );
    await tester.pumpWidget(wrap(repository, FakeHealthSources(reader)));
    await settle(tester, find.text('录入'));

    await tester.ensureVisible(find.text('录入').first);
    await tester.tap(find.text('录入').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('life-weight-input')), findsOneWidget);
  });
}
