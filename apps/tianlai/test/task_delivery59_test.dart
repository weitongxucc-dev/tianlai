import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/loop_evidence.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_journal.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

const _goal = '两次观察各在哪里？';
final _prefix = '第一次在河边。${'听见鸟鸣。' * 70}';
const _tail = '末段补记，地点无误。';

AgentProviderResponse _call(String name, Map<String, Object?> args) =>
    (content: null, toolCalls: [(id: 'local', name: name, arguments: args)]);

class _Model extends FakeAgentProvider {
  _Model()
    : super([
        _call('decide_task_loop', {
          'action': 'next',
          'text': '',
          'citations': [],
        }),
        _call('decide_task_loop', {
          'action': 'finish',
          'text': '第一次在河边，第二次在林间。',
          'citations': [
            {'step': 1, 'item': 1},
            {'step': 2, 'item': 1},
          ],
        }),
        _call('review_task_answer', {
          'checks': [
            {
              'goal': _goal,
              'verdict': 'supported',
              'evidence': [1, 2],
              'gap': '',
            },
          ],
        }),
      ]);

  final requests = <String>[];

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) {
    requests.add(messages.last['content'] as String);
    return super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
    );
  }
}

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late TaskLoopJournal journal;
  late _Model model;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('task-delivery59-');
    addTearDown(() => dir.delete(recursive: true));
    repo = await RecordRepository.open(
      '${dir.path}/test.db',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    for (final (id, body) in [
      ('first', '$_prefix$_tail'),
      ('second', '第二次在林间。'),
    ]) {
      await repo.save(
        RecordDraft(
          id: 'draft-$id',
          scope: id,
          kind: DraftKind.create,
          entryId: id,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 6, 4),
          title: '观察手记',
          body: body,
          allowAi: true,
        ),
      );
    }
    final thread = (await repo.agent.generalThread()).id;
    final task = await repo.agent.createTask(
      title: '核对观察地点',
      threadId: thread,
      steps: ['第一次', '第二次'],
      stepInputs: [
        {'tool': 'get_record', 'id': 'first'},
        {'tool': 'get_record', 'id': 'second'},
      ],
    );
    model = _Model();
    final loop = await TaskLoop.open(
      AgentRuntime(repo, provider: model),
      thread,
      task,
    );
    final result = await loop.run(_goal);
    expect(result.stop, LoopStop.answered);
    expect(result.citations.first.quote, hasLength(320));
    journal = TaskLoopJournal(loop, result, _goal);
  });

  test('截断校验只留在本机，原文未改时可继续编辑，不补入未发送的内容', () async {
    final draft = (await journal.confirm(isCurrent: () => true)).draft!;
    final edited = draft.withContent(
      title: '我自己的标题',
      body: '在原草稿上补记。',
      occurredAt: draft.occurredAt,
      allowAi: false,
      forXiaotong: false,
    );
    await repo.saveDraft(edited);
    expect(
      (await journal.confirm(isCurrent: () => true)).draft!.body,
      edited.body,
    );
    expect(model.requests, hasLength(3));
    expect(draft.body, contains(journal.result.citations.first.quote));
    for (final text in [...model.requests, draft.body]) {
      expect(text, isNot(contains(_tail)));
      expect(text, isNot(contains('localClippedDigests')));
      expect(text, isNot(matches(RegExp('[0-9a-f]{64}'))));
    }
  });

  test('同一步两个条目可见部分相同，交换截断位置也要使原核对失效', () {
    final visible = '语' * 320;
    Map<String, Object?> observe(List<String> bodies) =>
        LoopEvidence.observe(1, {
          'tool': 'search_records',
          'records': [
            for (final body in bodies) {'body': body},
          ],
        });
    final before = observe([visible, '$visible$_tail']);
    final after = observe(['$visible$_tail', visible]);
    expect(before['items'], after['items']);
    expect(before['truncated'], after['truncated']);
    expect(before, isNot(equals(after)));
    expect(before.toString(), isNot(contains(_tail)));
  });

  test('撤回一篇手札的授权后，已核对的来源列表不再返回旧引文', () async {
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['second'],
    );
    await expectLater(
      TaskLoopJournal.references(journal.session, journal.result),
      throwsA(isA<RecordConflict>()),
    );
    expect(model.requests, hasLength(3));
  });

  test('预览后仅修改截断以后的原文，也必须重新核对，不能按旧答案写手札', () async {
    expect((await journal.preview()).draft, isNull);
    await repo.database.rawUpdate(
      'UPDATE entries SET body = ?, revision = revision + 1 WHERE id = ?',
      ['$_prefix末段更正，实际在山顶。', 'first'],
    );
    await expectLater(
      journal.confirm(isCurrent: () => true),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repo.listDrafts(), isEmpty);
    await expectLater(
      TaskLoopJournal.references(journal.session, journal.result),
      throwsA(isA<RecordConflict>()),
    );
  });
}
