import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_journal.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

// The trace contains only public actions, never messages, arguments or keys.
class _Flash extends DeepSeekAgentProvider {
  _Flash(String key)
    : super(
        apiKey: key,
        model: defaultDeepseekPolishModel,
        maxRetries: 0,
        maxOutputTokens: 2400,
      );
  final actions = <String>[];
  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    expect(model, 'deepseek-flash');
    final result = await super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
    final call = result.toolCalls.firstOrNull;
    final action = call?.arguments['action'];
    actions.add(
      call?.name == 'review_task_answer'
          ? 'review'
          : const {
              'next',
              'ask',
              'finish',
              'partial',
              'revise',
            }.contains(action)
          ? action as String
          : 'invalid',
    );
    return result;
  }
}

void main() {
  sqfliteFfiInit();
  for (final sample in ['资料齐全', '缺少一日', '换资料与胜出方']) {
    final missing = sample == '缺少一日';
    final alternate = sample == '换资料与胜出方';
    test(
      'Flash 长程对照 · $sample',
      () async {
        final key = Platform.environment['DEEPSEEK_API_KEY'];
        if (key == null || key.isEmpty) fail('缺少测试凭据');
        final directory = await Directory.systemTemp.createTemp('loop-long-');
        addTearDown(() => directory.delete(recursive: true));
        final repo = await RecordRepository.open(
          '${directory.path}/task.sqlite',
          factory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(repo.close);
        final thread = (await repo.agent.generalThread()).id;
        final visits = alternate
            ? {6: '田野采风', 17: '旧城访友'}
            : {7: '石桥写生', 21: '芦湾观鸟'};
        for (final MapEntry(key: day, value: title) in visits.entries) {
          await repo.save(
            RecordDraft(
              id: 'draft-$day',
              scope: 'entry-$day',
              entryId: 'record-$day',
              kind: DraftKind.create,
              targetId: null,
              baseRevision: null,
              occurredAt: DateTime(2026, 6, day, 8),
              title: title,
              body: '今天去了$title。出发时的目标是一万步，实际走了多少以当天记录为准。',
              allowAi: true,
            ),
          );
        }
        final life = LifeStore.of(repo);
        final counts = alternate
            ? [6781, 9507, 4180, 3215, 8530, 5027]
            : [3190, 8240, 4520, 5700, 7610, 4120];
        final facts = counts.take(missing ? 5 : 6);
        for (final (index, count) in facts.indexed) {
          final day = visits.keys.elementAt(index ~/ 3) + index % 3 - 1;
          await life.saveSteps(DateTime(2026, 6, day), count);
        }
        final inputs = <Map<String, Object?>>[
          for (final (index, title) in visits.values.indexed) ...[
            {'tool': 'search_records', 'query': title},
            {'tool': 'query_life_metrics', 'fromStep': index * 2 + 1},
          ],
        ];
        final task = await repo.agent.createTask(
          title: '两次外出比较',
          threadId: thread,
          steps: ['找第一次手札', '查第一次当天', '找第二次手札', '查第二次当天'],
          stepInputs: inputs,
        );
        final goal =
            '比较${visits.values.join("和")}两次外出。按手札日期，分别列出前一天、当天、后一天的实际步数和三天合计，说明哪次三天总数多、多多少。只用已记录的实际步数，缺一天就标明日期并暂缓比较，不能按零计算。最后一行写“结论”及更多的活动名称、差额，资料不足则写“暂缓比较”。';
        final provider = _Flash(key);
        final loop = await TaskLoop.open(
          AgentRuntime(repo, provider: provider),
          thread,
          task,
        );
        final clock = Stopwatch()..start();
        var approvals = 0;
        addTearDown(() {
          // ignore: avoid_print
          print(
            'Flash missing=$missing calls=${provider.actions.length} '
            'approvals=$approvals elapsedMs=${clock.elapsedMilliseconds} '
            'actions=${provider.actions.join(",")}',
          );
        });
        var result = await loop.run(goal);
        while (result.stop == LoopStop.revision) {
          // Simulate consent only for the dates requested in this fixture.
          expect(loop.proposed, isNotEmpty);
          expect(
            loop.proposed.every(
              (label) =>
                  RegExp(
                    r'^查看第 [13] 步选定的手札(当天|前一天|后一天)的生活指标$',
                  ).hasMatch(label) ||
                  loop.labels.contains(label),
            ),
            isTrue,
          );
          approvals++;
          result = await loop.run(goal, approveRevision: true);
        }
        expect(provider.actions.length, TaskLoop.maxCalls - loop.callsLeft);
        expect(
          result.stop,
          missing
              ? isIn([
                  LoopStop.answered,
                  LoopStop.incomplete,
                  LoopStop.question,
                ])
              : equals(LoopStop.answered),
        );
        final text = result.text.replaceAll(RegExp(r'[,，\s]'), '');
        bool has(int n) => RegExp('(?<![0-9])$n(?![0-9])').hasMatch(text);
        final first = counts.take(3).reduce((a, b) => a + b);
        final second = counts.skip(3).reduce((a, b) => a + b);
        final delta = (first - second).abs();
        final correct = facts.where(has).length;
        final backed = facts
            .where((n) => result.citations.any((c) => c.quote.contains('$n')))
            .length;
        // ignore: avoid_print
        print(
          'stop=${result.stop.name} facts=$correct backed=$backed '
          'totals=${has(first)}/${has(second)} delta=${has(delta)} '
          'cites=${result.citations.length}',
        );
        if (missing) {
          expect(has(4120) || has(17430) || has(1480), isFalse);
          expect(text.contains('暂缓比较'), isTrue);
          expect(text.contains('22'), isTrue);
          expect(has(13310), isFalse);
        } else {
          expect(correct, 6);
          expect(backed, 6);
          expect(has(first) && has(second) && has(delta), isTrue);
          expect(
            result.text.trim().split('\n').last,
            contains(first > second ? visits.values.first : visits.values.last),
          );
          final journal = TaskLoopJournal(loop, result, goal);
          expect((await journal.preview()).draft, isNull);
          final receipt = await journal.confirm(isCurrent: () => true);
          expect(receipt.draft!.allowAi, isFalse);
          expect(receipt.draft!.body, contains(result.text));
          for (final c in result.citations) {
            expect(receipt.draft!.body, contains(c.quote));
          }
          await repo.save(receipt.draft!);
          expect((await journal.preview()).entryId, receipt.draft!.entryId);
        }
      },
      skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
      timeout: const Timeout(Duration(minutes: 5)),
    );
  }
}
