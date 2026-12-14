// 诊断快照，仅在合成 SQLite 库运行。观察值不充当产品的正确性断言。
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/agent_scheduler.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

class _Probe implements AgentProvider {
  @override
  bool get configured => true;
  @override
  String get name => 'probe';
  @override
  int get inputCharacterLimit => 24000;
  @override
  int get outputTokenLimit => 1024;
  @override
  int get toolResultCharacterLimit => 8000;
  String system = '';
  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    system = messages.first['content'] as String;
    return (content: '记录测试', toolCalls: const <AgentProviderToolCall>[]);
  }

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    yield (
      delta: null,
      response: await complete(messages: messages, tools: tools),
    );
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temp;
  late RecordRepository repo;
  late AgentRuntime agent;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tl-capability-probe-');
    repo = await RecordRepository.open(
      '${temp.path}/test.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    agent = repo.agent;
  });
  tearDown(() async {
    await repo.close();
    await temp.delete(recursive: true);
  });
  test('D1 两个不同目的的步骤共用一个输入', () async {
    final id = await agent.createTask(
      title: '整理',
      steps: ['列出记忆', '读取生活指标'],
      input: {'tool': 'list_active_memories'},
    );
    final result = await AgentTaskRunner(agent).run(id);
    final steps = await agent.taskSteps(id);
    print(
      'D1 ${result.status.name} ${steps.map((s) => s.resultJson == null ? s.status.name : jsonDecode(s.resultJson!)["tool"] ?? s.status.name).join(",")}',
    );
    expect(steps.length, 2);
  });
  test('D2 缺少记录的只读任务重试', () async {
    final id = await agent.createTask(
      title: '读取',
      steps: ['读取缺失记录'],
      input: {'tool': 'get_record', 'id': 'missing'},
    );
    final runner = AgentTaskRunner(agent);
    final one = await runner.run(id);
    final two = await runner.run(id);
    final step = (await agent.taskSteps(id)).single;
    print(
      'D2 ${one.status.name} -> ${two.status.name} step=${step.status.name} result=${two.resultJson != null}',
    );
    expect(one.status, AgentTaskStatus.failed);
  });
  test('D3 模拟两个调用者先后领取同一任务', () async {
    final id = await agent.createTask(
      title: '读取',
      steps: ['读取记忆'],
      input: {'tool': 'list_active_memories'},
    );
    final a = await agent.claimNextStep(id);
    final b = await agent.claimNextStep(id);
    final parent = await agent.task(id);
    print(
      'D3 first=${a != null} second=${b != null} task=${parent.status.name} step=${(await agent.taskSteps(id)).single.status.name}',
    );
    expect(a, isNotNull);
  });
  test('D4 计划到期与实际执行', () async {
    final scheduler = AgentScheduler(
      agent,
      now: () => DateTime.utc(2026, 12, 7, 10),
    );
    await AgentScheduler.createSchema(repo.database);
    await scheduler.createSchedule(
      title: '整理',
      cadence: AgentScheduleCadence.daily,
      hour: 12,
      minute: 0,
      toolName: 'list_active_memories',
      quietStartHour: 22,
      quietEndHour: 9,
    );
    final runs = await scheduler.runDueSchedules(
      at: DateTime.utc(2026, 12, 7, 12, 1),
    );
    final t = (await agent.tasks()).single;
    print(
      'D4 slot=${runs.single.status.name} task=${t.status.name} result=${t.resultJson != null}',
    );
    expect(runs, hasLength(1));
  });
  test('D5 最早确认的相关记忆与五条更新记录', () async {
    for (int j = 0; j < 6; j++) {
      final text = const [
        '我喜欢在海边听风',
        '每周练习钢琴',
        '园子里种了几棵石榴树',
        '周末通常骑自行车',
        '冬天喝桂花茶',
        '测试书架放在书房角落',
      ][j];
      await repo.save(
        RecordDraft(
          id: 'draft-$j',
          scope: 'memo-$j',
          entryId: 'memo-$j',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 12, 1),
          title: '例子$j',
          body: text,
          allowAi: true,
        ),
      );
      await agent.confirmMemory(
        await agent.proposeMemory(sourceId: 'memo-$j', text: text),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final spy = _Probe();
    final runtime = AgentRuntime(repo, provider: spy);
    final user = await runtime.send(
      (await runtime.generalThread()).id,
      '我在海边喜欢做什么？',
    );
    await runtime.answer(user);
    final found = await agent.listActiveMemories(query: '海边');
    print(
      'D5 initial=${spy.system.contains("海边听风")} unrelated=${spy.system.contains("测试书架")} search=${found.length}',
    );
    expect(spy.system, isNotEmpty);
    expect(found, hasLength(1));
  });
  test('D6 前置步失败时再次运行', () async {
    final id = await agent.createTask(
      title: '整理两步',
      steps: ['取得原文', '整理原文'],
      input: {'tool': 'get_record', 'id': 'missing'},
    );
    final runner = AgentTaskRunner(agent);
    await runner.run(id);
    final states = () => agent
        .taskSteps(id)
        .then((steps) => steps.map((v) => v.status.name).join(','));
    final before = await states();
    await runner.run(id);
    print('D6 $before -> ${await states()}');
    expect((await agent.taskSteps(id)).length, 2);
  });
}
