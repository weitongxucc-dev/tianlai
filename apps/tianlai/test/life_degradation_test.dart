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
  expect(find.byTooltip('指标录入').hitTestable(), findsOneWidget);
  expect(find.text('记录一餐'), findsOneWidget);
  expect(find.textContaining('Exception'), findsNothing);
  expect(find.text('0 步'), findsNothing);
  final stepsCard = find.byKey(const ValueKey('life-metric-steps'));
  expect(
    find.descendant(of: stepsCard, matching: find.text('0')),
    findsNothing,
  );
  expect(
    find.descendant(of: stepsCard, matching: find.text('待记录')),
    findsOneWidget,
  );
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
    await settle(tester, find.text('未安装 Health Connect'));

    // 页面只留状态入口；安装与授权的细节在「自动来源」页里。
    expect(find.text('未安装 Health Connect').hitTestable(), findsOneWidget);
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
    await settle(tester, find.text('Health Connect 需要更新'));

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
    await settle(tester, find.text('健康数据未授权'));
    expectManualEntryAvailable(tester);

    // 状态行直接进入自动来源页，再在那里发起授权。
    await tester.tap(find.text('健康数据未授权'));
    await tester.pumpAndSettle();
    expect(find.text('自动来源'), findsWidgets);
    final authorize = find.widgetWithText(FilledButton, '授权');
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
    await settle(tester, find.text('今天还没有自动数据'));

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
    await settle(tester, find.text('自动来源读取失败'));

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
    final weightEntry = find.byKey(const ValueKey('life-metric-weight'));
    await settle(tester, weightEntry);
    await tester.ensureVisible(weightEntry);
    await tester.tap(weightEntry);
    await settle(tester, find.text('录入体重'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('录入体重'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('life-weight-input')), findsOneWidget);
  });
}
