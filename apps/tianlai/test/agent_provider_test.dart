import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/agent/agent_provider.dart';

void main() {
  test('DeepSeek provider 使用 OpenAI-compatible 请求并关闭 thinking', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final requestDone = Completer<void>();
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(
        request.headers.value(HttpHeaders.authorizationHeader),
        'Bearer test-key',
      );
      expect(body['model'], 'deepseek-test');
      expect((body['thinking'] as Map)['type'], 'disabled');
      expect(body['tool_choice'], 'auto');
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': null,
                  'tool_calls': [
                    {
                      'id': 'call-1',
                      'type': 'function',
                      'function': {
                        'name': 'search_records',
                        'arguments': '{"query":"周末"}',
                      },
                    },
                  ],
                },
              },
            ],
          }),
        );
      await request.response.close();
      requestDone.complete();
    });

    final provider = DeepSeekAgentProvider(
      apiKey: 'test-key',
      model: 'deepseek-test',
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    final response = await provider.complete(
      messages: const [
        {'role': 'user', 'content': '找周末记录'},
      ],
      tools: const [
        {
          'type': 'function',
          'function': {
            'name': 'search_records',
            'parameters': {'type': 'object'},
          },
        },
      ],
    );
    await requestDone.future;
    expect(response.content, isNull);
    expect(response.toolCalls.single.name, 'search_records');
    expect(response.toolCalls.single.arguments['query'], '周末');
  });

  test('Fake stream 按 delta 聚合并支持取消', () async {
    final provider = FakeAgentProvider([
      (content: '流式回复', toolCalls: const []),
    ]);
    final chunks = <String>[];
    await for (final event in provider.stream(
      messages: const [],
      tools: const [],
    )) {
      if (event.delta case final delta?) chunks.add(delta);
    }
    expect(chunks.join(), '流式回复');

    final cancellation = AgentCancellationToken()..cancelled = true;
    await expectLater(
      provider.stream(messages: const [], tools: const [], cancellation: cancellation).toList(),
      throwsA(isA<AgentProviderCancelled>()),
    );
  });
}
