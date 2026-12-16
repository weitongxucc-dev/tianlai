import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/agent/task_planning.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();

  test('普通对话里重复返回的同一计划只确认一次，中断后仍能回原文并保存一份手札', () async {
    final dir = await Directory.systemTemp.createTemp('tl-daily63-');
    Future<RecordRepository> open() => RecordRepository.open(
      '${dir.path}/db',
      factory: databaseFactoryFfiNoIsolate,
    );
    var repo = await open();
    addTearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });
    const body = '在陶艺课做了一个青色茶杯。';
    await repo.save(
      RecordDraft(
        id: 'seed-pottery',
        scope: 'daily63',
        entryId: 'pottery',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 12),
        title: '陶艺课',
        body: body,
        allowAi: true,
      ),
    );
    const goal = '找到陶艺课的手札，帮我摘录当时做了什么，保留原话。';
    const inputs = [
      {'tool': 'search_records', 'query': '陶艺课'},
      {'tool': 'get_record', 'fromStep': 1},
    ];
    const steps = ['找陶艺课手札', '读选中的手札'];
    final runtime = AgentRuntime(
      repo,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'a',
              name: 'create_task',
              arguments: {
                'title': '陶艺课摘录',
                'steps': steps,
                'stepInputs': inputs,
              },
            ),
            (
              id: 'b',
              name: 'create_task',
              arguments: {
                'steps': steps,
                'title': '陶艺课摘录',
                'stepInputs': [
                  {'query': '陶艺课', 'tool': 'search_records'},
                  {'fromStep': 1, 'tool': 'get_record'},
                ],
              },
            ),
          ],
        ),
        (content: '请核对计划。', toolCalls: []),
      ]),
    );
    final thread = (await runtime.generalThread()).id;
    await runtime.answer(await runtime.send(thread, goal), stream: true);
    final pending = await runtime.toolConfirmations(pendingOnly: true);
    expect(pending, hasLength(1));
    expect(await runtime.tasks(), isEmpty);
    final preview = (await TaskReadPreview.load(
      repo.database,
      pending.single,
    ))!;
    final id = await runtime.confirmLocalPlan(preview);
    await expectLater(
      runtime.confirmLocalPlan(preview),
      throwsA(isA<RecordConflict>()),
    );
    final runner = AgentTaskRunner(runtime);
    await runner.run(id, onlyStep: (await runner.progress(thread, id))!.next!);
    expect((await runtime.claimNextStep(id))!.position, 1);
    await repo.close();
    repo = await open();
    await repo.agent.recoverInterruptedTasks();
    expect((await repo.agent.tasks()).single.id, id);
    expect(
      (await TaskPlanning.originalRequest(repo.database, thread, id))?.goal,
      goal,
    );
    final resumed = AgentTaskRunner(repo.agent);
    final progress = (await resumed.progress(thread, id))!;
    expect(progress.steps.first.result!.sources.single.id, 'pottery');
    expect(
      (await resumed.run(id, onlyStep: progress.next!)).status,
      AgentTaskStatus.succeeded,
    );
    final journal = TaskJournal(resumed, thread, id);
    final selected = (await journal.availableExcerpts()).keys.single;
    expect(selected.sourceId, 'pottery');
    final draft = (await journal.createDraft([selected])).draft!;
    final saved = await repo.save(draft);
    expect(saved.body, contains(body));
    expect((await journal.createDraft([selected])).entryId, saved.id);
    expect(await repo.listDrafts(), isEmpty);
  });
}
