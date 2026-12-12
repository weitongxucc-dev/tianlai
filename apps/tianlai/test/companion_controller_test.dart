import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_controller.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/record.dart';

import 'companion_test_support.dart';

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-companion-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test('跨年凌晨只回看昨日，今天问候独立，完成时间按半开区间', () async {
    final store = FollowUpStore(repository.agent);
    final yesterday = DateTime(2026, 12, 31);
    final today = DateTime(2027);
    for (final (id, instant) in [
      ('before', yesterday.subtract(const Duration(milliseconds: 1))),
      ('start', yesterday),
      ('end', today),
      ('later', today.add(const Duration(hours: 1))),
    ]) {
      await insertRecord(repository, id: id, title: id, createdAt: instant);
      await store.save((title: id, at: null), source: '手动填写');
      final task = (await store.active()).single;
      await store.finish(task, done: true);
      await repository.database.update(
        'agent_tasks',
        {'updated_at': instant.millisecondsSinceEpoch},
        where: 'id=?',
        whereArgs: [task.task.id],
      );
    }
    expect((await store.completedOn(yesterday)).single.title, 'start');
    var time = DateTime(2027, 1, 1, 4, 59);
    final controller = CompanionController(repository, now: () => time);
    final home = await controller.loadHome();
    expect(home.todayRecords, 2);
    expect(home.reviewDate, yesterday);
    expect(home.reviewCount, 1);
    expect(home.completedCount, 1);
    time = DateTime(2027, 1, 1, 5);
    expect((await controller.loadHome()).reviewDate, today);
  });

  test('查找快照独立，覆盖十条以外的记忆，停用、修订和母记录撤权实时生效', () async {
    final now = DateTime.now();
    final db = repository.database;
    final store = CompanionMemoryStore(db);
    await insertRecord(repository, id: 'parent', title: '小溪旁', createdAt: now);
    await insertRecord(
      repository,
      id: 'child',
      parentId: 'parent',
      createdAt: now,
    );
    final source = await CompanionMemoryStore.sourceOn(db, 'child');
    for (var i = 0; i < 12; i++) {
      await store.confirm(source, '小溪 Track $i');
    }
    final controller = CompanionController(repository)..query = ' 小溪 ';
    final pending = controller.load();
    controller.query = 'track 11';
    final first = await pending;
    expect(first.query, '小溪');
    expect(first.memories, hasLength(12));
    final match = (await controller.load()).memories.single;
    expect(match.text, '小溪 Track 11');
    await store.stop(match);
    expect((await controller.load()).memories, isEmpty);
    controller.query = '小溪';
    await db.update(
      'entries',
      {'revision': 2},
      where: 'id=?',
      whereArgs: ['child'],
    );
    expect((await controller.load()).memories, isEmpty);
    await store.confirm(
      await CompanionMemoryStore.sourceOn(db, 'child'),
      '小溪新记忆',
    );
    expect((await controller.load()).memories, hasLength(1));
    await db.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['parent'],
    );
    final result = await controller.load();
    expect(result.memories, isEmpty);
    expect(result.records.single.id, 'parent');
    expect(await repository.agent.threads(), isEmpty);
  });

  test('本机能查到关闭 AI 参考的音乐随感正文，保留歌曲关联', () async {
    await repository.save(
      RecordDraft(
        id: 'draft-song',
        scope: 'song',
        entryId: 'song-entry',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: '听见了弦乐',
        allowAi: false,
        song: const SongSnapshot(id: 'song', title: '暮光', artist: '乐队'),
      ),
    );
    final result = await (CompanionController(repository)..query = '弦乐').load();
    expect(result.records.single.song?.title, '暮光');
    expect(result.memories, isEmpty);
    expect(result.followUps, isEmpty);
  });

  test('问候使用今天的真实记录和相册照片数', () async {
    final now = DateTime(2026, 11, 16, 20, 30);
    await insertRecord(
      repository,
      id: 'today',
      createdAt: DateTime(2026, 11, 16, 10),
      title: '今天的事',
      body: '在公园走了一会儿。',
    );
    await insertRecord(
      repository,
      id: 'four-days',
      createdAt: DateTime(2026, 11, 12, 9),
      title: '四天前',
    );
    await insertPhoto(
      repository,
      id: 'photo-one',
      capturedAt: DateTime(2026, 11, 1),
    );

    final data = await CompanionController(
      repository,
      now: () => now,
    ).loadHome();

    expect(data.greeting.text, '晚上好。今天写了 1 条，最后一条是《今天的事》。相册有 1 张照片。');
    expect(data.greeting.action, isNull);
    expect(data.records.map((entry) => entry.id), ['today', 'four-days']);
    expect(data.photos, hasLength(1));
  });

  test('没有记录和照片时给出可开始的动作，不编造内容', () async {
    final data = await CompanionController(
      repository,
      now: () => DateTime(2026, 11, 16, 9),
    ).loadHome();

    expect(data.greeting.text, startsWith('早上好。'));
    expect(data.greeting.text, contains('还没有记录'));
    expect(data.greeting.text, contains('相册还没有照片'));
    expect(data.greeting.action, CompanionGreetingAction.createRecord);
    expect(data.records, isEmpty);
    expect(data.photos, isEmpty);
  });

  test('最近 7 天没有记录时引用真实的旧记录', () async {
    await insertRecord(
      repository,
      id: 'old',
      createdAt: DateTime(2026, 10, 1, 8),
      title: '旧记录',
    );

    final data = await CompanionController(
      repository,
      now: () => DateTime(2026, 11, 16, 20),
    ).loadHome();

    expect(data.greeting.text, contains('最近 7 天还没有记录'));
    expect(data.greeting.text, contains('上次是 2026年10月1日《旧记录》'));
    expect(data.greeting.action, CompanionGreetingAction.openAlbum);
    expect(data.records, isEmpty);
  });

  test('陪伴首页线索复用 Agent 任务和真实来源', () async {
    await insertRecord(
      repository,
      id: 'agent-source',
      createdAt: DateTime(2026, 11, 16, 9),
      title: '周末记录',
      body: '准备整理周末的记录。',
    );
    final thread = await repository.agent.generalThread();
    await repository.agent.createTask(
      title: '整理周末记录',
      steps: ['查找记录', '生成草稿'],
      threadId: thread.id,
    );

    final data = await CompanionController(
      repository,
      now: () => DateTime(2026, 11, 16, 20),
    ).loadHome();

    expect(data.agent.tasks.single.title, '整理周末记录');
    expect(data.agent.leads.single.title, '整理周末记录');
    expect(data.agent.leads.single.sourceLabel, 'Agent 任务');
    expect(data.agent.leads.single.statusLabel, '待执行');
    expect(
      data.agent.leads.single.actions,
      containsAll([
        CompanionLeadAction.continueWork,
        CompanionLeadAction.defer,
        CompanionLeadAction.close,
      ]),
    );
  });

  test('没有 Agent 状态时使用真实记录作为首页线索', () async {
    await insertRecord(
      repository,
      id: 'today-lead',
      createdAt: DateTime(2026, 11, 16, 9),
      title: '今天的散步',
      body: '',
    );

    final data = await CompanionController(
      repository,
      now: () => DateTime(2026, 11, 16, 20),
    ).loadHome();

    expect(data.agent.leads.single.title, '今天留下的内容可以回看');
    expect(data.agent.leads.single.sourceId, 'today-lead');
    expect(data.agent.leads.single.summary, '可以打开《今天的散步》继续回看。');
    expect(data.agent.leads.single.evidenceLabel, '2026年11月16日');
  });

  test('关键词可以命中记录补充', () async {
    await insertRecord(
      repository,
      id: 'parent',
      createdAt: DateTime(2026, 11, 16, 9),
      title: '公园散步',
      body: '看见树。',
    );
    await insertRecord(
      repository,
      id: 'child',
      createdAt: DateTime(2026, 11, 16, 10),
      parentId: 'parent',
      body: '树叶变黄了。',
    );

    final controller =
        CompanionController(repository, now: () => DateTime(2026, 11, 16, 20))
          ..query = '树叶'
          ..recordRange = CompanionRecordRange.all;
    final data = await controller.load();

    expect(data.records, hasLength(1));
    expect(data.records.single.id, 'parent');
    expect(data.records.single.additionCount, 1);
  });

  test('记录时间范围按本地日期边界过滤', () async {
    await insertRecord(
      repository,
      id: 'today',
      createdAt: DateTime(2026, 11, 16),
    );
    await insertRecord(
      repository,
      id: 'week-edge',
      createdAt: DateTime(2026, 11, 10),
    );
    await insertRecord(
      repository,
      id: 'week-out',
      createdAt: DateTime(2026, 11, 9, 23, 59),
    );
    await insertRecord(
      repository,
      id: 'month-edge',
      createdAt: DateTime(2026, 11),
    );
    await insertRecord(
      repository,
      id: 'old',
      createdAt: DateTime(2026, 10, 31, 23, 59),
    );
    final controller = CompanionController(
      repository,
      now: () => DateTime(2026, 11, 16, 20),
    );

    controller.recordRange = CompanionRecordRange.today;
    expect((await controller.load()).records.map((entry) => entry.id), [
      'today',
    ]);

    controller.recordRange = CompanionRecordRange.last7Days;
    expect((await controller.load()).records.map((entry) => entry.id), [
      'today',
      'week-edge',
    ]);

    controller.recordRange = CompanionRecordRange.thisMonth;
    expect((await controller.load()).records.map((entry) => entry.id), [
      'today',
      'week-edge',
      'week-out',
      'month-edge',
    ]);

    controller.recordRange = CompanionRecordRange.all;
    expect((await controller.load()).records.map((entry) => entry.id), [
      'today',
      'week-edge',
      'week-out',
      'month-edge',
      'old',
    ]);
  });

  test('照片按拍摄日期范围过滤，并按补充或关联记录文字命中', () async {
    final today = await insertPhoto(
      repository,
      id: 'photo-today',
      capturedAt: DateTime(2026, 11, 16),
    );
    final recent = await insertPhoto(
      repository,
      id: 'photo-recent',
      capturedAt: DateTime(2026, 11, 6),
    );
    final old = await insertPhoto(
      repository,
      id: 'photo-old',
      capturedAt: DateTime(2026, 9, 17),
    );
    await insertRecord(
      repository,
      id: 'photo-note',
      createdAt: DateTime(2026, 11, 7, 9),
      albumPhotoId: recent.id,
      body: '第一次笑。',
    );
    await insertRecord(
      repository,
      id: 'photo-link',
      createdAt: DateTime(2026, 9, 18, 9),
      title: '满月记录',
      body: '那天拍了一张照片。',
    );
    await linkRecordToPhoto(repository, entryId: 'photo-link', photo: old);

    final controller = CompanionController(
      repository,
      now: () => DateTime(2026, 11, 16, 20),
    );

    controller.photoRange = CompanionPhotoRange.today;
    expect((await controller.load()).photos.map((hit) => hit.photo.id), [
      today.id,
    ]);

    controller.photoRange = CompanionPhotoRange.last30Days;
    expect((await controller.load()).photos.map((hit) => hit.photo.id), [
      today.id,
      recent.id,
    ]);

    controller.photoRange = CompanionPhotoRange.all;
    expect((await controller.load()).photos, hasLength(3));

    controller.query = '第一次笑';
    final noteHit = (await controller.load()).photos.single;
    expect(noteHit.photo.id, recent.id);
    expect(noteHit.noteMatch, contains('第一次笑'));
    expect(noteHit.noteCount, 1);

    controller.query = '满月';
    final linkHit = (await controller.load()).photos.single;
    expect(linkHit.photo.id, old.id);
    expect(linkHit.recordMatch, '满月记录');

    controller.query = '不存在的词';
    expect((await controller.load()).photos, isEmpty);
  });

  test('关闭供 AI 参考的记录仍能在本机检索到', () async {
    await insertRecord(
      repository,
      id: 'local-only',
      createdAt: DateTime(2026, 11, 16, 9),
      title: '只给本地看',
      body: '这段内容不供 AI 参考。',
      allowAi: false,
    );

    final controller =
        CompanionController(repository, now: () => DateTime(2026, 11, 16, 20))
          ..query = '本地'
          ..recordRange = CompanionRecordRange.all;
    final data = await controller.load();

    expect(data.records.single.id, 'local-only');
    expect(data.records.single.allowAi, isFalse);
  });
}
