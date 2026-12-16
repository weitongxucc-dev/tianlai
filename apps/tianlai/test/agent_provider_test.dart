import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/agent/agent_provider.dart';

class _StubProvider implements AgentProvider {
  _StubProvider({required this.name, this.onComplete, this.onStream});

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
  for (final streaming in [false, true]) {
    test('请求中途撤销模型设置，拦截迟到工具调用、重试与备用服务 streaming=$streaming', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var active = true;
      var requests = 0;
      server.listen((request) async {
        requests++;
        await request.drain();
        active = false;
        final message = {
          'tool_calls': [
            {
              'index': 0,
              'id': 'one',
              'function': {'name': 'read', 'arguments': '{}'},
            },
          ],
        };
        final body = jsonEncode({
          'choices': [
            {
              if (streaming) 'delta': message else 'message': message,
              'finish_reason': 'tool_calls',
            },
          ],
        });
        request.response.write(
          streaming ? 'data: $body\n\ndata: [DONE]\n\n' : body,
        );
        await request.response.close();
      });
      final url = 'http://${server.address.host}:${server.port}';
      final provider = FallbackAgentProvider(
        approveFallback: (_) async => true,
        primary: MiniMaxAgentProvider(
          apiKey: 'fixture',
          baseUrl: url,
          isCurrent: () => active,
        ),
        secondary: DeepSeekAgentProvider(
          apiKey: 'fixture',
          baseUrl: url,
          model: 'fixture',
          isCurrent: () => active,
        ),
      );
      final result = streaming
          ? provider.stream(messages: [], tools: []).toList()
          : provider.complete(messages: [], tools: []);
      await expectLater(result, throwsA(isA<AgentProviderCancelled>()));
      expect(requests, 1);
      expect(provider.lastFallbackReason, isNull);
    });
  }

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
    test('连续 19 次工具调用后，保留本轮目标和最近完整的调用结果', () {
      final messages = <Map<String, Object?>>[
        {'role': 'system', 'content': '系统'},
        {'role': 'user', 'content': '上一个问题'},
        {'role': 'user', 'content': '整理这次旅行'},
        for (var i = 1; i <= 19; i++) ...[
          {
            'role': 'assistant',
            'tool_calls': [
              {'id': 'c$i'},
            ],
          },
          {'role': 'tool', 'tool_call_id': 'c$i', 'content': '资料' * 20},
        ],
      ];
      for (final budget in [160, 24000]) {
        final bounded = limitProviderMessages(messages, budget);
        expect(bounded.first['role'], 'system');
        expect(bounded.where((m) => m['content'] == '整理这次旅行'), hasLength(1));
        expect(bounded.last['tool_call_id'], 'c19');
        if (budget == 160) expect(bounded[1]['content'], '整理这次旅行');
        final start = bounded.lastIndexWhere((m) => m['role'] == 'user') + 1;
        for (var i = start; i < bounded.length; i += 2) {
          expect(bounded[i]['role'], 'assistant');
          expect(
            (bounded[i]['tool_calls'] as List).single['id'],
            bounded[i + 1]['tool_call_id'],
          );
        }
      }
    });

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
              'function': {
                'name': 'search_records',
                'arguments': '{"query":"a"}',
              },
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

    MiniMaxAgentProvider provider() => MiniMaxAgentProvider(
      apiKey: 'test-key',
      baseUrl: 'http://${server.address.host}:${server.port}',
      maxRetries: 0,
      timeout: const Duration(seconds: 2),
    );

    void serve(String body, {bool keepOpen = false}) {
      server.listen((request) async {
        await request.drain<void>();
        request.response.bufferOutput = false;
        request.response.headers.contentType = ContentType.text;
        request.response.write(body);
        if (keepOpen) {
          await request.response.flush();
        } else {
          await request.response.close();
        }
      });
    }

    const partial = 'data: {"choices":[{"delta":{"content":"半句"}}]}\n\n';
    const done = 'data: [DONE]\n\n';
    const error = '{"error":{"message":"private-detail"}}';
    final controlledFailure = throwsA(
      isA<AgentProviderFailure>().having(
        (e) => e.message,
        'message',
        isNot(contains('private-detail')),
      ),
    );

    for (final entry in {
      '正文后直接断开': '',
      '流内错误': 'data: $error\n\n$done',
      '错误事件': 'event: error\ndata: {}\n\n$done',
      '输出截断': 'data: {"choices":[{"finish_reason":"length"}]}\n\n$done',
      '内容过滤': 'data: {"choices":[{"finish_reason":"content_filter"}]}\n\n$done',
    }.entries) {
      test('${entry.key}不能产生最终回复', () async {
        serve('$partial${entry.value}');
        final events = <AgentProviderStreamEvent>[];
        await expectLater(
          provider()
              .stream(messages: const [], tools: const [])
              .forEach(events.add),
          controlledFailure,
        );
        expect(events.single.delta, '半句');
      });
    }

    test('正常结束不等待 HTTP 连接关闭', () async {
      serve(
        '${partial}data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\n'
        'data: {"choices":[],"usage":{"total_tokens":10}}\n\n$done',
        keepOpen: true,
      );
      final events = await provider()
          .stream(messages: const [], tools: const [])
          .toList();
      expect(events.last.response?.content, '半句');
    });

    test('正文开始前断流可切换备用模型', () async {
      serve('data: {"choices":[{"delta":{"role":"assistant"}}]}\n\n');
      final fallback = FallbackAgentProvider(
        approveFallback: (_) async => true,
        primary: provider(),
        secondary: FakeAgentProvider(const [(content: '备用', toolCalls: [])]),
      );
      final events = await fallback
          .stream(messages: const [], tools: const [])
          .toList();
      expect(events.last.response?.content, '备用');
      expect(fallback.lastFallbackReason, contains('提前结束'));
    });

    test('正常结束后合并工具参数分片', () async {
      serve(
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"t1",'
        '"function":{"name":"search_records","arguments":"{"}}]}}]}\n\n'
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,'
        '"function":{"arguments":"}"}}]},"finish_reason":"tool_calls"}]}\n\n$done',
      );
      final event = await provider()
          .stream(messages: const [], tools: const [])
          .single;
      final call = event.response!.toolCalls.single;
      expect(call.name, 'search_records');
      expect(call.id, 't1');
      expect(call.arguments, isEmpty);
    });

    for (final reason in ['length', 'insufficient_system_resource', 'stop']) {
      test('非流式回复检查结束原因 $reason', () async {
        serve(
          '{"choices":[{"message":{"content":"text"},"finish_reason":"$reason"}]}',
        );
        final result = provider().complete(messages: const [], tools: const []);
        if (reason == 'stop') {
          expect((await result).content, 'text');
        } else {
          await expectLater(result, controlledFailure);
        }
      });
    }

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
          .stream(
            messages: const [
              {'role': 'user', 'content': '查血压'},
            ],
            tools: const [],
          )
          .toList();
      expect(events.last.response?.toolCalls, hasLength(1));
      expect(events.last.response?.toolCalls.single.arguments, isEmpty);

      mode = 'bad-args';
      await expectLater(
        provider
            .stream(
              messages: const [
                {'role': 'user', 'content': '查记录'},
              ],
              tools: const [],
            )
            .toList(),
        throwsA(isA<AgentProviderFailure>()),
      );
    });
  });

  group('FallbackAgentProvider', () {
    for (final streaming in [false, true]) {
      for (final mode in ['missing', 'deny', 'cancel', 'tool', 'injected']) {
        test('备用请求边界 $mode streaming=$streaming', () async {
          final token = AgentCancellationToken();
          var reviews = 0, sends = 0;
          AgentProviderResponse unsolicited() {
            sends++;
            return (
              content: null,
              toolCalls: [
                (id: 'x', name: 'search_records', arguments: {'query': '扩大范围'}),
              ],
            );
          }

          final chain = FallbackAgentProvider(
            primary: _StubProvider(
              name: '主服务',
              onComplete: () async =>
                  throw const AgentProviderFailure('private'),
              onStream: () async* {
                throw const AgentProviderFailure('private');
              },
            ),
            secondary: _StubProvider(
              name: '备用服务',
              onComplete: () async => unsolicited(),
              onStream: () async* {
                yield (delta: null, response: unsolicited());
              },
            ),
            approveFallback: mode == 'missing'
                ? null
                : (_) async {
                    reviews++;
                    if (mode == 'cancel') token.cancelled = true;
                    return mode != 'deny';
                  },
          );
          final messages = [
            {'role': mode == 'tool' ? 'tool' : 'user', 'content': 'fixture'},
          ];
          await expectLater(
            streaming
                ? chain
                      .stream(
                        messages: messages,
                        tools: const [],
                        cancellation: token,
                      )
                      .toList()
                : chain.complete(
                    messages: messages,
                    tools: const [],
                    cancellation: token,
                  ),
            throwsA(isA<AgentProviderFailure>()),
          );
          expect(reviews, mode == 'tool' || mode == 'missing' ? 0 : 1);
          expect(sends, mode == 'injected' ? 1 : 0);
          expect(chain.lastFallbackReason ?? '', isNot(contains('private')));
        });
      }
    }

    test('主用失败时经确认切换至备用并记录切换原因，取消不回退', () async {
      final fallback = FallbackAgentProvider(
        approveFallback: (_) async => true,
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

      final result = await fallback.complete(
        messages: const [],
        tools: const [],
      );
      expect(result.content, '备用回答');
      expect(fallback.lastActiveProviderName, 'DeepSeek');
      expect(fallback.lastFallbackReason, contains('MiniMax'));
      expect(fallback.lastFallbackReason, contains('DeepSeek'));

      var secondaryCalled = false;
      final cancelledFallback = FallbackAgentProvider(
        approveFallback: (_) async => true,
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
        approveFallback: (_) async => true,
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
