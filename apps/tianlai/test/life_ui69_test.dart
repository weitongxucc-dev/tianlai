import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_screen_test.dart' show pumpUi, waitFor, waitUntilGone;

void main() {
  sqfliteFfiInit();

  testWidgets('320dp 双倍字号可在历史血压表单核对、取消清除和修正保存', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final directory = Directory.systemTemp.createTempSync('life-ui69-');
    addTearDown(() => directory.delete(recursive: true));
    final today = DateTime(2027, 1, 1);
    final yesterday = DateTime(2026, 12, 31);
    final repo = (await tester.runAsync(
      () => RecordRepository.open(
        path.join(directory.path, 'daily.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      ),
    ))!;
    addTearDown(repo.close);
    final store = LifeStore.of(repo);
    await tester.runAsync(() async {
      await store.saveBloodPressure(
        today,
        systolic: 128,
        diastolic: 79,
        pulse: 71,
      );
      await store.saveBloodPressure(
        yesterday,
        systolic: 118,
        diastolic: 76,
        pulse: 68,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: LifeScreen(
          repository: repo,
          sources: LifeSources.notConnected,
          now: () => today,
        ),
      ),
    );

    Future<void> tap(Finder finder) async {
      await waitFor(tester, finder);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      expect(finder.hitTestable(), findsOneWidget);
      await tester.tap(finder);
      await pumpUi(tester);
      expect(tester.takeException(), isNull);
    }

    await tap(find.byTooltip('日历'));
    final picker = find.byType(DatePickerDialog);
    final strings = MaterialLocalizations.of(tester.element(picker));
    await tap(
      find.descendant(
        of: picker,
        matching: find.text(strings.cancelButtonLabel),
      ),
    );
    expect(find.textContaining(dateLabel(today)), findsOneWidget);
    await tap(find.byKey(const Key('life-metric-pressure')));
    await tap(find.byTooltip('前一天'));
    final historyDay = find.byKey(const Key('trend-focus-day'));
    expect(tester.widget<Text>(historyDay).data, dateLabel(yesterday));
    await tap(find.text('录入血压'));
    final systolic = find.byKey(const Key('life-systolic-input'));
    final diastolic = find.byKey(const Key('life-diastolic-input'));
    final pulse = find.byKey(const Key('life-pulse-input'));
    await waitFor(tester, systolic);
    for (final (field, initial) in [(systolic, '118'), (diastolic, '76')]) {
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      final input = tester.widget<EditableText>(editable);
      final width = TextPainter(
        text: TextSpan(text: initial, style: input.style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(tester.element(field)),
      )..layout();
      expect(tester.getSize(editable).width, greaterThanOrEqualTo(width.width));
      width.dispose();
    }

    final clear = find.widgetWithText(TextButton, '清除血压');
    final cancel = find.widgetWithText(TextButton, '取消');
    final save = find.widgetWithText(FilledButton, '保存');
    for (final action in [clear, cancel, save]) {
      final size = tester.getSize(action);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    await tap(clear);
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining(dateLabel(yesterday)),
      ),
      findsOneWidget,
    );
    await tap(find.descendant(of: dialog, matching: find.text('取消')));
    expect(tester.widget<TextField>(systolic).controller!.text, '118');
    expect(tester.widget<TextField>(pulse).controller!.text, '68');

    await tester.enterText(systolic, '90');
    await tester.enterText(diastolic, '95');
    await tap(save);
    expect(find.textContaining('收缩压必须大于舒张压'), findsOneWidget);
    expect(tester.widget<TextField>(diastolic).controller!.text, '95');
    await tester.enterText(systolic, '122');
    await tester.enterText(diastolic, '78');
    await tap(save);
    await waitUntilGone(tester, systolic);
    await waitFor(tester, find.textContaining('122/78'));
    expect(tester.widget<Text>(historyDay).data, dateLabel(yesterday));
    await tester.runAsync(() async {
      expect(
        (await store.day(yesterday))!.bloodPressure!.value,
        const LifeBloodPressure(systolic: 122, diastolic: 78, pulse: 68),
      );
      expect(
        (await store.day(today))!.bloodPressure!.value,
        const LifeBloodPressure(systolic: 128, diastolic: 79, pulse: 71),
      );
      expect(await store.revisions(day: yesterday), hasLength(2));
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
  });
}
