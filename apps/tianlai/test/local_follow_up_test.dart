import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/follow_up_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/local_follow_up.dart';
import 'package:tianlai/agent/phone_sources_screen.dart' show phoneChannel;
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/share/share_inbox.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'package:tianlai/companion/companion_memory.dart';
import 'companion_test_support.dart' show insertRecord;
import 'share_inbox_test.dart' show FakeShareInboxSource, batch;

const _excerpt = '【当前通知摘录】2026-12-15 12:00  下午去图书馆，蓝色文件袋';
const _title = '归还图书';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repo;
  late FollowUpStore store;

  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('local-follow-up-');
    addTearDown(() => directory.delete(recursive: true));
    await open();
    addTearDown(() => repo.close());
  });

  Future<void> reopen() async {
    await repo.close();
    await open();
  }

  LocalFollowUpConfirmation notification({
    String excerpt = _excerpt,
    String title = _title,
    String? day,
  }) => LocalFollowUpDraft.fromText(
    _excerpt,
  ).review(excerpt: excerpt, title: title, at: null, day: day);

  test('记忆线索保存前重验，重启后沿用同一待办，停用后仍可管理已保存的标题', () async {
    await insertRecord(
      repo,
      id: 'museum',
      title: '看展',
      createdAt: DateTime.now(),
    );
    final memories = CompanionMemoryStore(repo.database);
    await memories.confirm(
      await CompanionMemoryStore.sourceOn(repo.database, 'museum'),
      '周末在绿色展厅看画。',
    );
    final row = (await memories.list()).single;
    final pointer = (id: row.id, revision: row.revision);
    LocalFollowUpDraft draft(String message) =>
        LocalFollowUpDraft.fromMemory(message, pointer);
    LocalFollowUpConfirmation review(String message) =>
        draft(message).review(title: '预约看展', excerpt: '', at: null, day: null);
    final saved = await store.confirm(review('a'));
    await memories.stop(row);
    await expectLater(
      store.confirm(review('b')),
      throwsA(isA<RecordConflict>()),
    );
    await reopen();
    expect((await store.previousFor(draft('a')))!.id, saved.taskId);
    final task = (await store.active()).single;
    expect(task.memory, pointer);
    expect(task.task.inputJson, isNot(contains('绿色展厅')));
    await store.save(
      (title: '预约看展和午餐', at: null),
      source: task.source,
      original: task,
    );
    expect((await store.active()).single.memory, pointer);
    expect((await store.confirm(review('a'))).replayed, isTrue);
  });

  test('同一通知并发确认只写一件待办，重新打开后由原任务补回回执', () async {
    final results = await Future.wait([
      store.confirm(notification()),
      store.confirm(notification()),
    ]);
    expect(results.where((r) => !r.replayed), hasLength(1));
    expect(results.map((r) => r.taskId).toSet(), hasLength(1));
    final id = results.first.taskId;
    await reopen();
    final receipt = await store.receiptFor(notification());
    expect(receipt!.taskId, id);
    expect(receipt.status, AgentTaskStatus.waitingForUser);
    expect(receipt.replayed, isTrue);
    final item = (await store.active()).single;
    expect(item.task.id, id);
    expect(item.task.inputJson, isNot(contains('蓝色文件袋')));
    expect(item.source, '当前通知');
    expect(item.at, isNull);
    expect(item.day, isNull);
    expect(item.remind, isFalse);
    expect(
      (await AgentTaskRunner(repo.agent).run(id)).status,
      AgentTaskStatus.waitingForUser,
    );
    expect(
      (await repo.agent.taskSteps(id)).single.status,
      AgentTaskStepStatus.pending,
    );
    expect(await repo.agent.messages(item.task.threadId!), isEmpty);
    expect(await repo.agent.threads(), hasLength(1));
    expect((await store.confirm(notification())).taskId, id);
    expect(await repo.agent.tasks(), hasLength(1));
  });

  test('同一操作改文、改题或改时间不能冒用回执，重试不覆盖后续改期和完成', () async {
    await store.confirm(notification());
    for (final changed in [
      notification(excerpt: '新的摘录'),
      notification(title: '领取借书卡'),
      notification(day: '2029-02-01'),
    ]) {
      await expectLater(store.confirm(changed), throwsA(isA<RecordConflict>()));
    }
    final initial = (await store.active()).single;
    await store.save(
      (title: '改为周日归还', at: null),
      selectedDay: '2029-02-04',
      original: initial,
      source: initial.source,
    );
    await reopen();
    final receipt = await store.confirm(notification());
    expect(receipt.taskId, initial.task.id);
    final current = (await store.active()).single;
    expect(current.day, '2029-02-04');
    expect(current.task.title, '改为周日归还');
    await store.finish(current, done: true);
    await reopen();
    final done = await store.confirm(notification());
    expect(done.status, AgentTaskStatus.succeeded);
    expect(done.taskId, initial.task.id);
    expect(await store.active(), isEmpty);
    expect(await repo.agent.tasks(), hasLength(1));
  });

  test('分享重投按批次恢复，取消后的任务不复活，同文新批次可独立保存', () async {
    const text = '去图书馆，蓝色文件袋';
    Future<FollowUpReceipt> receive(String id) async {
      final source = FakeShareInboxSource()
        ..pending.add({...batch(id: id, text: text), 'reviewText': true});
      late FollowUpReceipt receipt;
      final inbox = ShareInboxController(
        repository: repo,
        source: source,
        onDraft: (_) => fail('不应创建手札'),
        onFailure: fail,
        onReviewText: (value, batchId) async {
          final draft = LocalFollowUpDraft.fromText(value, batchId: batchId);
          receipt = await store.confirm(
            draft.review(
              excerpt: value,
              title: _title,
              at: null,
              day: '2029-01-01',
            ),
          );
          return null;
        },
      );
      await inbox.processPending();
      inbox.dispose();
      expect(source.acknowledged, [id]);
      expect(await repo.readDraft('share:$id'), isNull);
      return receipt;
    }

    final first = await receive('batch-one');
    expect(first.taskId, isNot(contains('batch-one')));
    final initial = (await store.active()).single;
    expect(initial.source, '系统分享');
    await store.finish(initial, done: false);
    await reopen();
    final replay = await receive('batch-one');
    expect(replay.taskId, first.taskId);
    expect(replay.status, AgentTaskStatus.cancelled);
    final another = await receive('batch-two');
    expect(another.taskId, isNot(first.taskId));
    expect((await store.active()).single.task.id, another.taskId);
    expect(await repo.agent.tasks(), hasLength(2));
  });

  test('分享读取或核对失败时不展示原始错误和私密文字', () async {
    final source = FakeShareInboxSource()
      ..pending.addAll([
        {
          ...batch(id: 'bad', errors: ['Exception 蓝色文件袋']),
          'reviewText': true,
        },
        {...batch(id: 'error', text: '蓝色文件袋'), 'reviewText': true},
      ]);
    final failures = <String>[];
    final inbox = ShareInboxController(
      repository: repo,
      source: source,
      onDraft: (_) => fail('不应创建手札'),
      onFailure: failures.add,
      onReviewText: (_, _) async => throw StateError('蓝色文件袋'),
    );
    addTearDown(inbox.dispose);
    await inbox.processPending();
    expect(failures, hasLength(2));
    expect(failures.join(), isNot(contains('蓝色文件袋')));
    expect(failures.join(), isNot(contains('Exception')));
    expect(failures.last, contains('先查看待办'));
    expect(await repo.agent.tasks(), isEmpty);
  });

  testWidgets('系统分享可核对原文，重开待办不提供失效跳转', (tester) async {
    const text = '归还画册，蓝色文件袋';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  reviewSharedTask(context, store, text, batchId: 'shared-1'),
              child: const Text('打开分享'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('打开分享');
    expect(find.text('来自你分享的文字'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '归还画册');
    await tester.ensureVisible(find.text('查看原文'));
    await tester.pumpAndSettle();
    await tap('查看原文');
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text(text)),
      findsOneWidget,
    );
    await tap('返回待办');
    expect(await repo.agent.tasks(), isEmpty);
    await tester.enterText(find.byKey(const Key('follow-up-title')), '归还画册');
    await tap('确认保存');
    await tap('按未定时间保存');
    final item = (await store.active()).single;
    expect(item.task.inputJson, isNot(contains('蓝色文件袋')));
    final context = tester.element(find.text('打开分享'));
    final opened = editFollowUp(context, store, item);
    await tester.pumpAndSettle();
    expect(find.textContaining('请回到分享文字的应用核对'), findsOneWidget);
    expect(find.text('查看原文'), findsNothing);
    expect(find.textContaining('蓝色文件袋'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await opened;
  });

  test('改期以通知日期为准，只取新时间，不确定时留给本人选择', () {
    NotificationSchedule? read(String text) =>
        notificationSchedule('【当前通知摘录】2026-12-31 14:10  $text');
    expect(read('今天的预约改为明天下午3点半'), (
      date: DateTime(2027, 1, 1, 15, 30),
      timed: true,
    ));
    expect(read('原定12月31日10:00，改到1月2日 09:20'), (
      date: DateTime(2027, 1, 2, 9, 20),
      timed: true,
    ));
    expect(read('改到2027-01-02'), (date: DateTime(2027, 1, 2), timed: false));
    expect(read('会议改期，时间待定'), isNull);
    expect(read('改到明天或后天'), isNull);
    expect(read('改到2月30日'), isNull);
    expect(read('明天 25:00'), isNull);
  });

  test('通知里的相对日期跨年仍以发送日为准，分清大后天和下周', () {
    NotificationSchedule? read(String body) =>
        notificationSchedule('【当前通知摘录】2026-12-31 23:40  $body');
    expect(read('原定明早九点，改期至大后天下午三点半'), (
      date: DateTime(2027, 1, 3, 15, 30),
      timed: true,
    ));
    expect(read('预约延期到下周一上午十点十五分'), (
      date: DateTime(2027, 1, 4, 10, 15),
      timed: true,
    ));
    expect(read('改为明晚七点'), (date: DateTime(2027, 1, 1, 19), timed: true));
    expect(read('改为明天中午十一点零五分'), (
      date: DateTime(2027, 1, 1, 11, 5),
      timed: true,
    ));
    expect(read('改到大后天'), (date: DateTime(2027, 1, 3), timed: false));
  });

  test('取消、待定、多个备选和不完整的时间均不替本人选择', () {
    for (final body in [
      '原定明天 10:30 的会议已取消',
      '原定明天 10:30 的会议延期',
      '暂定改为下周二下午两点',
      '改期至明天晚上十二点',
      '明天下午3点的预约延期，时间另行通知',
      '改到明天，时间待定',
      '改到明天或下周一',
      '改到明天上午9点或下午三点',
      '改到明天 10:00–12:00',
      '能否改到明天下午3点？',
      '改为明天下午三点左右',
      '改到明天上午15:00',
      '改为明天 9:7',
    ]) {
      expect(
        notificationSchedule('【当前通知摘录】2026-12-31 23:40  $body'),
        isNull,
        reason: body,
      );
    }
  });

  testWidgets('再次选择通知可核对原待办，改期后重开不覆盖，完成后不复活', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      if (call.method == 'agendaStatus') return false;
      expect(call.method, 'status');
      return {'notices': true};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> showBrief([String draft = _excerpt]) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: FollowUpScreen(store: store, draft: draft),
        ),
      );
      await tester.pumpAndSettle();
      await tap('用当前草稿建待办');
    }

    final original = await store.confirm(notification());
    await showBrief();
    expect(find.textContaining('$_title\n未定时间'), findsOneWidget);
    await tap('返回');
    expect((await store.active()).single.revision, 0);
    final today = DateUtils.dateOnly(DateTime.now());
    final stamp = today.toString().substring(0, 10);
    await showBrief('【当前通知摘录】$stamp 14:10  原定明天下午三点还书，现已取消');
    await tester.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text(_title),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('没找到明确的新时间'), findsOneWidget);
    expect(find.textContaining('按通知改到'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect((await store.active()).single.task.id, original.taskId);
    expect((await store.active()).single.revision, 0);
    final update = '【当前通知摘录】$stamp 14:10  还书改期至明天下午三点半，请去新馆';
    await showBrief(update);
    expect(find.text('是改期通知吗？'), findsOneWidget);
    await tap('返回');
    expect((await store.active()).single.revision, 0);
    await tap('用当前草稿建待办');
    await tester.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text(_title),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('修改待办'), findsOneWidget);
    await tap('查看原文');
    expect(find.text(update), findsOneWidget);
    await tap('返回待办');
    await tester.enterText(find.byKey(const Key('follow-up-title')), '去新馆还书');
    final tomorrow = DateUtils.addDaysToDate(
      DateTime.now(),
      1,
    ).toString().substring(0, 10);
    final date = find.byKey(ValueKey('due-date-$tomorrow'));
    await tester.ensureVisible(date);
    await tester.pumpAndSettle();
    await tester.tap(date);
    await tester.pumpAndSettle();
    final dateLabel = DateTime.parse(tomorrow);
    final when = '${dateLabel.year}年${dateLabel.month}月${dateLabel.day}日 15:30';
    await tap('按通知改到$when');
    expect((await store.active()).single.at, isNull);
    await tap('恢复原安排');
    expect((await store.active()).single.revision, 0);
    await tap('按通知改到$when');
    await tap('确认保存');
    final changed = (await store.active()).single;
    expect(changed.task.id, original.taskId);
    expect(changed.day, isNull);
    expect(changed.at, DateTime.parse('$tomorrow 15:30'));
    expect(changed.revision, 1);
    expect(changed.task.inputJson, isNot(contains('请去新馆')));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(reopen);
    await showBrief();
    expect(find.textContaining('去新馆还书\n$when'), findsOneWidget);
    await tap('查看或修改');
    expect(find.text('修改待办'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final management = find.byTooltip('管理待办').first;
    await tester.ensureVisible(management);
    await tester.pumpAndSettle();
    await tester.tap(management);
    await tester.pumpAndSettle();
    await tap('完成');
    await tap('确认完成');
    await tap('用当前草稿建待办');
    expect(find.textContaining('去新馆还书\n已完成'), findsOneWidget);
    expect(find.text('查看或修改'), findsNothing);
    expect(await store.active(), isEmpty);
    expect(await repo.agent.tasks(), hasLength(1));
    expect(
      (await store.completedOn(DateTime.now())).single.taskId,
      original.taskId,
    );
    await tap('是另一件事');
    expect(find.text('新建待办'), findsOneWidget);
    expect(await repo.agent.tasks(), hasLength(1));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '去学校还书');
    await tap('确认保存');
    await tap('按未定时间保存');
    final other = (await store.active()).single;
    expect(other.task.id, isNot(original.taskId));
    expect(other.task.title, '去学校还书');
    await tap('用当前草稿建待办');
    await tap('是另一件事');
    expect(find.textContaining('去学校还书\n未定时间'), findsOneWidget);
    await tap('返回');
    expect(await repo.agent.tasks(), hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('通知摘录的消息时间不当到期时间，退回零写入，改文后核对新标题', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var granted = true;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      if (call.method == 'agendaStatus') return false;
      expect(call.method, 'status');
      return {'notices': granted};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: FollowUpScreen(store: store, draft: _excerpt),
      ),
    );
    await tester.pumpAndSettle();
    await tap('用当前草稿建待办');
    expect(find.text('来自手机通知'), findsOneWidget);
    await tap('查看原文');
    expect(find.byType(AlertDialog), findsOneWidget);
    await tap('返回待办');
    final title = find.byKey(const Key('follow-up-title'));
    await tester.enterText(title, _title);
    await tap('确认保存');
    expect(find.text('时间未定，先保存待办？'), findsOneWidget);
    await tap('返回');
    expect(await repo.agent.tasks(), isEmpty);
    expect(await repo.agent.threads(), isEmpty);
    await tester.enterText(find.byType(TextField).last, '改为领取借书卡');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('查看原文'));
    await tester.pumpAndSettle();
    granted = false;
    await tap('查看原文');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('暂时无法查看原文'), findsOneWidget);
    expect(find.text('用 DeepSeek 提取'), findsNothing);
    await tester.enterText(title, '领取借书卡');
    await tap('确认保存');
    expect(find.textContaining('领取借书卡\n未定时间 · 当前通知'), findsOneWidget);
    await tap('按未定时间保存');
    final item = (await store.active()).single;
    expect(item.task.title, '领取借书卡');
    expect(item.source, '当前通知');
    expect(item.task.inputJson, isNot(contains('蓝色文件袋')));
    expect(item.at, isNull);
    expect(item.remind, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
