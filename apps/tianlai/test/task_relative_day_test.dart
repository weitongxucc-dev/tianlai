import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/agent_tools.dart';
import 'package:tianlai/agent/task_record_link.dart';
import 'package:tianlai/agent/task_repeat.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late String thread;
  late AgentTaskRunner runner;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('relative-day-');
    addTearDown(() => dir.delete(recursive: true));
    repo = await RecordRepository.open(
      path.join(dir.path, 'relative.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(() => repo.close());
    thread = (await repo.agent.generalThread()).id;
    runner = AgentTaskRunner(repo.agent);
  });

  Future<void> write(String id, DateTime day, {bool song = false}) async {
    await repo.save(
      RecordDraft(
        id: 'create-$id',
        scope: id,
        entryId: id,
        kind: DraftKind.create,
        baseRevision: null,
        targetId: null,
        occurredAt: day,
        title: song ? '晨曲' : '环山旅行',
        body: '记录 $id',
        allowAi: true,
        song: song ? SongSnapshot(id: id, title: '晨曲', artist: '乐团') : null,
      ),
    );
  }

  Future<String> seed(String key, DateTime at, int steps) async {
    await write(key, at);
    await write('song-$key', at, song: true);
    await LifeStore.of(
      repo,
    ).saveSteps(DateTime(at.year, at.month, at.day), steps);
    final dir = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final file = await File(
      path.join(dir.path, '$key.jpg'),
    ).writeAsBytes([1, 2, 3]);
    final media = await repo.attachments.registerCopied(
      id: 'photo-$key',
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: '$key.jpg',
      width: 12,
      height: 15,
      durationMs: 0,
    );
    await CompanionMemoryStore(repo.database).confirm(
      await CompanionMemoryStore.sourceOn(repo.database, key),
      '沿途看到 $key',
    );
    return (await repo.album.addPhoto(mediaId: media.id, capturedAt: at)).id;
  }

  Future<void> choose(String taskId, String key) async {
    expect((await runner.run(taskId)).status, AgentTaskStatus.waitingForUser);
    final links = TaskRecordLink(repo.agent);
    final options = await links.choices(taskId, thread);
    await links.choose(thread, options.singleWhere((c) => c.record.id == key));
  }

  const search = {'tool': 'search_records', 'query': '环山旅行'};
  for (final shift in [-1, 1]) {
    test('跨闰日偏移 $shift 天取照片、音乐和步数，记忆只取选定手札，复用后重新选', () async {
      final feb = await seed('二月', DateTime(2024, 2, 29, 23, 59), 2111);
      final mar = await seed('三月', DateTime(2024, 3, 1), 3222);
      final id = await repo.agent.createTask(
        title: '环山旅行回顾',
        threadId: thread,
        steps: ['找手札', '照片', '音乐', '步数', '那次的记忆'],
        stepInputs: [
          search,
          for (final tool in [
            'search_album_photos',
            'search_music_notes',
            'query_life_metrics',
          ])
            {'tool': tool, 'fromStep': 1, 'dayOffset': shift},
          {'tool': 'list_active_memories', 'fromStep': 1, 'query': '沿途'},
        ],
      );
      final key = shift < 0 ? '三月' : '二月';
      final target = shift < 0 ? '二月' : '三月';
      await choose(id, key);
      expect((await runner.run(id)).status, AgentTaskStatus.succeeded);
      final rows = await runner.review(thread, id);
      expect(
        rows.skip(1).take(3).map((s) => s.data!['recordDay']),
        everyElement(shift < 0 ? '2024-02-29' : '2024-03-01'),
      );
      expect(
        (rows[1].data!['photos'] as List).single['photoId'],
        shift < 0 ? feb : mar,
      );
      expect(rows[2].sources.single.id, 'song-$target');
      final metrics = rows[3].data!['metrics'] as Map;
      expect(
        (metrics['items'] as List).single['steps'],
        shift < 0 ? 2111 : 3222,
      );
      expect((rows.last.data!['memories'] as List).single['sourceId'], key);

      final repeat = TaskRepeat(repo.agent);
      final plan = (await repeat.preview(thread, id))!;
      expect(
        plan.labels.skip(1).take(3),
        everyElement(contains(shift < 0 ? '前一天' : '后一天')),
      );
      expect(plan.labels.last, contains('沿途'));
      final again = await repeat.confirm(plan);
      await choose(again, target);
      expect((await runner.run(again)).status, AgentTaskStatus.succeeded);
      final other = await runner.review(thread, again);
      expect((other.last.data!['memories'] as List).single['sourceId'], target);
      expect(other[1].data!['photos'], isEmpty);
      expect(other[2].sources, isEmpty);
      expect((other[3].data!['metrics'] as Map)['items'], isEmpty);
      await repo.database.update(
        'entries',
        {'allow_ai': 0},
        where: 'id = ?',
        whereArgs: [key],
      );
      expect(
        (await runner.review(
          thread,
          id,
        )).every((s) => s.data == null && s.sources.isEmpty),
        isTrue,
      );
      final stillAllowed = await runner.review(thread, again);
      expect(
        (stillAllowed.last.data!['memories'] as List).single['sourceId'],
        target,
      );
    });
  }

  test('同日不同手札只取指定步骤的记忆，停用后不会回退到其他手札', () async {
    final store = CompanionMemoryStore(repo.database);
    for (final key in ['松树', '银杏']) {
      await write(key, DateTime(2026, 4, 5));
      await store.confirm(
        await CompanionMemoryStore.sourceOn(repo.database, key),
        '在山路看到$key',
      );
    }
    final id = await repo.agent.createTask(
      title: '两篇手札',
      threadId: thread,
      steps: ['查松树', '查银杏', '查看银杏手札的记忆'],
      stepInputs: [
        {'tool': 'search_records', 'query': '松树'},
        {'tool': 'search_records', 'query': '银杏'},
        {'tool': 'list_active_memories', 'fromStep': 2},
      ],
    );
    expect((await runner.run(id)).status, AgentTaskStatus.succeeded);
    final out = await runner.review(thread, id);
    expect((out.last.data!['memories'] as List).single['sourceId'], '银杏');
    await store.stop((await store.list(entryId: '银杏')).single);
    final after = await runner.review(thread, id);
    expect(after.last.data!['memories'], isEmpty);
    expect((await store.list(forModel: true)).single.source.id, '松树');
  });

  test('日期偏移只接受相对手札前后九十天内的整数，不能给记忆指定其他日期', () {
    void check(Map<String, Object?> input) =>
        AgentToolRegistry.validatePlan([search, input]);
    const life = {'tool': 'query_life_metrics', 'fromStep': 1};
    for (final offset in [-90, 0, 90]) {
      check({...life, 'dayOffset': offset});
    }
    for (final invalid in <Map<String, Object?>>[
      for (final offset in [-9223372036854775808, -91, 91, 0.5, '1', null])
        {...life, 'dayOffset': offset},
      {'tool': 'search_music_notes', 'dayOffset': 1},
      {'tool': 'list_active_memories', 'fromStep': 1, 'dayOffset': 1},
      {'tool': 'get_record', 'fromStep': 1, 'dayOffset': -1},
      {...life, 'days': 1, 'dayOffset': 1},
      {...life, 'fromStep': 2, 'dayOffset': 1},
    ]) {
      expect(
        () => check(invalid),
        throwsA(isA<AgentToolFailure>()),
        reason: '$invalid',
      );
    }
  });
}
