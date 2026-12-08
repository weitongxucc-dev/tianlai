import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/agent/agent_provider.dart';

class _StubProvider implements AgentProvider {
  _StubProvider({
    required this.name,
    this.onComplete,
    this.onStream,
  });

  @override
  final String name;
  @override
  bool get configured => true;
  final Future<AgentProviderResponse> Function()? onComplete;
  final Stream<AgentProviderStreamEvent> Function()? onStream;

  @override
  int get inputCharacterLimit => 24000;

  @override
  int get outputTokenLimit => 1024;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) => onComplete!();

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) => onStream!();
}

void main() {
  group('OpenAiCompatibleAgentProvider.endpoint', () {
    test('自动补齐 /v1/chat/completions 并兼容末尾斜杠与覆盖地址', () {
      expect(
        DeepSeekAgentProvider(
          apiKey: 'k',
          model: 'deepseek-chat',
          baseUrl: 'https://api.deepseek.com',
        ).endpoint,
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        DeepSeekAgentProvider(
          apiKey: 'k',
          model: 'deepseek-chat',
          baseUrl: 'https://api.deepseek.com/v1/',
        ).endpoint,
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        MiniMaxAgentProvider(
          apiKey: 'k',
          baseUrl: 'https://api.minimax.chat/v1',
        ).endpoint,
        'https://api.minimax.chat/v1/chat/completions',
      );
      expect(
        MiniMaxAgentProvider(
          apiKey: 'k',
          baseUrl: 'https://api.minimax.chat',
          endpointOverride: 'https://proxy.example.com/custom/chat',
        ).endpoint,
        'https://proxy.example.com/custom/chat',
      );
    });
  });

  group('limitProviderMessages', () {
    test('永久保留 system 提示、成组保留 tool_calls 与 tool，并丢弃孤立 tool', () {
      final messages = <Map<String, Object?>>[
        {'role': 'system', 'content': '系统红线'},
        {'role': 'user', 'content': '很久以前的一段很长很长很长的历史消息'},
        {'role': 'tool', 'tool_call_id': 'orphan', 'content': '孤立工具结果'},
        {
          'role': 'assistant',
          'content': null,
          'tool_calls': [
            {
              'id': 'c1',
              'type': 'function',
              'function': {'name': 'search_records', 'arguments': '{"query":"a"}'},
            },
          ],
        },
        {'role': 'tool', 'tool_call_id': 'c1', 'content': '[{"id":"1"}]'},
        {'role': 'user', 'content': '最近问题'},
      ];

      final bounded = limitProviderMessages(messages, 160);
      expect(bounded.first['role'], 'system');
      expect(bounded.first['content'], '系统红线');
      expect(
        bounded.where((item) => item['tool_call_id'] == 'orphan'),
        isEmpty,
      );
      expect(bounded.last['role'], 'user');
      expect(bounded.last['content'], '最近问题');

      // 更紧的预算会把整组 assistant(tool_calls)+tool 整体丢弃，不会留下残缺 tool 消息
      final tight = limitProviderMessages(messages, 20);
      expect(tight.first['role'], 'system');
      expect(tight.where((item) => item['role'] == 'tool'), isEmpty);
      expect(tight.last['role'], 'user');
      expect(tight.last['content'], '最近问题');
    });
  });

  group('OpenAiCompatibleAgentProvider streaming error handling', () {
    late HttpServer server;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('流式工具参数为空字符串时解析为空对象，损坏 JSON 抛出受控 AgentProviderFailure', () async {
      var mode = 'empty-args';
      server.listen((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        if (mode == 'empty-args') {
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'call_1',
                        'function': {'name': 'query_life_metrics', 'arguments': ''},
                      },
                    ],
                  },
                },
              ],
            })}\n\n',
          );
          request.response.write('data: [DONE]\n\n');
        } else {
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'call_bad',
                        'function': {'name': 'search_records', 'arguments': '{"query":'},
                      },
                    ],
                  },
                },
              ],
            })}\n\n',
          );
          request.response.write('data: [DONE]\n\n');
        }
        await request.response.close();
      });

      final provider = MiniMaxAgentProvider(
        apiKey: 'test-key',
        baseUrl: 'http://${server.address.host}:${server.port}',
      );

      final events = await provider
          .stream(messages: const [{'role': 'user', 'content': '查血压'}], tools: const [])
          .toList();
      expect(events.last.response?.toolCalls, hasLength(1));
      expect(events.last.response?.toolCalls.single.arguments, isEmpty);

      mode = 'bad-args';
      await expectLater(
        provider
            .stream(messages: const [{'role': 'user', 'content': '查记录'}], tools: const [])
            .toList(),
        throwsA(isA<AgentProviderFailure>()),
      );
    });
  });

  group('FallbackAgentProvider', () {
    test('主用失败时自动切换至备用并记录切换原因，取消不回退', () async {
      final fallback = FallbackAgentProvider(
        primary: _StubProvider(
          name: 'MiniMax',
          onComplete: () async =>
              throw const AgentProviderFailure('MiniMax 请求超时。'),
        ),
        secondary: _StubProvider(
          name: 'DeepSeek',
          onComplete: () async =>
              (content: '备用回答', toolCalls: const <AgentProviderToolCall>[]),
        ),
      );

      final result = await fallback.complete(messages: const [], tools: const []);
      expect(result.content, '备用回答');
      expect(fallback.lastActiveProviderName, 'DeepSeek');
      expect(fallback.lastFallbackReason, contains('MiniMax'));
      expect(fallback.lastFallbackReason, contains('DeepSeek'));

      var secondaryCalled = false;
      final cancelledFallback = FallbackAgentProvider(
        primary: _StubProvider(
          name: 'MiniMax',
          onComplete: () async => throw const AgentProviderCancelled(),
        ),
        secondary: _StubProvider(
          name: 'DeepSeek',
          onComplete: () async {
            secondaryCalled = true;
            return (
              content: '不应执行',
              toolCalls: const <AgentProviderToolCall>[],
            );
          },
        ),
      );
      await expectLater(
        cancelledFallback.complete(messages: const [], tools: const []),
        throwsA(isA<AgentProviderCancelled>()),
      );
      expect(secondaryCalled, isFalse);
    });

    test('流式主用已输出正文增量后发生中断，不静默混拼备用模型内容', () async {
      var secondaryStreamed = false;
      final fallback = FallbackAgentProvider(
        primary: _StubProvider(
          name: 'MiniMax',
          onStream: () async* {
            yield (delta: '已输出一半', response: null);
            throw const AgentProviderFailure('连接中断');
          },
        ),
        secondary: _StubProvider(
          name: 'DeepSeek',
          onStream: () async* {
            secondaryStreamed = true;
            yield (delta: '备用内容', response: null);
          },
        ),
      );

      await expectLater(
        fallback.stream(messages: const [], tools: const []).toList(),
        throwsA(isA<AgentProviderFailure>()),
      );
      expect(secondaryStreamed, isFalse);
    });
  });
}
