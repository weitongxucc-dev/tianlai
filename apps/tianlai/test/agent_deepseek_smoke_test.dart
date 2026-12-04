import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/agent/agent_provider.dart';

void main() {
  const key = String.fromEnvironment('DEEPSEEK_API_KEY');
  const baseUrl = String.fromEnvironment(
    'DEEPSEEK_BASE_URL',
    defaultValue: 'https://api.deepseek.com',
  );
  const model = String.fromEnvironment(
    'DEEPSEEK_MODEL',
    defaultValue: 'deepseek-flash',
  );

  test('DeepSeek controlled smoke test', () async {
    if (key.trim().isEmpty) return;
    final provider = DeepSeekAgentProvider(
      apiKey: key,
      baseUrl: baseUrl,
      model: model,
    );
    final response = await provider.complete(
      messages: const [
        {'role': 'user', 'content': '请只回复一个短句：本地 Agent smoke test 已收到。'},
      ],
      tools: const [],
    );
    expect(response.content?.trim().isNotEmpty, isTrue);
    expect(response.toolCalls, isEmpty);
  });
}
