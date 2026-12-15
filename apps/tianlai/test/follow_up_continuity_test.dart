import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/follow_up_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late RecordRepository repo;
  late FollowUpStore store;

  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(dir.path, 'local.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('follow-up-continuity-');
    addTearDown(() => dir.delete(recursive: true));
    await open();
    addTearDown(() => repo.close());
  });

  Future<void> reopen() async {
    await repo.close();
    await open();
  }

  final a = DateTime(2028, 12, 31, 23, 30);
  final b = DateTime(2029, 1, 1, 10);
  final c = DateTime(2029, 1, 3, 12);
  const title = '归还画册';

  Future<FollowUp> schedule(DateTime at, [FollowUp? original]) async {
    await store.save(
      (title: title, at: at),
      source: '当前通知',
      original: original,
    );
    return (await store.active()).single;
  }

  for (final action in ['改期', '开启提醒', '取消', '完成']) {
    test('同一待办 A → B → A 后重开，拒绝旧页面的$action', () async {
      final stale = await schedule(a);
      final changed = await schedule(b, stale);
      final current = await schedule(a, changed);
      await reopen();

      final write = switch (action) {
        '改期' => schedule(c, stale),
        '开启提醒' => store.save(
          (title: title, at: a),
          source: stale.source,
          original: stale,
          remind: true,
        ),
        _ => store.finish(stale, done: action == '完成'),
      };
      await expectLater(write, throwsA(isA<RecordConflict>()));
      final item = (await store.active()).single;
      expect(item.task.id, stale.task.id);
      expect(item.task, current.task);
      expect(item.at, a);
      expect(item.remind, isFalse);
      expect(
        (await repo.agent.taskSteps(item.task.id)).single.status,
        AgentTaskStepStatus.pending,
      );
      await schedule(c, item);
      expect((await store.active()).single.at, c);
    });
  }

  test('跨年多次改期跟随当前安排，静默顺延不改变到期时间，仅日期不生成午夜提醒', () async {
    final initial = await schedule(a);
    await store.save(
      (title: title, at: a),
      source: initial.source,
      original: initial,
      remind: true,
    );
    final armed = (await store.active()).single;
    expect(armed.group(a.subtract(const Duration(seconds: 1))), '今天');
    expect(armed.group(a), '已到时间');
    expect(armed.group(DateTime(2029)), '已到时间');
    expect(ReviewReminders.delivery(armed), DateTime(2029, 1, 1, 9));
    final next = await schedule(b, armed);
    expect(next.group(a), '接下来');
    expect(next.group(DateTime(2029)), '今天');
    expect(next.group(b), '已到时间');
    expect(ReviewReminders.delivery(next), b);
    await store.save(
      (title: title, at: null),
      source: next.source,
      original: next,
      selectedDay: '2029-01-02',
    );
    await reopen();
    final day = (await store.active()).single;
    expect(day.task.id, initial.task.id);
    expect(day.at, isNull);
    expect(day.remind, isFalse);
    expect(day.group(b), '接下来');
    expect(day.group(DateTime(2029, 1, 2, 23, 59)), '今天');
    expect(day.group(DateTime(2029, 1, 3)), '已到时间');
    final timed = await schedule(c, day);
    expect(timed.day, isNull);
    expect(timed.group(c), '已到时间');
    expect(ReviewReminders.delivery(timed), isNull);
  });

  for (final done in [true, false]) {
    test('${done ? "完成" : "取消"}后重开，原任务和步骤保持终态，拒绝重复操作与旧修改', () async {
      final initial = await schedule(a);
      final item = await schedule(b, initial);
      await store.finish(item, done: done);
      await reopen();
      await expectLater(
        store.finish(item, done: done),
        throwsA(isA<RecordConflict>()),
      );
      await expectLater(
        store.finish(item, done: !done),
        throwsA(isA<RecordConflict>()),
      );
      await expectLater(schedule(c, item), throwsA(isA<RecordConflict>()));
      expect(await store.active(), isEmpty);
      final task = (await repo.agent.tasks()).single;
      expect(task.id, initial.task.id);
      expect(
        task.status,
        done ? AgentTaskStatus.succeeded : AgentTaskStatus.cancelled,
      );
      final step = (await repo.agent.taskSteps(task.id)).single;
      expect(
        step.status,
        done ? AgentTaskStepStatus.succeeded : AgentTaskStepStatus.cancelled,
      );
      final completed = await store.completedOn(task.updatedAt);
      expect(completed.map((it) => it.title), done ? [title] : isEmpty);
      if (done) {
        expect(completed.single.taskId, initial.task.id);
        expect(completed.single.source, initial.source);
        expect(completed.single.finished, task.updatedAt);
      }
    });
  }

  test('同名同时间的待办分别完成和取消，重开后回顾只指向原完成项', () async {
    final first = await schedule(a);
    final changed = await schedule(b, first);
    final current = await schedule(a, changed);
    await store.save((title: title, at: a), source: current.source);
    final other = (await store.active()).singleWhere(
      (item) => item.task.id != first.task.id,
    );
    await store.finish(current, done: true);
    await store.finish(other, done: false);
    await reopen();
    final completed = await repo.agent.task(first.task.id);
    final cancelled = await repo.agent.task(other.task.id);
    expect(completed.status, AgentTaskStatus.succeeded);
    expect(cancelled.status, AgentTaskStatus.cancelled);
    final review = await store.completedOn(completed.updatedAt);
    expect(review.single.taskId, first.task.id);
    expect(await store.active(), isEmpty);
  });

  for (final scenario in ['确认时到期', '权限返回时到期', '确认前改期又改回']) {
    testWidgets('$scenario，不再开启这条提醒', (tester) async {
      var now = b.subtract(const Duration(minutes: 1));
      final initial = await schedule(b);
      final messenger = tester.binding.defaultBinaryMessenger;
      var requests = 0;
      messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
        if (call.method == 'taskAccess') return true;
        expect(call.method, 'allowTask');
        requests++;
        now = b;
        return 'on';
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(ReviewReminders.channel, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: FollowUpScreen(store: store, draft: '', now: () => now),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('管理待办'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('到时提醒'));
      await tester.pumpAndSettle();
      if (scenario == '确认时到期') now = b;
      if (scenario == '确认前改期又改回') {
        final changed = await schedule(c, initial);
        await schedule(b, changed);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('开启提醒'));
      await tester.pumpAndSettle();
      final current = (await store.active()).single;
      expect(current.group(now), scenario == '确认前改期又改回' ? '今天' : '已到时间');
      expect(current.remind, isFalse);
      expect(requests, scenario == '权限返回时到期' ? 1 : 0);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
