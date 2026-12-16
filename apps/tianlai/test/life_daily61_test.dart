import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_screen_test.dart' show pumpUi, useTallViewport, waitFor;

void main() {
  sqfliteFfiInit();
  final previous = DateTime(2025, 12, 31);
  final today = DateTime(2026, 1, 1);
  late RecordRepository repo;
  late LifeStore store;
  late String path;

  Future<void> open() async {
    repo = await RecordRepository.open(
      path,
      factory: databaseFactoryFfiNoIsolate,
    );
    store = LifeStore.of(repo);
  }

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('life-daily61-');
    addTearDown(() => dir.delete(recursive: true));
    path = '${dir.path}/daily.db';
    await open();
    addTearDown(() => repo.close());
    await store.saveBloodPressure(
      previous,
      systolic: 118,
      diastolic: 76,
      pulse: 68,
    );
    await store.saveBloodPressure(
      today,
      systolic: 123,
      diastolic: 79,
      pulse: 73,
    );
  });

  Future<void> home(WidgetTester tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: LifeScreen(
          repository: repo,
          sources: LifeSources.notConnected,
          now: () => today,
        ),
      ),
    );
    await waitFor(tester, find.text('时间轴'));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await waitFor(tester, finder);
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await pumpUi(tester);
    await tester.pumpAndSettle();
  }

  Future<void> previousEditor(
    WidgetTester tester,
    LifeHealthMetric metric,
  ) async {
    await tap(tester, find.byKey(ValueKey('life-metric-${metric.name}')));
    await tap(tester, find.byTooltip('前一天'));
    await tap(tester, find.text('录入${metric.label}'));
  }

  test('心率面板打开期间血压变化，旧表单不能把新值改回去', () async {
    final old = (await store.day(previous))!.bloodPressure!.value;
    await store.saveBloodPressure(
      previous,
      systolic: 121,
      diastolic: 72,
      pulse: 70,
    );
    await expectLater(
      store.saveBloodPressure(
        previous,
        systolic: old.systolic,
        diastolic: old.diastolic,
        expected: old,
      ),
      throwsA(isA<RecordConflict>()),
    );
    expect(
      (await store.day(previous))!.bloodPressure!.value,
      const LifeBloodPressure(systolic: 121, diastolic: 72, pulse: 70),
    );
    expect(await store.revisions(day: previous), hasLength(2));
  });

  testWidgets('首页录入后修改饮食，历史清除血压会说明连带心率，取消后跨日重开数据不变', (tester) async {
    await home(tester);
    await tap(tester, find.byTooltip('指标录入'));
    for (final (kind, fields) in [
      ('weight', {'weight': '67.2'}),
      ('steps', {'steps': '0'}),
      ('bloodPressure', {'systolic': '125', 'diastolic': '78'}),
    ]) {
      await tap(tester, find.byKey(ValueKey('metric-tab-$kind')));
      await tap(tester, find.byKey(const ValueKey('precise-input')));
      for (final field in fields.entries) {
        await tester.enterText(
          find.byKey(ValueKey('life-entry-${field.key}')),
          field.value,
        );
      }
      await tap(tester, find.text('完成'));
    }
    await tester.enterText(find.byKey(const ValueKey('life-entry-meal')), '豆浆');
    await tap(tester, find.widgetWithText(TextButton, '保存'));
    await tap(tester, find.text('豆浆'));
    await tester.enterText(find.byKey(const Key('life-diet-name')), '无糖豆浆');
    await tap(tester, find.text('保存'));
    await waitFor(tester, find.text('无糖豆浆'));
    await previousEditor(tester, LifeHealthMetric.pressure);
    await tap(tester, find.text('清除血压'));
    final dialog = find.byType(AlertDialog);
    for (final detail in ['2025年12月31日', '118/76', '心率', '68 次/分']) {
      expect(
        find.descendant(of: dialog, matching: find.textContaining(detail)),
        findsOneWidget,
      );
    }
    await tap(tester, find.descendant(of: dialog, matching: find.text('取消')));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await repo.close();
      await open();
      final saved = (await store.day(today))!;
      expect(saved.weight!.value, 67.2);
      expect(saved.steps!.value, 0);
      expect(
        saved.bloodPressure!.value,
        const LifeBloodPressure(systolic: 125, diastolic: 78, pulse: 73),
      );
      expect((await store.dietFor(today)).single.name, '无糖豆浆');
      expect(await store.dietFor(previous), isEmpty);
      expect(await store.revisions(day: previous), hasLength(1));
    });
  });

  testWidgets('心率历史跨年回看，清除前可取消，确认后只清选中日的心率', (tester) async {
    await home(tester);
    await previousEditor(tester, LifeHealthMetric.pulse);
    await tap(tester, find.textContaining('清除'));
    expect(
      (await tester.runAsync(
        () => store.day(previous),
      ))!.bloodPressure?.value.pulse,
      68,
    );
    expect(find.textContaining('2025年12月31日'), findsWidgets);
    await tap(
      tester,
      find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')),
    );
    expect(find.byKey(const Key('life-pulse-input')), findsOneWidget);
    await tap(tester, find.text('清除心率'));
    await tap(tester, find.text('确认清除'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await repo.close();
      await open();
      expect(
        (await store.day(previous))!.bloodPressure!.value,
        const LifeBloodPressure(systolic: 118, diastolic: 76),
      );
      expect((await store.day(today))!.bloodPressure!.value.pulse, 73);
      expect(await store.revisions(day: previous), hasLength(2));
    });
  });
}
