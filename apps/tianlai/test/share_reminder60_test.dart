import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/follow_up_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const share = MethodChannel('app.yanzhen.tianlai/share');
  const batch = {
    'id': 'synthetic-60',
    'action': 'android.intent.action.SEND',
    'mimeType': 'text/plain',
    'text': '合成资料甲\n合成资料乙',
    'reviewText': true,
  };
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  late RecordRepository repo;
  late FollowUpStore store;
  late List<dynamic> windows;
  late int requests;
  late bool allowed;

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${dir.path}/share.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
  }

  setUp(() async {
    tianlaiReduceMotionOverride.value = true;
    dir = await Directory.systemTemp.createTemp('share60-');
    await open();
    requests = 0;
    allowed = true;
    final queue = [batch, batch];
    messenger.setMockMethodCallHandler(share, (call) async {
      if (call.method == 'takePending') return [...queue];
      expect(call.method, 'ack');
      expect(call.arguments['id'], batch['id']);
      queue.clear();
      return true;
    });
    messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
      switch (call.method) {
        case 'allowTask':
          requests++;
          return allowed ? 'on' : 'blocked';
        case 'status':
          return 'off';
        case 'background':
          windows = jsonDecode(call.arguments as String) as List;
          return null;
        default:
          throw StateError(call.method);
      }
    });
  });

  tearDown(() async {
    tianlaiReduceMotionOverride.value = false;
    messenger.setMockMethodCallHandler(share, null);
    messenger.setMockMethodCallHandler(ReviewReminders.channel, null);
    await repo.close();
    await dir.delete(recursive: true);
  });

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('确认保存'));
    // The home screen can keep animating after the editor has closed.
    final title = find.byKey(const Key('follow-up-title'));
    for (var i = 0; i < 40 && title.evaluate().isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(title, findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> start(WidgetTester tester) async {
    final routes = ReminderRoutes();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        navigatorObservers: [routes],
        home: TianlaiHome(
          routes: routes,
          repository: repo,
          storageDirectory: dir,
          initializePlayback: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('从原文选一段'));
    await tap(tester, find.text('合成资料乙'));
    await tap(tester, find.text('核对并建待办'));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '归还道具');
    await tap(tester, find.byKey(const ValueKey('quick-hour-22')));
    expect(find.textContaining('夜间静默'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tap(tester, find.text('到时提醒'));
    expect(requests, 0);
    expect(await store.active(), isEmpty);
  }

  Future<void> arm(DateTime now) => ReviewReminders.arm(
    repo.scheduler,
    isCurrent: () => true,
    now: () => now,
  );

  testWidgets('重复分享只建一条，跨夜重开、改期和完成只交接当前时间', (tester) async {
    await start(tester);
    await save(tester);
    expect(requests, 1);
    expect(find.text('核对并建待办'), findsNothing);
    final saved = (await store.active()).single;
    expect(saved.remind, isTrue);
    expect(saved.task.inputJson, isNot(contains('合成资料')));
    expect(await repo.agent.messages(saved.task.threadId!), isEmpty);
    expect(await repo.readDraft('share:synthetic-60'), isNull);
    final date = saved.at!;
    final morning = DateTime(date.year, date.month, date.day + 1, 9);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await repo.close();
      await open();
    });
    await arm(morning.subtract(const Duration(minutes: 10)));
    expect(windows, [
      {
        'task': true,
        'due': morning.millisecondsSinceEpoch,
        'start': 22,
        'end': 9,
      },
    ]);
    final later = DateTime(morning.year, morning.month, morning.day, 14);
    final original = (await store.active()).single;
    await store.save(
      (title: original.task.title, at: later),
      source: original.source,
      original: original,
    );
    await arm(morning);
    expect(windows.single['due'], later.millisecondsSinceEpoch);
    final moved = (await store.active()).single;
    expect(moved.task.id, saved.task.id);
    await store.finish(moved, done: true);
    await arm(morning);
    expect(windows, isEmpty);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: Text('入口')),
      ),
    );
    final replay = reviewSharedTask(
      tester.element(find.text('入口')),
      store,
      '合成资料乙',
      batchId: 'synthetic-60',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('已完成'), findsOneWidget);
    await tap(tester, find.text('返回'));
    await replay;
    expect((await repo.agent.tasks()).single.status, AgentTaskStatus.succeeded);
    expect(requests, 1);
  });

  testWidgets('拒绝通知仍保存分享待办，没有后台提醒', (tester) async {
    allowed = false;
    await start(tester);
    await save(tester);
    expect(find.textContaining('提醒未开启'), findsOneWidget);
    expect((await store.active()).single.remind, isFalse);
    expect(requests, 1);
    await arm(DateTime.now());
    expect(windows, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('改为仅日期后不会为旧时刻请求通知权限', (tester) async {
    await start(tester);
    await tap(tester, find.text('不指定时间'));
    expect(find.text('到时提醒'), findsNothing);
    await save(tester);
    final saved = (await store.active()).single;
    expect(saved.day, isNotNull);
    expect(saved.remind, isFalse);
    expect(requests, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
