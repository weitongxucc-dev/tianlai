import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/records_screen.dart';
import 'package:tianlai/ui/app_theme.dart';

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

Future<void> waitUntilGone(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump();
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsNothing);
}

Future<void> insertEntry(
  RecordRepository repository,
  String id,
  DateTime createdAt, {
  String title = '测试记录',
}) async {
  await repository.database.insert('entries', {
    'id': id,
    'parent_id': null,
    'created_at': createdAt.millisecondsSinceEpoch,
    'occurred_at': createdAt.millisecondsSinceEpoch,
    'updated_at': createdAt.millisecondsSinceEpoch,
    'revision': 1,
    'title': title,
    'body': '正文',
    'for_xiaotong': 1,
    'allow_ai': 1,
    'song_id': null,
    'song_json': null,
    'album_photo_id': null,
  });
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-calendar-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<void> pumpRecords(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RecordsScreen(repository: repository),
      ),
    );
    await tester.runAsync(repository.list);
    await tester.pump();
  }

  testWidgets('无标题多段正文只显示一次，大字号把日期移到正文上方', (tester) async {
    await insertEntry(
      repository,
      'untitled',
      DateTime(2026, 11, 12, 9),
      title: '',
    );
    await repository.database.update(
      'entries',
      {'body': '第一段\n第二段'},
      where: 'id = ?',
      whereArgs: ['untitled'],
    );
    for (final scale in [1.0, 1.3, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: RecordsScreen(repository: repository),
        ),
      );
      final body = find.text('第一段\n第二段');
      await waitFor(tester, body);
      expect(find.text('第一段'), findsNothing);
      final date = scale == 1
          ? find.text('09:00')
          : find.textContaining(' · 09:00');
      expect(date, findsOneWidget);
      if (scale == 1) {
        expect(
          tester.getTopLeft(date).dx,
          lessThan(tester.getTopLeft(body).dx),
        );
      } else {
        expect(
          tester.getBottomLeft(date).dy,
          lessThanOrEqualTo(tester.getTopLeft(body).dy),
        );
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('月历标出有记录的日期，选日后过滤并可用全部日期清除', (tester) async {
    final now = DateTime.now();
    final firstDay = DateTime(now.year, now.month, 10, 9);
    await insertEntry(repository, 'ten', firstDay, title: '十号记录');
    await insertEntry(
      repository,
      'twenty',
      DateTime(now.year, now.month, 20, 21),
      title: '二十号记录',
    );
    await pumpRecords(tester);
    await waitFor(tester, find.text('十号记录'));
    await tester.pumpAndSettle();
    expect(find.text('二十号记录'), findsOneWidget);

    await tester.tap(find.byTooltip('按日期浏览'));
    await tester.pump();
    await waitFor(
      tester,
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-10')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-10')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-20')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-11')),
      findsNothing,
    );

    await tester.tap(
      find.byKey(Key('calendar-day-${now.year}-${now.month}-10')),
    );
    await waitFor(tester, find.byKey(const Key('record-date-chip')));
    await waitUntilGone(tester, find.text('二十号记录'));
    await tester.pumpAndSettle();
    expect(find.text('十号记录'), findsOneWidget);
    expect(find.text('二十号记录'), findsNothing);

    await tester.tap(find.byKey(const Key('clear-record-date')));
    await waitFor(tester, find.text('二十号记录'));
    await tester.pumpAndSettle();
    expect(find.text('十号记录'), findsOneWidget);
    expect(find.text('二十号记录'), findsOneWidget);
    expect(find.byKey(const Key('record-date-chip')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('空日期显示空态并可在列表内回到全部日期', (tester) async {
    final now = DateTime.now();
    await insertEntry(
      repository,
      'ten',
      DateTime(now.year, now.month, 10, 9),
      title: '十号记录',
    );
    await pumpRecords(tester);
    await waitFor(tester, find.text('十号记录'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('按日期浏览'));
    await tester.pump();
    await waitFor(
      tester,
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-10')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(Key('calendar-day-${now.year}-${now.month}-11')),
    );
    await waitFor(tester, find.text('这一天还没有记录'));
    await tester.pumpAndSettle();
    expect(find.text('十号记录'), findsNothing);
    expect(find.byKey(const Key('first-record')), findsNothing);
    expect(find.byKey(const Key('empty-clear-record-date')), findsOneWidget);

    await tester.tap(find.byKey(const Key('empty-clear-record-date')));
    await waitFor(tester, find.text('十号记录'));
    await tester.pumpAndSettle();
    expect(find.text('这一天\n还没有记录'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('日期过滤与搜索叠加，清除日期后搜索仍然生效', (tester) async {
    final now = DateTime.now();
    await insertEntry(
      repository,
      'day10-sea',
      DateTime(now.year, now.month, 10, 9),
      title: '海边记录',
    );
    await insertEntry(
      repository,
      'day10-mountain',
      DateTime(now.year, now.month, 10, 10),
      title: '山里记录',
    );
    await insertEntry(
      repository,
      'day20-sea',
      DateTime(now.year, now.month, 20, 9),
      title: '海边记录二',
    );
    await pumpRecords(tester);
    await waitFor(tester, find.text('海边记录'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('按日期浏览'));
    await tester.pump();
    await waitFor(
      tester,
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-10')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(Key('calendar-day-${now.year}-${now.month}-10')),
    );
    await waitFor(tester, find.byKey(const Key('clear-record-date')));
    await waitUntilGone(tester, find.text('海边记录二'));
    await tester.pumpAndSettle();
    expect(find.text('海边记录'), findsOneWidget);
    expect(find.text('山里记录'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('record-search')), '海边');
    await waitUntilGone(tester, find.text('山里记录'));
    await tester.pumpAndSettle();
    expect(find.text('海边记录'), findsOneWidget);
    expect(find.text('海边记录二'), findsNothing);

    await tester.tap(find.byKey(const Key('clear-record-date')));
    await waitFor(tester, find.text('海边记录二'));
    await tester.pumpAndSettle();
    expect(find.text('海边记录'), findsOneWidget);
    expect(find.text('海边记录二'), findsOneWidget);
    expect(find.text('山里记录'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('系统返回关闭月历且不改变当前过滤', (tester) async {
    final now = DateTime.now();
    await insertEntry(
      repository,
      'ten',
      DateTime(now.year, now.month, 10, 9),
      title: '十号记录',
    );
    await insertEntry(
      repository,
      'twenty',
      DateTime(now.year, now.month, 20, 21),
      title: '二十号记录',
    );
    await pumpRecords(tester);
    await waitFor(tester, find.text('十号记录'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('按日期浏览'));
    await tester.pump();
    await waitFor(
      tester,
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-10')),
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('calendar-all-dates')), findsNothing);
    expect(find.byKey(const Key('clear-record-date')), findsNothing);
    expect(find.text('十号记录'), findsOneWidget);
    expect(find.text('二十号记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('两倍字体下记录页与月历保持可用', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    await insertEntry(
      repository,
      'ten',
      DateTime(now.year, now.month, 10, 9),
      title: '大字号记录',
    );
    await pumpRecords(tester);
    await waitFor(tester, find.text('大字号记录'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('按日期浏览'));
    await tester.pump();
    await waitFor(
      tester,
      find.byKey(Key('calendar-marked-${now.year}-${now.month}-10')),
    );
    await tester.pumpAndSettle();
    expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
