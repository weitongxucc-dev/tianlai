import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_journal.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:uuid/uuid.dart';

const _goal = '去旧书市那天有哪些记录？\n请分别列出照片和音乐随感、已确认的偏好，再核对第二天的步数。';
const _question = '$_goal\n上次问题：两条偏好都列吗？\n本人补充：都列出来。';
const _answer = '当天去了旧书市。照片备注写着石桥，随感提到小提琴。\n喜欢旧书和散步。第二天走了 3201 步。';

AgentProviderResponse _reply(String name, Map<String, Object?> arguments) => (
  content: null,
  toolCalls: [(id: 'test', name: name, arguments: arguments)],
);

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late TaskLoop loop;
  late TaskLoopResult result;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('journal-sources-');
    addTearDown(() => dir.delete(recursive: true));
    repo = await RecordRepository.open(
      '${dir.path}/test.db',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    final day = DateTime(2026, 4, 30);
    Future<void> write(
      String id,
      String body, {
      String? photo,
      SongSnapshot? song,
    }) => repo.save(
      RecordDraft(
        id: 'draft-$id',
        scope: id,
        entryId: id,
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        title: '',
        occurredAt: day,
        body: body,
        allowAi: true,
        albumPhotoId: photo,
        song: song,
      ),
    );
    await write('market', '去了旧书市。');
    final store = CompanionMemoryStore(repo.database);
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'market');
    await store.confirm(source, '喜欢旧书。');
    await store.confirm(source, '喜欢散步。');
    await write(
      'music',
      '听到小提琴。',
      song: const SongSnapshot(id: 'song', title: '弦', artist: '组合'),
    );
    final originals = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final file = await File(
      '${originals.path}/bridge.jpg',
    ).writeAsBytes([1, 2]);
    final media = await repo.attachments.registerCopied(
      id: 'bridge',
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: 'bridge.jpg',
      width: 12,
      height: 15,
      durationMs: 0,
    );
    final photo = await repo.album.addPhoto(mediaId: media.id, capturedAt: day);
    await write('photo', '河上的石桥。', photo: photo.id);
    await LifeStore.of(repo).saveSteps(DateTime(2026, 5, 1), 3201);
    final thread = (await repo.agent.generalThread()).id;
    final task = await repo.agent.createTask(
      title: '计划标题',
      threadId: thread,
      steps: List.filled(5, '查找'),
      stepInputs: [
        {'tool': 'search_records', 'query': '旧书市'},
        {'tool': 'search_album_photos', 'fromStep': 1},
        {'tool': 'search_music_notes', 'fromStep': 1},
        {'tool': 'list_active_memories', 'fromStep': 1},
        {'tool': 'query_life_metrics', 'fromStep': 1, 'dayOffset': 1},
      ],
    );
    final provider = FakeAgentProvider([
      for (var i = 0; i < 4; i++)
        _reply('decide_task_loop', {
          'action': 'next',
          'text': '',
          'citations': [],
        }),
      _reply('decide_task_loop', {
        'action': 'finish',
        'text': _answer,
        'citations': [
          for (final step in [1, 2, 3, 4, 5]) {'step': step, 'item': 1},
          {'step': 4, 'item': 2},
        ],
      }),
      _reply('review_task_answer', {
        'checks': [
          {
            'goal': '逐项核对',
            'verdict': 'supported',
            'gap': '',
            'evidence': [1, 2, 3, 4, 5, 6],
          },
        ],
      }),
    ]);
    loop = await TaskLoop.open(
      AgentRuntime(repo, provider: provider),
      thread,
      task,
    );
    result = await loop.run(_question);
    expect(result.stop, LoopStop.answered);
  });

  test('短标题保留首问，正文保留补充、完整回答及按引用顺序编号的跨领域原文', () async {
    final journal = TaskLoopJournal(loop, result, _goal, question: _question);
    final draft = (await journal.confirm(isCurrent: () => true)).draft!;
    expect(draft.title, '去旧书市那天有哪些记录？');
    expect(draft.body, contains(_question));
    expect(draft.body, contains(_answer));
    final refs = await TaskLoopJournal.references(loop, result);
    expect(refs.map((r) => r.label), [
      '〔1〕手札',
      '〔2〕照片相关文字',
      '〔3〕音乐随感',
      '〔4〕已确认记忆 · 未注明日期',
      '〔5〕生活数据',
      '〔6〕已确认记忆 · 未注明日期',
    ]);
    for (final (i, c) in result.citations.indexed) {
      expect(draft.body, contains('${refs[i].label}\n${c.quote}'));
    }
    expect(draft.body, contains('拍摄日期 2026-04-30'));
    expect(draft.body, contains('随感日期 2026-04-30'));
    expect(draft.body, contains('2026-05-01 步数 3201 步'));
    expect(draft.body, isNot(contains('bridge.jpg')));
    expect(draft.allowAi, isFalse);
    expect(draft.forXiaotong, isFalse);
  });

  test('无断句时截取完整字形，旧版以完整目标生成的草稿仍按原标识恢复', () async {
    final goal = '家人👩‍👩‍👧‍👦' * 12;
    final journal = TaskLoopJournal(loop, result, goal);
    expect(journal.draftTitle, '${'家人👩‍👩‍👧‍👦' * 9}…');
    expect(journal.draftTitle.characters.length, 28);
    final id = const Uuid().v5(
      Namespace.url.value,
      jsonEncode([
        'tianlai:checked-answer',
        loop.threadId,
        loop.taskId,
        goal,
        result.text,
        for (final c in result.citations) [c.step, c.quote],
      ]),
    );
    await repo.saveDraft(
      RecordDraft(
        id: id,
        scope: 'task-answer:$id',
        entryId: 'old-entry',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 5, 2),
        title: '改过的标题',
        body: '旧版手写补充',
        allowAi: false,
      ),
    );
    expect((await journal.preview()).draft!.title, '改过的标题');
    expect(
      (await journal.confirm(isCurrent: () => true)).draft!.body,
      '旧版手写补充',
    );
    expect(await repo.listDrafts(), hasLength(1));
  });
}
