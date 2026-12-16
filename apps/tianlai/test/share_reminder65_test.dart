import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/follow_up_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late RecordRepository repo;
  late FollowUpStore store;

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${dir.path}/share.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('share65-');
    await open();
  });
  tearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });

  testWidgets('分享待办开提醒后撤销通知，改期保留待办，旧时刻重开只显示新安排', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var allowed = true;
    var requests = 0;
    final windows = <List<dynamic>>[];
    messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
      switch (call.method) {
        case 'allowTask':
          requests++;
          return allowed ? 'on' : 'blocked';
        case 'taskAccess':
          return allowed;
        case 'status':
          return 'off';
        case 'background':
          windows.add(jsonDecode(call.arguments as String) as List);
          return null;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(ReviewReminders.channel, null),
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final day = DateUtils.addDaysToDate(DateTime.now(), 1);
    final oldTime = DateTime(day.year, day.month, day.day, 10);
    final newTime = DateTime(day.year, day.month, day.day, 16);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: Text('入口')),
      ),
    );
    final creating = reviewSharedTask(
      tester.element(find.text('入口')),
      store,
      '合成分享摘录',
      batchId: 'share65',
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('follow-up-title')), '归还画册');
    await tap(
      find.byKey(ValueKey('due-date-${day.toString().substring(0, 10)}')),
    );
    await tap(find.byKey(const ValueKey('quick-hour-10')));
    await tap(find.text('到时提醒'));
    await tap(find.text('确认保存'));
    await creating;
    final saved = (await store.active()).single;
    expect(saved.at, oldTime);
    expect(saved.remind, isTrue);
    expect(find.textContaining('计划在'), findsOneWidget);
    await ReviewReminders.arm(repo.scheduler, isCurrent: () => true);
    expect(windows.single.single['due'], oldTime.millisecondsSinceEpoch);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('计划在'), findsNothing);

    allowed = false;
    final editing = editFollowUp(tester.element(find.text('入口')), store, saved);
    await tester.pumpAndSettle();
    await tap(find.byKey(const ValueKey('quick-hour-16')));
    await tap(find.text('确认保存'));
    await editing;
    expect(requests, 1);
    expect(find.textContaining('计划在'), findsNothing);
    expect(find.textContaining('系统通知已关闭'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await repo.close();
      await open();
    });
    final changed = (await store.active()).single;
    expect(changed.task.id, saved.task.id);
    expect(changed.at, newTime);
    expect(changed.remind, isTrue);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: FollowUpScreen(store: store, draft: '', now: () => oldTime),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('归还画册'), findsOneWidget);
    expect(find.text('16:00'), findsOneWidget);
    expect(find.text('10:00'), findsNothing);
    expect(find.text('检查通知设置'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    allowed = true;
    await ReviewReminders.arm(
      repo.scheduler,
      isCurrent: () => true,
      now: () => oldTime,
    );
    expect(windows.last.single['due'], newTime.millisecondsSinceEpoch);
    await store.finish(changed, done: false);
    await ReviewReminders.arm(
      repo.scheduler,
      isCurrent: () => true,
      now: () => oldTime,
    );
    expect(windows.last, isEmpty);
    expect(await store.active(), isEmpty);
  });
}
