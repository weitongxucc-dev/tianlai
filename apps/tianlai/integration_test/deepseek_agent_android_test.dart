import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

// TL-030: a temporary loopback relay holds the service key on the host.
// Only the disposable relay token may be included in the uitest APK.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const token = String.fromEnvironment('TL030_RELAY_TOKEN');
  const port = int.fromEnvironment('TL030_RELAY_PORT');

  testWidgets('DeepSeek 真机流式切换与同名记录权限隔离', (_) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    expect(token, startsWith('tl030-'));
    expect(port, inInclusiveRange(1024, 65535));
    final dir = await (await getTemporaryDirectory()).createTemp('tl030-');
    addTearDown(() => dir.delete(recursive: true));
    final repository = await RecordRepository.open(
      p.join(dir.path, 'isolated.sqlite'),
    );
    addTearDown(repository.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    final deepseek = DeepSeekAgentProvider(
      apiKey: token,
      baseUrl: 'http://127.0.0.1:$port/v1',
      model: defaultDeepseekPolishModel,
      maxRetries: 0,
    );
    final fallback = FallbackAgentProvider(
      primary: MiniMaxAgentProvider(
        apiKey: 'fixture',
        endpointOverride: 'http://127.0.0.1:${server.port}/v1/chat/completions',
        maxRetries: 0,
      ),
      secondary: deepseek,
    );
    final agent = repository.agent;
    final thread = await agent.generalThread();
    final greeting = await agent.send(thread.id, '请只用中文打个招呼，不要调用工具。');
    var chars = 0;
    final replyId = await agent.answer(
      greeting,
      overrideProvider: fallback,
      stream: true,
      onDelta: (text) => chars += text.length,
    );
    final audit = (await agent.audits(messageId: greeting)).first;
    expect(audit.status, 'succeeded', reason: audit.failureReason);
    expect(audit.provider, 'DeepSeek');
    expect(audit.fallbackReason, contains('503'));
    expect(chars, greaterThan(0));
    final messages = await agent.messages(thread.id);
    expect(messages, hasLength(2));
    expect(
      messages.singleWhere((m) => m.id == replyId).text.trim(),
      isNotEmpty,
    );

    for (final allowed in [true, false]) {
      await repository.save(
        RecordDraft(
          id: 'draft-$allowed',
          scope: 'note-$allowed',
          entryId: 'test-$allowed',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          title: '星沙联调',
          body: allowed ? '星沙联调：海边散步，捡到了蓝色贝壳。' : '星沙联调：捡到了紫色石头。',
          allowAi: allowed,
        ),
      );
    }
    final question = await agent.send(
      thread.id,
      '请调用 search_records 搜索“星沙联调”，只根据记录说出捡到了什么东西以及颜色。',
    );
    final answerId = await agent.answer(
      question,
      overrideProvider: deepseek,
      stream: true,
    );
    final answer = (await agent.messages(
      thread.id,
    )).singleWhere((m) => m.id == answerId);
    final rows = await repository.database.query(
      'agent_tool_calls',
      where: 'message_id = ?',
      whereArgs: [question],
    );
    expect(
      rows.any(
        (r) => r['tool_name'] == 'search_records' && r['status'] == 'succeeded',
      ),
      isTrue,
    );
    expect(
      rows.any((r) => r['result_json'].toString().contains('紫色石头')),
      isFalse,
    );
    expect(answer.provider, 'DeepSeek');
    expect(
      answer.text,
      allOf(contains('蓝'), contains('贝壳'), isNot(contains('石头'))),
    );
    expect(answer.citations.single.sourceId, 'test-true');
    expect(answer.citations.single.valid, isTrue);
  }, skip: token.isEmpty && port == 0);
}
