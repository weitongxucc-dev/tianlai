import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

const _entry = 'workshop-01';
// Direct recall stays on the device even when a provider is configured.
// Use the same subject in a synthesis request to exercise online history.
const _localQuestion = '手工课的工具放在哪里？';
const _question = '请根据手工课的记录，整理一下工具的存放位置。';

// 合成的是原始记录发生时间、待办到期时间和分组时的“现在”。
// 消息、确认、更正和审计的写入时间仍是运行时的系统时间。
DateTime _day(int day, [int hour = 9]) => DateTime(2026, 1, day, hour);

class _Model extends FakeAgentProvider {
  _Model(super.responses);

  final requests = <List<Map<String, Object?>>>[];

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) {
    requests.add(List.of(messages));
    return super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
  }
}

Future<RecordRepository> _open(String file) =>
    RecordRepository.open(file, factory: databaseFactoryFfiNoIsolate);

Future<String> _seed(RecordRepository repo, String body, String fact) async {
  await repo.save(
    RecordDraft(
      id: 'create-01',
      scope: 'workshop',
      entryId: _entry,
      kind: DraftKind.create,
      targetId: null,
      baseRevision: null,
      occurredAt: _day(1),
      title: '手工课',
      body: body,
      allowAi: true,
    ),
  );
  final proposal = await repo.agent.proposeMemory(sourceId: _entry, text: fact);
  await repo.agent.confirmMemory(proposal);
  return proposal;
}

class _Archive {
  _Archive(
    this.name,
    this.body,
    this.places,
    this.hour,
    this.chat,
    this.record,
  );

  final String name, body;
  final List<String> places;
  final int hour;
  final ReplyStyle chat, record;
  late final String memoryId, taskId, chatId, objectId;

  String fact(int index) => '手工课的工具放在${places[index]}。';

  Future<void> start(RecordRepository repo) async {
    await repo.saveProfile(
      PersonalProfile(
        address: name,
        albumName: '$name的相册',
        readerName: '$name的读者',
        chatStyle: chat,
        recordStyle: record,
      ),
    );
    memoryId = await _seed(repo, body, fact(0));
    chatId = (await repo.agent.generalThread()).id;
    objectId = (await repo.agent.createThread(
      kind: AgentThreadKind.object,
      contextId: _entry,
    )).id;
    final tasks = FollowUpStore(repo.agent);
    await tasks.save((title: '整理$body', at: _day(7, hour)), source: '当前通知');
    taskId = (await tasks.active()).single.task.id;
  }

  Future<void> correct(RecordRepository repo, int index, int nextDay) async {
    final store = CompanionMemoryStore(repo.database);
    final prior = (await store.list()).single;
    expect(prior.id, memoryId);
    expect(prior.text, fact(index - 1));
    await store.confirm(prior.source, fact(index), original: prior);
    final tasks = FollowUpStore(repo.agent);
    final original = (await tasks.active()).single;
    await tasks.save(
      (title: original.task.title, at: _day(nextDay, hour)),
      source: original.source,
      original: original,
    );
  }

  Future<void> checkTask(RecordRepository repo, int today, int due) async {
    final item = (await FollowUpStore(repo.agent).active()).single;
    expect(item.task.id, taskId);
    expect(item.task.title, '整理$body');
    expect(item.source, '当前通知');
    expect(item.at, _day(due, hour));
    expect(item.group(_day(today)), today == due ? '今天' : '接下来');
    expect(item.group(_day(due, hour)), '已到时间');
  }

  Future<void> checkTurn(
    RecordRepository repo,
    _Archive other, {
    required int? index,
    required bool object,
    required ReplyStyle style,
  }) async {
    final thread = object ? objectId : chatId;
    final model = _Model([
      if (object)
        (
          content: null,
          toolCalls: [
            (id: 'record', name: 'get_record', arguments: {'id': _entry}),
          ],
        ),
      (
        content: index == null
            ? '无法核对。'
            : object
            ? body
            : fact(index),
        toolCalls: [],
      ),
    ]);
    final id = await repo.agent.answer(
      await repo.agent.send(thread, _question),
      overrideProvider: model,
    );
    expect(model.requests, hasLength(object ? 2 : 1));
    final first = model.requests.first;
    expect(first.last['content'], _question);
    final system = first.first['content'] as String;
    expect(system, contains(name));
    expect(system.contains('默认简短回答'), style == ReplyStyle.concise);
    expect(system.contains('默认详细回答'), style == ReplyStyle.detailed);
    if (index != null) expect(system, contains(fact(index)));
    final inputs = jsonEncode(model.requests);
    for (final forbidden in [
      other.name,
      other.body,
      ...other.places,
      '$name的相册',
      '$name的读者',
      for (final (i, place) in places.indexed)
        if (i != index) place,
      if (index == null) body,
    ]) {
      expect(inputs, isNot(contains(forbidden)), reason: '$name / $thread');
    }
    if (!object) return;
    final tool = model.requests.last.last;
    expect(tool['role'], 'tool');
    expect(tool['tool_call_id'], 'record');
    final result = jsonDecode(tool['content'] as String) as Map;
    final messages = await repo.agent.messages(thread);
    final answer = messages.singleWhere((m) => m.id == id);
    if (index == null) {
      expect(result, contains('error'));
      expect(answer.citations, isEmpty);
      final previous = messages.expand((m) => m.citations);
      expect(previous, isNotEmpty);
      expect(previous.every((c) => !c.valid), isTrue);
    } else {
      expect(result['id'], _entry);
      expect(result['body'], body);
      expect(result['occurredAt'], _day(1).millisecondsSinceEpoch);
      final citation = answer.citations.single;
      expect(citation.valid, isTrue);
      expect(citation.sourceId, _entry);
      expect(citation.sourceRevision, 1);
      expect(citation.excerpt, contains(body));
    }
  }
}

void main() {
  sqfliteFfiInit();
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-longitudinal-');
    addTearDown(() => directory.delete(recursive: true));
  });

  test('直接询问工具位置始终留在本机，重开后只用更正后的记忆，停用后隐藏旧答案', () async {
    const old = '手工课的工具放在青瓷柜。';
    const current = '手工课的工具放在藤编箱。';
    final file = path.join(directory.path, 'local.sqlite');
    var repo = await _open(file);
    addTearDown(() => repo.close());
    await _seed(repo, '整理了手工课的工具。', old);
    final threads = [
      (await repo.agent.generalThread()).id,
      (await repo.agent.createThread(
        kind: AgentThreadKind.object,
        contextId: _entry,
      )).id,
    ];
    final model = _Model([]);
    Future<void> check(String? expected) async {
      for (final thread in threads) {
        final id = await repo.agent.answer(
          await repo.agent.send(thread, _localQuestion),
          overrideProvider: model,
        );
        expect(model.requests, isEmpty);
        final messages = await repo.agent.messages(thread);
        final reply = messages.singleWhere((m) => m.id == id);
        if (expected != null) {
          expect(reply.text, contains(expected));
          expect(reply.citations.single.sourceId, _entry);
          expect(reply.citations.single.valid, isTrue);
        } else {
          expect(reply.citations, isEmpty);
        }
        final history = messages.map((m) => m.text).join('\n');
        if (expected != old) expect(history, isNot(contains('青瓷柜')));
        if (expected != current) expect(history, isNot(contains('藤编箱')));
      }
    }

    await check(old);
    await repo.close();
    repo = await _open(file);
    final store = CompanionMemoryStore(repo.database);
    final prior = (await store.list()).single;
    await store.confirm(prior.source, current, original: prior);
    await check(current);
    await store.stop((await store.list()).single);
    await check(null);
  });

  test('第 1、7、30、90 天交错重开两库，同编号的记录、记忆、偏好和待办各自生效', () async {
    final a = _Archive(
      '云杉',
      '竹编材料',
      ['南侧柜', '松木箱', '瓷器架'],
      11,
      ReplyStyle.concise,
      ReplyStyle.detailed,
    );
    final b = _Archive(
      '晨露',
      '陶艺材料',
      ['北侧柜', '硬纸箱', '木工架'],
      15,
      ReplyStyle.detailed,
      ReplyStyle.concise,
    );

    // 依次为重放日、本次操作后的到期日、当前事实在 places 中的下标。
    for (final (day, due, index) in const [
      (1, 7, 0),
      (7, 30, 1),
      (30, 90, 2),
      (90, 90, 2),
    ]) {
      for (final user in [a, b]) {
        final repo = await _open(
          path.join(directory.path, '${user.name}.sqlite'),
        );
        try {
          if (day == 1) {
            await user.start(repo);
          } else {
            await user.checkTask(repo, day, day);
          }
          if (day == 7 || day == 30) {
            await user.correct(repo, index, due);
          }
          if (due != day) await user.checkTask(repo, day, due);
          expect((await repo.agent.generalThread()).id, user.chatId);
          final revoked = user == a && day == 90;
          final memories = await repo.agent.listActiveMemories();
          if (revoked) {
            expect(memories, isEmpty);
            expect(await repo.agent.getRecord(_entry), isNull);
            expect((await repo.get(_entry)).body, user.body);
            expect(
              await CompanionMemoryStore(repo.database).origins(),
              isEmpty,
            );
          } else {
            expect(memories.single['id'], user.memoryId);
            expect(memories.single['revision'], index + 1);
            expect(memories.single['sourceId'], _entry);
            expect(memories.single['text'], user.fact(index));
            final origin = (await CompanionMemoryStore(
              repo.database,
            ).origins())[user.memoryId]!;
            expect(origin.date, _day(1));
            expect(origin.excerpt, user.body);
          }
          for (final object in [false, true]) {
            await user.checkTurn(
              repo,
              user == a ? b : a,
              index: revoked ? null : index,
              object: object,
              style: object
                  ? user.record
                  : revoked
                  ? ReplyStyle.automatic
                  : user.chat,
            );
          }
          if (user == a && day == 30) {
            await repo.saveProfile(
              repo.profile.copyWith(chatStyle: ReplyStyle.automatic),
            );
            final source = await repo.get(_entry);
            await repo.save(
              RecordDraft(
                id: 'revoke-01',
                scope: 'workshop',
                entryId: _entry,
                kind: DraftKind.edit,
                targetId: _entry,
                baseRevision: source.revision,
                occurredAt: source.occurredAt,
                title: source.title,
                body: source.body,
                allowAi: false,
              ),
            );
          }
        } finally {
          await repo.close();
        }
      }
    }
  });

  for (final byTool in [false, true]) {
    test('同一会话中，${byTool ? "记忆工具" : "首轮注入"}提供的旧事实在更正后不再传给模型', () async {
      final repo = await _open(path.join(directory.path, 'history.sqlite'));
      addTearDown(repo.close);
      const old = '手工课的工具放在青瓷柜。';
      const current = '手工课的工具放在藤编箱。';
      await _seed(repo, '整理了手工课的工具。', old);
      final thread = await repo.agent.generalThread();
      final model = _Model([
        if (byTool)
          (
            content: null,
            toolCalls: [
              (
                id: 'memory',
                name: 'list_active_memories',
                arguments: {'query': '手工课'},
              ),
            ],
          ),
        (content: old, toolCalls: []),
        (content: '上次提到青瓷柜。', toolCalls: []),
        (content: '收到。', toolCalls: []),
      ]);
      Future<void> ask(String question) async {
        await repo.agent.answer(
          await repo.agent.send(thread.id, question),
          overrideProvider: model,
        );
      }

      await ask(byTool ? '列出已确认的记忆。' : _question);
      if (byTool) {
        expect(model.requests.first.first['content'], isNot(contains(old)));
        final result =
            jsonDecode(model.requests[1].last['content'] as String) as List;
        expect(result.single['sourceId'], _entry);
        expect(result.single['text'], old);
      } else {
        expect(model.requests.first.first['content'], contains(old));
      }
      await ask('继续');
      expect(
        model.requests.last
            .where((m) => m['role'] == 'assistant')
            .single['content'],
        old,
      );
      final store = CompanionMemoryStore(repo.database);
      final original = (await store.list()).single;
      await store.confirm(original.source, current, original: original);
      await ask(_question);
      expect(model.requests.last.first['content'], contains(current));
      expect(jsonEncode(model.requests.last), isNot(contains('青瓷柜')));
    });
  }
}
