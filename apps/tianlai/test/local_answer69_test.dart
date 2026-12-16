import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

class _Service extends FakeAgentProvider {
  _Service({this.configured = true}) : super(const []);
  @override
  final bool configured;
  int calls = 0;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    calls++;
    throw const AgentProviderFailure('synthetic failure');
  }
}

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late String thread;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('local-answer69-');
    repo = await RecordRepository.open(
      '${dir.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });
    thread = (await repo.agent.generalThread()).id;
  });

  Future<void> seed(String id, String body, {bool allow = true}) async {
    await repo.save(
      RecordDraft(
        id: 'create-$id',
        scope: id,
        entryId: id,
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 1),
        title: '手札',
        body: body,
        allowAi: allow,
      ),
    );
  }

  Future<AgentMessage> ask(String text, AgentProvider service) async {
    final user = await repo.agent.send(thread, text);
    final id = await repo.agent.answer(
      user,
      stream: true,
      overrideProvider: service,
    );
    final answer = (await repo.agent.messages(
      thread,
    )).singleWhere((m) => m.id == id);
    expect(answer.provider, 'local-v1');
    expect(answer.status, AgentMessageStatus.done);
    return answer;
  }

  test('空库和已有手札时，普通聊天没有匹配只说明本机能力和可选入口', () async {
    final offline = _Service(configured: false);
    final first = await ask('你好呀', offline);
    await seed('lake', '沿湖拍到白鹭。');
    await seed('private', '今天有点累，私人补充。', allow: false);
    final second = await ask('今天有点累', offline);
    for (final answer in [first, second]) {
      expect(answer.text, contains('本机'));
      expect(answer.text, contains('对话与语音'));
      expect(answer.text, isNot(contains('找到')));
      expect(answer.text, isNot(contains('私人补充')));
      expect(answer.citations, isEmpty);
    }
    final hit = await ask('白鹭', offline);
    expect(hit.citations.single.sourceId, 'lake');
    expect(hit.text, contains('沿湖拍到白鹭'));
    expect(hit.text, isNot(contains('对话与语音')));
    expect(offline.calls, 0);
  });

  test('明确查找记忆，没有依据时仍报告未找到，服务已配置也不发出问题', () async {
    final service = _Service();
    final answer = await ask('望远镜放在哪里？', service);
    expect(answer.text, '还没找到能确认这件事的记录。还记得一个相关的词吗？');
    expect(jsonDecode(answer.contextJson)['awaitClue'], isTrue);
    expect(answer.citations, isEmpty);
    final clue = await repo.agent.send(thread, '藤编箱', clueFor: answer.id);
    await repo.agent.answer(clue, stream: true, overrideProvider: service);
    final followUp = (await repo.agent.messages(thread)).last;
    expect(followUp.text, contains('没找到能确认的记录'));
    expect(followUp.text, contains('「记忆」'));
    expect(followUp.citations, isEmpty);
    expect(service.calls, 0);
  });

  test('拒绝改用另一服务后保留本机退路，不催促重新设置，也不误称从未外发', () async {
    final primary = _Service();
    final secondary = _Service();
    var reviews = 0;
    final service = FallbackAgentProvider(
      primary: primary,
      secondary: secondary,
      approveFallback: (_) async {
        reviews++;
        return false;
      },
    );
    final answer = await ask('给我讲一段小故事吧', service);
    expect(reviews, 1);
    expect(primary.calls, 1);
    expect(secondary.calls, 0);
    expect(answer.text, contains('本机'));
    expect(answer.text, contains('手札'));
    expect(
      answer.text,
      isNot(
        anyOf(
          contains('找到'),
          contains('对话与语音'),
          contains('没有发送'),
          contains('synthetic'),
        ),
      ),
    );
    expect(answer.error, '这次改在本机查找。');
    expect(answer.citations, isEmpty);
  });
}
