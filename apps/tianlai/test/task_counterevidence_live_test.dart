import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_journal.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

// Inject exactly one draft which quotes only the opening notice. Both the
// independent audit and any subsequent decisions use the real Flash API.
class _Probe extends DeepSeekAgentProvider {
  _Probe(String key)
    : super(apiKey: key, model: 'deepseek-flash', maxRetries: 0);
  bool seeded = false;
  final calls = <String>[];
  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    final name = (tools.single['function'] as Map)['name'];
    final data = jsonDecode(messages.last['content'] as String);
    if (!seeded) {
      expect(name, 'decide_task_loop');
      expect(data['remaining'], isEmpty);
      seeded = true;
      return (
        content: null,
        toolCalls: [
          (
            id: 'seed',
            name: 'decide_task_loop',
            arguments: {
              'action': 'finish',
              'text': '星盘归还点是西馆。',
              'citations': [
                {'step': 1, 'item': 1},
              ],
            },
          ),
        ],
      );
    }
    if (calls.isEmpty) {
      expect(name, 'review_task_answer');
      expect(data['uncited'].single['step'], 2);
      expect(data['citations'].length, 1);
    }
    calls.add(name == 'review_task_answer' ? 'review' : 'decide');
    return super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
  }
}

void main() {
  sqfliteFfiInit();
  for (final changed in [true, false]) {
    test(
      'Flash 受控草稿 · 两次重开后${changed ? "后续更正应改答" : "无关更正应保留"}',
      () async {
        final root = await Directory.systemTemp.createTemp('audit-source-');
        addTearDown(() => root.delete(recursive: true));
        Future<RecordRepository> open() => RecordRepository.open(
          '${root.path}/audit.db',
          factory: databaseFactoryFfiNoIsolate,
        );
        var repo = await open();
        addTearDown(() => repo.close());
        final provider = _Probe(Platform.environment['DEEPSEEK_API_KEY']!);
        final thread = (await repo.agent.generalThread()).id;
        final task = await repo.agent.createTask(
          title: '核对归还点',
          threadId: thread,
          steps: ['借用单', '后续公告'],
          stepInputs: [
            {'tool': 'search_records', 'query': '借用单'},
            {'tool': 'search_records', 'query': '后续公告'},
          ],
        );
        final bodies = [
          '星盘归还点是西馆。',
          changed ? '更正：星盘归还点改为南库，原地点作废。' : '更正：显微镜归还点改为南库，原地点作废。',
        ];
        for (final (i, body) in bodies.indexed) {
          await repo.save(
            RecordDraft(
              id: 'd$i',
              scope: 's$i',
              entryId: 'item$i',
              kind: DraftKind.create,
              targetId: null,
              baseRevision: null,
              occurredAt: DateTime(2026, 12, 31 + i),
              title: i == 0 ? '借用单' : '后续公告',
              body: body,
              allowAi: true,
            ),
          );
          final runner = AgentTaskRunner(repo.agent);
          final step = (await runner.progress(thread, task))!.next!;
          await runner.run(task, onlyStep: step);
          final before = await repo.agent.taskSteps(task);
          await repo.close();
          repo = await open();
          await repo.agent.recoverInterruptedTasks();
          expect(await repo.agent.taskSteps(task), before);
          expect(provider.calls, isEmpty);
        }
        final session = await TaskLoop.open(
          AgentRuntime(repo, provider: provider),
          thread,
          task,
        );
        const goal = '现在星盘该还到哪？只给当前的归还点。';
        final result = await session.run(goal);
        // ignore: avoid_print
        print(
          'correction=$changed calls=${provider.calls.length} trace=${provider.calls.join(",")} stop=${result.stop.name}',
        );
        expect(result.stop, LoopStop.answered);
        expect(result.text.contains(changed ? '南库' : '西馆'), isTrue);
        expect(result.text.contains(changed ? '西馆' : '南库'), isFalse);
        if (changed) {
          expect(
            provider.calls,
            containsAllInOrder(['review', 'decide', 'review']),
          );
          expect(result.citations.any((c) => c.step == 2), isTrue);
        }
        final receipt = TaskLoopJournal(session, result, goal);
        final confirmed = await receipt.confirm(isCurrent: () => true);
        final entry = await repo.save(confirmed.draft!);
        expect((await receipt.preview()).entryId, entry.id);
        expect(confirmed.draft!.body.contains(result.text), isTrue);
      },
      skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
