import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_health_rationale_screen.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources_screen.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_health_support.dart';

Widget wrapScreen(Widget child) =>
    MaterialApp(theme: buildTheme(), home: child);

/// 窄一点的手机 + 2 倍字体：最容易暴露溢出的组合。
void useLargeFont(WidgetTester tester) {
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 2.0;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 120; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

/// 一路往下滚，边滚边确认没有溢出/布局异常。
Future<void> scrollThrough(WidgetTester tester, {int steps = 6}) async {
  for (var index = 0; index < steps; index++) {
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(tester.takeException(), isNull);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-w12-layout-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  testWidgets('2 倍字体：空数据的生活页不溢出，录入与授权都可达', (tester) async {
    useLargeFont(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      ),
    );
    await tester.pumpWidget(
      wrapScreen(
        LifeScreen(repository: repository, sources: FakeHealthSources(reader)),
      ),
    );
    await waitFor(tester, find.text('录入'));
    expect(tester.takeException(), isNull);

    final authorize = find.text('健康数据未授权');
    await tester.scrollUntilVisible(
      authorize,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(authorize.hitTestable(), findsOneWidget);

    await scrollThrough(tester);
  });

  testWidgets('2 倍字体：有数据与饮食的生活页不溢出，按钮可达', (tester) async {
    useLargeFont(tester);
    final today = DateTime.now();
    await tester.runAsync(() async {
      final store = LifeStore(repository.database, repository.attachments);
      await store.saveWeight(today, 68.4);
      await store.saveSteps(today, 8200);
      await store.saveBloodPressure(
        today,
        systolic: 198,
        diastolic: 116,
        pulse: 72,
      );
      await store.addDiet(
        eatenAt: DateTime(today.year, today.month, today.day, 12),
        name: '番茄炒蛋',
        portion: '一小碗',
        calories: 260,
      );
    });

    await tester.pumpWidget(
      wrapScreen(
        LifeScreen(
          repository: repository,
          sources: FakeHealthSources(
            FakeHealthReader(
              snapshot: HealthConnectDay(
                availability: HealthConnectAvailability.available,
                granted: allMetrics,
                steps: 8000,
                stepsAt: today,
              ),
            ),
          ),
        ),
      ),
    );
    await waitFor(tester, find.text('8,200'));
    final ring = find.byKey(const ValueKey('life-step-ring'));
    expect(tester.getSemantics(ring).value, '82%');
    expect(ring, paintsExactlyCountTimes(#drawArc, 1));
    expect(tester.takeException(), isNull);

    final pressure = find.text('198/116');
    await tester.ensureVisible(pressure);
    await tester.pump();
    expect(pressure.hitTestable(), findsOneWidget);
    final steps = find.text('8,200');
    await tester.ensureVisible(steps);
    await tester.pump();
    await tester.tap(steps);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '100000');
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await waitFor(tester, find.text('100,000'));
    expect(tester.getSemantics(ring).value, '1000%');
    await tester.ensureVisible(find.byTooltip('自动来源'));
    expect(find.byTooltip('自动来源').hitTestable(), findsOneWidget);
    await scrollThrough(tester, steps: 8);
  });

  testWidgets('390dp：双列矩阵、7 日缺测与 30 日切换使用本地数据', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = DateTime.now();
    DateTime daysAgo(int days) =>
        DateTime(today.year, today.month, today.day - days);
    final store = LifeStore.of(repository);
    await tester.runAsync(() async {
      await store.saveWeight(today, 68.4);
      await store.saveWeight(daysAgo(7), 68.7);
      await store.saveWeight(daysAgo(3), 68.1);
      await store.saveSteps(daysAgo(2), 2000);
      await store.saveSteps(daysAgo(4), 0);
      await store.saveSteps(daysAgo(5), 1500);
      await store.saveBloodPressure(daysAgo(1), systolic: 118, diastolic: 76);
    });
    await tester.pumpWidget(
      wrapScreen(
        LifeScreen(
          repository: repository,
          sources: FakeHealthSources(
            FakeHealthReader(
              snapshot: const HealthConnectDay(
                availability: HealthConnectAvailability.notInstalled,
              ),
            ),
          ),
        ),
      ),
    );
    await waitFor(tester, find.text('记今日'));

    Finder keyed(String key) => find.byKey(ValueKey(key));
    final steps = keyed('life-metric-steps');
    final weight = keyed('life-metric-weight');
    final pressure = keyed('life-metric-pressure');
    final diet = keyed('life-metric-diet');
    expect(tester.getTopLeft(steps).dy, tester.getTopLeft(weight).dy);
    expect(tester.getTopLeft(pressure).dy, tester.getTopLeft(diet).dy);
    expect(tester.getTopLeft(steps).dx, lessThan(tester.getTopLeft(weight).dx));
    expect(
      tester.getTopLeft(pressure).dy,
      greaterThan(tester.getTopLeft(steps).dy),
    );
    expect(
      find.descendant(of: steps, matching: find.text('—')),
      findsOneWidget,
    );
    expect(find.text('-0.3 kg'), findsOneWidget);
    expect(find.text('昨日记录'), findsOneWidget);
    expect(find.text('今日待录入'), findsOneWidget);
    final ring = keyed('life-step-ring');
    expect(tester.getSemantics(ring).value, '今天未记录');
    expect(
      tester.getSemantics(keyed('life-micro-steps')).label,
      contains('已记录 3 天'),
    );
    expect(
      tester.getSemantics(keyed('life-micro-weight')).label,
      contains('已记录 2 天'),
    );
    final bars = find.descendant(
      of: keyed('life-micro-steps'),
      matching: find.byType(CustomPaint),
    );
    expect(bars, paintsExactlyCountTimes(#drawRRect, 3));
    final weightMicro = find.descendant(
      of: keyed('life-micro-weight'),
      matching: find.byType(CustomPaint),
    );
    expect(weightMicro, paintsExactlyCountTimes(#drawPath, 0));

    final segment = find.widgetWithText(SegmentedButton<bool>, '步数');
    await tester.scrollUntilVisible(
      segment,
      230,
      scrollable: find.byType(Scrollable).first,
    );
    final stepTab = find.descendant(of: segment, matching: find.text('步数'));
    await tester.ensureVisible(stepTab);
    await tester.pumpAndSettle();
    expect(stepTab.hitTestable(), findsOneWidget);
    await tester.tap(stepTab);
    await tester.pumpAndSettle();
    expect(find.text('已记录 3/30 天'), findsOneWidget);
    expect(find.text('1,167'), findsOneWidget);
    expect(find.text('2,000'), findsOneWidget);
    // 两个连续记录绘制一次填充和折线，与独立记录之间保持断开。
    expect(keyed('life-trend-步数'), paintsExactlyCountTimes(#drawPath, 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('390dp、2 倍字体：今日录入可校验、保存并刷新首页', (tester) async {
    useLargeFont(tester);
    tester.view.physicalSize = const Size(780, 1688);
    final store = LifeStore.of(repository);
    final today = DateTime.now();
    await tester.runAsync(
      () =>
          store.saveWeight(today, 68.4, source: LifeMetricSource.healthConnect),
    );
    await tester.pumpWidget(
      wrapScreen(
        LifeScreen(
          repository: repository,
          sources: FakeHealthSources(
            FakeHealthReader(
              snapshot: const HealthConnectDay(
                availability: HealthConnectAvailability.available,
                granted: allMetrics,
              ),
            ),
          ),
        ),
      ),
    );
    await waitFor(tester, find.text('记今日'));
    final stepsCard = find.byKey(const ValueKey('life-metric-steps'));
    final weightCard = find.byKey(const ValueKey('life-metric-weight'));
    expect(tester.getTopLeft(stepsCard).dx, tester.getTopLeft(weightCard).dx);
    expect(
      tester.getTopLeft(stepsCard).dy,
      lessThan(tester.getTopLeft(weightCard).dy),
    );
    await tester.tap(find.byTooltip('指标录入'));
    await tester.pumpAndSettle();
    expect(find.text('今日生活录入'), findsOneWidget);
    expect(find.text('已连接'), findsOneWidget);
    final steps = find.byKey(const ValueKey('life-entry-steps'));
    final systolic = find.byKey(const ValueKey('life-entry-systolic'));
    final diastolic = find.byKey(const ValueKey('life-entry-diastolic'));
    final meal = find.byKey(const ValueKey('life-entry-meal'));
    final save = find.widgetWithText(FilledButton, '保存');
    await tester.ensureVisible(steps);
    await tester.enterText(steps, '0');
    await tester.ensureVisible(systolic);
    await tester.enterText(systolic, '118');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('收缩压和舒张压需要一起填写。'), findsOneWidget);
    await tester.ensureVisible(diastolic);
    await tester.enterText(diastolic, '76');
    await tester.ensureVisible(meal);
    await tester.enterText(meal, '番茄炒蛋');
    expect(tester.takeException(), isNull);
    await tester.tap(save);
    await waitFor(tester, find.text('步数达成 0% · 饮食 1 条已计入'));
    final stored = (await tester.runAsync(() => store.day(today)))!;
    expect(stored.steps?.value, 0);
    expect(stored.weight?.source, LifeMetricSource.healthConnect);
    expect(stored.bloodPressure?.value.valueLabel, '118/76');
    expect(
      (await tester.runAsync(() => store.dietFor(today)))!.single.name,
      '番茄炒蛋',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('2 倍字体：权限说明页不溢出，两个按钮都可达', (tester) async {
    useLargeFont(tester);
    await tester.pumpWidget(
      wrapScreen(
        LifeHealthRationaleScreen(
          repository: repository,
          sources: FakeHealthSources(
            FakeHealthReader(
              snapshot: const HealthConnectDay(
                availability: HealthConnectAvailability.available,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('去授权'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await waitFor(tester, find.text('去授权'));
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('在系统里管理权限'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('在系统里管理权限').hitTestable(), findsOneWidget);
    expect(find.text('去授权').hitTestable(), findsOneWidget);

    await scrollThrough(tester);
  });

  testWidgets('2 倍字体：自动来源设置页不溢出', (tester) async {
    useLargeFont(tester);
    await tester.pumpWidget(
      wrapScreen(
        LifeSourcesScreen(
          repository: repository,
          sources: FakeHealthSources(
            FakeHealthReader(
              snapshot: HealthConnectDay(
                availability: HealthConnectAvailability.available,
                granted: allMetrics,
                steps: 4000,
                stepsAt: DateTime(2026, 11, 18, 9),
              ),
            ),
          ),
        ),
      ),
    );
    await waitFor(tester, find.text('重新授权'));
    expect(tester.takeException(), isNull);
    await scrollThrough(tester);
  });
}
