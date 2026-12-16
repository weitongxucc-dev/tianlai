import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_schedule_sheet.dart';
import 'package:tianlai/agent/agent_scheduler.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late AgentScheduler scheduler;
  late DateTime now;
  DateTime day(int d, [int hour = 12]) => DateTime(2026, 12, d, hour);

  setUp(() async {
    repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    now = day(29, 10);
    scheduler = AgentScheduler(repo.agent, now: () => now);
  });
  tearDown(() => repo.close());

  Future<String> plan({int hour = 11}) => scheduler.createSchedule(
    title: '合成生活回顾',
    cadence: AgentScheduleCadence.daily,
    hour: hour,
    minute: 0,
    toolName: 'query_life_metrics',
    input: {'days': 1},
  );

  Future<String> queue() async {
    await plan();
    now = day(29);
    return (await scheduler.runDueSchedules()).single.taskId!;
  }

  Future<void> sheet(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAgentScheduleSheet(context, scheduler),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  test('待处理、执行中和待重试共用原任务，跨年后完成才允许下一次入队', () async {
    final id = await queue();
    now = day(30);
    expect(await scheduler.runDueSchedules(), isEmpty);
    final claim = (await repo.agent.claimNextStep(id))!;
    now = day(31);
    expect(await scheduler.runDueSchedules(), isEmpty);
    await repo.agent.completeStep(claim, resultJson: '{}', success: false);
    now = day(33);
    expect(await scheduler.runDueSchedules(), isEmpty);
    final item = (await scheduler.listProgress()).single;
    expect(item.taskId, id);
    expect(item.taskStatus, AgentTaskStatus.failed);
    expect(item.runAt, day(29));
    expect(item.nextCheck, day(34, 11));
    expect(await repo.agent.tasks(), hasLength(1));
    expect((await scheduler.reviewMetrics(item))['days'], 1);
    expect((await repo.agent.task(id)).status, AgentTaskStatus.succeeded);
    now = day(34);
    expect((await scheduler.runDueSchedules()).single.taskId, isNot(id));
  });

  test('三份同名同来源计划按各自身份续办，完成一份只放行这一份', () async {
    final ids = [await plan(), await plan(), await plan()];
    now = day(29);
    final runs = await scheduler.runDueSchedules();
    expect(runs.map((run) => run.scheduleId), unorderedEquals(ids));
    final selected = (await scheduler.listProgress(scheduleId: ids[1])).single;
    await scheduler.reviewMetrics(selected);
    now = day(30);
    expect((await scheduler.runDueSchedules()).single.scheduleId, ids[1]);
    final items = await scheduler.listProgress();
    expect(items, hasLength(3));
    for (final item in items) {
      final first = runs.singleWhere((run) => run.scheduleId == item.plan.id);
      expect(
        item.taskId,
        item.plan.id == ids[1] ? isNot(first.taskId) : first.taskId,
      );
      expect(item.taskStatus, AgentTaskStatus.pending);
    }
  });

  test('静默顺延显示次晨，计划删除后旧入口不能再执行', () async {
    final id = await plan(hour: 23);
    expect((await scheduler.listProgress()).single.nextCheck, day(30, 9));
    now = day(29, 23);
    await scheduler.runDueSchedules();
    final quiet = (await scheduler.listProgress()).single;
    expect(quiet.runStatus, AgentScheduleRunStatus.deferredQuiet);
    expect(quiet.nextCheck, day(30, 9));
    now = day(30, 9);
    await scheduler.runDueSchedules();
    final shown = (await scheduler.listProgress()).single;
    await scheduler.deleteSchedule(id);
    await expectLater(
      scheduler.reviewMetrics(shown),
      throwsA(isA<RecordConflict>()),
    );
    expect((await repo.agent.tasks()).single.status, AgentTaskStatus.pending);
  });

  testWidgets('列表展示真实进度，暂停时本人继续后显示本机生活记录', (tester) async {
    final id = await queue();
    await sheet(tester);
    expect(find.textContaining('待处理'), findsOneWidget);
    expect(find.text('下次检查 2026年12月30日 11:00'), findsOneWidget);
    expect(find.text('在本机回顾'), findsOneWidget);
    expect((await repo.agent.task(id)).resultJson, isNull);
    await repo.agent.pauseTask(id);
    repo.notifyChanged();
    await tester.pumpAndSettle();
    expect(find.textContaining('本次已暂停'), findsOneWidget);
    await tester.tap(find.text('继续本次回顾'));
    await tester.pumpAndSettle();
    expect(find.text('近 1 天的身体记录'), findsOneWidget);
    expect((await repo.agent.task(id)).status, AgentTaskStatus.succeeded);
    await tester.tap(find.text('关闭').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('已完成'), findsOneWidget);
    expect(find.text('查看最新记录'), findsOneWidget);
    expect(await repo.agent.tasks(), hasLength(1));
  });

  testWidgets('等选择时只提供对话入口，过期的处理按钮也不能越过确认', (tester) async {
    final id = await queue();
    final old = (await scheduler.listProgress()).single;
    final claim = (await repo.agent.claimNextStep(id))!;
    await repo.agent.completeStep(
      claim,
      resultJson: '{}',
      waitingForChoice: true,
    );
    await sheet(tester);
    expect(find.text('去对话处理'), findsOneWidget);
    expect(find.text('在本机回顾'), findsNothing);
    await expectLater(
      scheduler.reviewMetrics(old),
      throwsA(isA<RecordConflict>()),
    );
    expect((await repo.agent.task(id)).status, AgentTaskStatus.waitingForUser);
  });
}
