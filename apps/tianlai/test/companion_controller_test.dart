import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_controller.dart';
import 'package:tianlai/records/record_repository.dart';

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

    final data = await CompanionController(repository, now: () => now).load();

    expect(data.greeting.text, '晚上好。今天写了 1 条，最后一条是《今天的事》。相册有 1 张照片。');
    expect(data.greeting.action, isNull);
    expect(data.records.map((entry) => entry.id), ['today', 'four-days']);
    expect(data.photos, hasLength(1));
  });

  test('没有记录和照片时给出可开始的动作，不编造内容', () async {
    final data = await CompanionController(
      repository,
      now: () => DateTime(2026, 11, 16, 9),
    ).load();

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
    ).load();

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
    ).load();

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
    ).load();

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
