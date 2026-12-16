import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_revision.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late String thread;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('exploration-');
    addTearDown(() => dir.delete(recursive: true));
    repo = await RecordRepository.open(
      '${dir.path}/exploration.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(() => repo.close());
    thread = (await repo.agent.generalThread()).id;
  });

  Future<TaskRevision> plan(List<PlanInput> inputs) async {
    final id = await repo.agent.createTask(
      threadId: thread,
      title: '整理资料',
      steps: [for (final row in inputs) row['tool'] as String],
      stepInputs: inputs,
    );
    return TaskRevision.load(repo.agent, thread, id);
  }

  const hike = {'tool': 'search_records', 'query': '徒步'};
  const market = {'tool': 'search_records', 'query': '集市'};
  const photos = {'tool': 'search_album_photos', 'fromStep': 1};
  const music = {'tool': 'search_music_notes', 'query': '晨光'};
  const metrics = {'tool': 'query_life_metrics'};

  test('同一任务目标，模型重排原范围会自动查下一步，扩大范围则等待确认', () async {
    for (final days in [7, 14]) {
      final edit = await plan([music, market, metrics]);
      final provider = FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'change',
              name: 'decide_task_loop',
              arguments: {
                'action': 'revise',
                'text': '先核对时间范围。',
                'citations': [],
                'steps': [
                  {...metrics, 'days': days},
                  {'keepStep': 2},
                ],
              },
            ),
          ],
        ),
        (
          content: null,
          toolCalls: [
            (
              id: 'ask',
              name: 'decide_task_loop',
              arguments: {
                'action': 'ask',
                'text': '还记得具体日期吗？',
                'citations': [],
              },
            ),
          ],
        ),
      ]);
      final session = await TaskLoop.open(
        AgentRuntime(repo, provider: provider),
        thread,
        edit.id,
      );
      final result = await session.run('帮我整理集市那天的歌和生活记录。');
      final saved = await repo.agent.taskSteps(edit.id);
      expect(result.stop, days == 7 ? LoopStop.question : LoopStop.revision);
      expect(
        saved[1].status,
        days == 7 ? AgentTaskStepStatus.succeeded : AgentTaskStepStatus.pending,
      );
      expect(
        saved[1].inputJson,
        contains(days == 7 ? 'query_life_metrics' : 'search_records'),
      );
      expect(saved.last.status, AgentTaskStepStatus.pending);
    }
  });

  test('混合保留与重述步骤时按原查询来源核对重排，不能把引用换到另一篇手札', () async {
    final edit = await plan([hike, market, photos, music]);
    final current = await edit.initial();
    Future<TaskRemainder> change(int source) => edit.revise(current, [
      {'keepStep': 2},
      {'query': ' 晨光 ', 'tool': 'search_music_notes', 'limit': 8},
      hike,
      {...photos, 'fromStep': source, 'dayOffset': 0, 'limit': 6},
    ]);
    final reordered = await change(3);
    expect(edit.canAutoReorder(reordered), isTrue);
    expect(edit.canAutoReorder(await change(1)), isFalse);
    final restated = await edit.revise(current, [
      {'keepStep': 2},
      {'keepStep': 4},
      hike,
      {'keepStep': 3},
    ]);
    expect(restated.inputs.last['fromStep'], 3);
    expect(edit.canAutoReorder(restated), isTrue);
    await edit.save(reordered);
    final saved = await TaskRevision.load(repo.agent, thread, edit.id);
    expect((await saved.initial()).inputs, reordered.inputs);
  });

  test('核对关键词、日期、数量和重复项，不把默认值或参数顺序当作进展', () async {
    final edit = await plan([hike, photos, music, metrics]);
    final current = await edit.initial();
    final same = await edit.revise(current, [
      {'query': '徒步', 'tool': 'search_records'},
      {...photos, 'limit': 6, 'dayOffset': 0},
      music,
      {...metrics, 'days': 7},
    ]);
    expect(same.changed, isFalse);
    expect(edit.canAutoReorder(same), isFalse);
    for (final changed in [
      [
        metrics,
        market,
        {...photos, 'fromStep': 2},
        music,
      ],
      [
        hike,
        music,
        {...photos, 'dayOffset': -1},
        metrics,
      ],
      [
        hike,
        music,
        {...photos, 'limit': 7},
        metrics,
      ],
      [
        hike,
        music,
        photos,
        {...metrics, 'days': 8},
      ],
      [hike, music, photos, music],
      [hike, music, photos],
      [hike, music, photos, metrics, market],
    ]) {
      final next = await edit.revise(current, changed);
      expect(edit.canAutoReorder(next), isFalse, reason: '$changed');
    }
  });

  test('不能推测两次同名搜索将选中哪篇手札', () async {
    final edit = await plan([hike, hike, photos]);
    final next = await edit.revise(await edit.initial(), [
      hike,
      hike,
      {...photos, 'fromStep': 2},
    ]);
    expect(edit.canAutoReorder(next), isFalse);
  });

  test('失败步骤不能靠调序重新执行，已完成任务的补查也需确认', () async {
    final runner = AgentTaskRunner(repo.agent);
    final broken = await plan([hike, photos, music]);
    expect((await runner.run(broken.id)).status, AgentTaskStatus.failed);
    final failed = await TaskRevision.load(repo.agent, thread, broken.id);
    final moved = await failed.revise(await failed.initial(), [
      {'keepStep': 3},
      {'keepStep': 1},
      {'keepStep': 2},
    ]);
    expect(failed.canAutoReorder(moved), isFalse);

    final complete = await plan([music, metrics]);
    expect((await runner.run(complete.id)).status, AgentTaskStatus.succeeded);
    final supplement = await TaskRevision.load(
      repo.agent,
      thread,
      complete.id,
      forSupplement: true,
    );
    expect(
      supplement.canAutoReorder(await supplement.supplement([market])),
      isFalse,
    );
  });
}
