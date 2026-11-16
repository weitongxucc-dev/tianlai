import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_health_rationale_screen.dart';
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
  tester.view.devicePixelRatio = 1.0;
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

    final authorize = find.widgetWithText(TextButton, '授权');
    await tester.ensureVisible(authorize);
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
        systolic: 120,
        diastolic: 80,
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
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byTooltip('自动来源'));
    expect(find.byTooltip('自动来源').hitTestable(), findsOneWidget);
    await scrollThrough(tester, steps: 8);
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
