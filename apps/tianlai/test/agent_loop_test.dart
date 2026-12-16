import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_loop.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/records/record_repository.dart';

class _Script extends FakeAgentProvider {
  _Script(super.responses);

  final offeredTools = <bool>[];
  final results = <List<Object?>>[];

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) {
    offeredTools.add(tools.isNotEmpty);
    results.add([
      for (final message in messages)
        if (message['role'] == 'tool') message['tool_call_id'],
    ]);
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

  group('AgentLoop', () {
    test('按顺序决策并执行，取得结果即停止', () async {
      final events = <String>[];
      final result = await AgentLoop.run<int, String>(
        maxRounds: 4,
        decide: (round) async {
          events.add('decide $round');
          return round + 10;
        },
        act: (value, round) async {
          events.add('act $round $value');
          return round == 1 ? 'done' : null;
        },
        exhausted: () => fail('不应超限'),
        cancelled: () => false,
      );
      expect(result, 'done');
      expect(events, ['decide 0', 'act 0 10', 'decide 1', 'act 1 11']);
    });

    for (final limit in [0, 2]) {
      test('用完 $limit 轮后只收尾一次', () async {
        var calls = 0;
        var actions = 0;
        var stops = 0;
        final result = await AgentLoop.run<int, int>(
          maxRounds: limit,
          decide: (_) async => calls++,
          act: (_, _) async {
            actions++;
            return null;
          },
          exhausted: () => ++stops,
          cancelled: () => false,
        );
        expect([calls, actions, result, stops], [limit, limit, 1, 1]);
      });
    }

    for (final phase in ['开始前', '决策中', '执行中']) {
      test('$phase取消时不再执行，也不交付迟到的结果', () async {
        var cancelled = phase == '开始前';
        var decided = false;
        var acted = false;
        await expectLater(
          AgentLoop.run<String, String>(
            maxRounds: 1,
            decide: (_) async {
              decided = true;
              cancelled = phase == '决策中';
              return 'read';
            },
            act: (_, _) async {
              acted = true;
              cancelled = true;
              return 'done';
            },
            exhausted: () => fail('不应超限'),
            cancelled: () => cancelled,
          ),
          throwsA(isA<AgentProviderCancelled>()),
        );
        expect(decided, phase != '开始前');
        expect(acted, phase == '执行中');
      });
    }

    for (final overrun in [false, true]) {
      test(overrun ? '收尾时再次调用工具，禁止保存虚假成功' : '流式首轮后连续调用工具，第 20 轮只收文字', () async {
        final dir = await Directory.systemTemp.createTemp('tianlai-loop-');
        addTearDown(() => dir.delete(recursive: true));
        final repo = await RecordRepository.open(
          '${dir.path}/loop.sqlite',
          factory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(repo.close);
        final agent = repo.agent;
        final thread = await agent.generalThread();
        final user = await agent.send(thread.id, '帮我找海边记录');
        final provider = _Script([
          for (var i = 1; i < 20; i++)
            (
              content: i == 1 ? '正在查找' : null,
              toolCalls: [
                (
                  id: 'call-$i',
                  name: 'search_records',
                  arguments: {'query': '周末$i'},
                ),
              ],
            ),
          (
            content: overrun ? '虚假完成' : '查找完成',
            toolCalls: [
              if (overrun)
                (
                  id: 'call-20',
                  name: 'search_records',
                  arguments: {'query': '海边'},
                ),
            ],
          ),
        ]);
        final deltas = <String>[];
        await agent.answer(
          user,
          overrideProvider: provider,
          stream: true,
          onDelta: deltas.add,
        );
        expect(deltas.join(), '正在查找');
        expect(provider.offeredTools, [...List.filled(19, true), false]);
        expect(provider.results, [
          for (int round = 0; round < 20; round++)
            [for (int n = 1; n <= round; n++) 'call-$n'],
        ]);
        expect(await repo.database.query('agent_tool_calls'), hasLength(19));
        final audits = await agent.audits(messageId: user);
        expect(audits.where((a) => a.scope == 'tool'), hasLength(19));
        final reply = (await agent.messages(thread.id)).last;
        if (overrun) {
          expect(reply.provider, 'local-v1');
          expect(reply.text, isNot(contains('虚假完成')));
          expect(
            audits.any((a) => a.scope == 'request' && a.status == 'failed'),
            isTrue,
          );
        } else {
          expect(reply.provider, provider.name);
          expect(reply.text, '查找完成');
        }
      });
    }
  });
}
