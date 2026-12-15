import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'package:tianlai/agent/agent_tools.dart';
import 'package:tianlai/agent/task_record_link.dart';
import 'package:tianlai/agent/task_repeat.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repo;
  late String thread, id;
  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(directory.path, 'linked.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    await repo.agent.recoverInterruptedTasks();
  }

  Future<void> entry(int d, {bool song = false}) async {
    final key = song ? 'song$d' : 'diary$d';
    await repo.save(
      RecordDraft(
        id: 'draft-$key',
        scope: key,
        entryId: key,
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 6, d, 23, 59),
        title: song
            ? '夜曲$d'
            : d == 4
            ? '盐湖边的落日'
            : '清晨再去盐湖',
        body: song
            ? '听歌$d'
            : d == 4
            ? '沿岸散步时，水面变成了粉色。'
            : '风停了，远山倒映在湖面上。',
        allowAi: true,
        song: song ? SongSnapshot(id: key, title: '夜曲$d', artist: '乐团') : null,
      ),
    );
  }

  Future<String> photo(int d) async {
    final dir = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final file = await File(
      path.join(dir.path, 'photo$d.jpg'),
    ).writeAsBytes([1, 2, 3]);
    final media = await repo.attachments.registerCopied(
      id: 'p$d',
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: 'trip.jpg',
      width: 12,
      height: 15,
      durationMs: 0,
    );
    return (await repo.album.addPhoto(
      mediaId: media.id,
      capturedAt: DateTime(2026, 6, d),
    )).id;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('linked-');
    addTearDown(() => directory.delete(recursive: true));
    await open();
    addTearDown(() => repo.close());
    thread = (await repo.agent.generalThread()).id;
    id = await repo.agent.createTask(
      title: '沿途回忆',
      threadId: thread,
      steps: ['找手札', '读原文', '照片', '音乐', '生活指标'],
      stepInputs: [
        {'tool': 'search_records', 'query': '盐湖'},
        {'tool': 'get_record', 'fromStep': 1},
        {'tool': 'search_album_photos', 'fromStep': 1, 'limit': 1},
        {
          'tool': 'search_music_notes',
          'fromStep': 1,
          'query': '夜曲',
          'limit': 1,
        },
        {'tool': 'query_life_metrics', 'fromStep': 1},
      ],
    );
  });
  test('排除越序、无关来源和冲突日期', () {
    for (final input in [
      {'tool': 'get_record', 'fromStep': 2},
      {'tool': 'get_record', 'fromStep': 0},
      {'tool': 'get_record', 'fromStep': 1, 'id': 'x'},
      {'tool': 'query_life_metrics', 'days': 7, 'fromStep': 1},
      {'tool': 'list_active_memories', 'fromStep': 1},
    ]) {
      expect(
        () => AgentToolRegistry.validatePlan([
          {'tool': 'search_records', 'query': '湖'},
          input,
        ]),
        throwsA(isA<AgentToolFailure>()),
      );
    }
    expect(
      () => AgentToolRegistry.validatePlan([
        {'tool': 'list_active_memories'},
        {'tool': 'get_record', 'fromStep': 1},
      ]),
      throwsA(isA<AgentToolFailure>()),
    );
  });
  test('多篇等本人选择，重开仍在，按选定日查三类资料，复用时重新选择', () async {
    for (final d in [4, 5]) {
      await entry(d);
      await entry(d, song: true);
      await LifeStore.of(repo).saveSteps(DateTime(2026, 6, d), d * 1000);
    }
    final wanted = await photo(4);
    await photo(5);
    expect(
      (await AgentTaskRunner(repo.agent).run(id)).status,
      AgentTaskStatus.waitingForUser,
    );
    expect(
      (await repo.agent.taskSteps(id)).first.resultJson,
      isNot(contains('沿岸')),
    );
    await repo.close();
    await open();
    final links = TaskRecordLink(repo.agent);
    final options = await links.choices(id, thread);
    expect(options.map((c) => c.record.id), ['diary5', 'diary4']);
    await links.choose(thread, options.last);
    await expectLater(
      links.choose(thread, options.first),
      throwsA(isA<RecordConflict>()),
    );
    final runner = AgentTaskRunner(repo.agent);
    expect((await runner.run(id)).status, AgentTaskStatus.succeeded);
    final out = await runner.review(thread, id);
    expect(out.first.sources.single.id, 'diary4');
    expect(out[1].sources.single.id, 'diary4');
    expect((out[2].data!['photos'] as List).single['photoId'], wanted);
    expect(out[3].sources.single.id, 'song4');
    expect(out.last.data.toString(), contains('4000'));
    expect(out.last.data.toString(), isNot(contains('5000')));
    expect(TaskJournal.excerpts(out).map((e) => e.text), [
      '沿岸散步时，水面变成了粉色。',
      '听歌4',
    ]);
    expect(
      out.skip(2).map((s) => s.data!['recordDay']),
      everyElement('2026-06-04'),
    );
    final journal = TaskJournal(runner, thread, id);
    final draft = (await journal.createDraft(TaskJournal.excerpts(out))).draft!;
    expect(draft.body, contains('沿岸散步时，水面变成了粉色。'));
    expect(draft.body, contains('听歌4'));
    expect(draft.body, isNot(contains('远山')));
    expect(draft.body, isNot(contains('听歌5')));
    final repeat = TaskRepeat(repo.agent);
    final again = await repeat.confirm((await repeat.preview(thread, id))!);
    expect((await runner.run(again)).status, AgentTaskStatus.waitingForUser);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['diary4'],
    );
    expect(
      (await runner.review(
        thread,
        id,
      )).every((s) => s.data == null && s.sources.isEmpty),
      isTrue,
    );
  });
  test('没有手札时停止，重试仅命中一篇可直接继续', () async {
    final runner = AgentTaskRunner(repo.agent);
    expect((await runner.run(id)).status, AgentTaskStatus.failed);
    expect((await repo.agent.taskSteps(id)).last.resultJson, isNull);
    await entry(4);
    expect(
      (await runner.run(id, retryFailed: true)).status,
      AgentTaskStatus.succeeded,
    );
    await entry(5);
    expect((await runner.review(thread, id)).first.sources.single.id, 'diary4');
  });
  test('选项已更改、任务已取消时不接受迟到的选择', () async {
    await entry(4);
    await entry(5);
    await AgentTaskRunner(repo.agent).run(id);
    final links = TaskRecordLink(repo.agent);
    final items = await links.choices(id, thread);
    await repo.database.rawUpdate(
      'UPDATE entries SET revision=revision+1 WHERE id=?',
      ['diary4'],
    );
    await expectLater(
      links.choose(thread, items.last),
      throwsA(isA<RecordConflict>()),
    );
    await repo.agent.cancelTask(id);
    await expectLater(
      links.choose(thread, items.first),
      throwsA(isA<RecordConflict>()),
    );
    expect((await repo.agent.task(id)).status, AgentTaskStatus.cancelled);
  });
  Future<void> waitFor(
    WidgetTester tester,
    Finder ready, {
    bool absent = false,
  }) async {
    for (var i = 0; i < 60 && ready.evaluate().isEmpty != absent; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ready, absent ? findsNothing : findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  final boundary = GlobalKey();
  Future<void> capture(WidgetTester tester, String name) async {
    final dir = Platform.environment['TL027_CAPTURES'];
    if (dir == null) return;
    await tester.runAsync(() async {
      final image =
          await (boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(dir).create(recursive: true);
        await File(
          path.join(dir, '$name.png'),
        ).writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  Future<void> reopen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await repo.close();
      await open();
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: AgentWorkbenchScreen(runtime: repo.agent),
        ),
      ),
    );
    await waitFor(tester, find.byKey(const Key('agent-offline-status')));
  }

  testWidgets('先收起选择，重进后点手札继续到结果页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    if (Platform.environment.containsKey('TL027_CAPTURES')) {
      await tester.runAsync(() async {
        for (final (family, file) in [
          ('MiSans', 'MiSansVF'),
          ('Noto Sans SC', 'notosanssc'),
          ('JetBrains Mono', 'jetbrainsmono'),
          ('Noto Serif SC', 'notoserifsc'),
        ]) {
          await (FontLoader(
            family,
          )..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
        }
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    await entry(4);
    await entry(5);
    await entry(4, song: true);
    await LifeStore.of(repo).saveSteps(DateTime(2026, 6, 4), 4872);
    await repo.agent.cancelTask(id);
    id = await repo.agent.createTask(
      title: '回顾盐湖的那一天',
      threadId: thread,
      steps: ['找出写盐湖的手札', '查看当天的步数', '翻翻当天的照片', '重温音乐随感'],
      stepInputs: [
        {'tool': 'search_records', 'query': '盐湖'},
        {'tool': 'query_life_metrics', 'fromStep': 1},
        {'tool': 'search_album_photos', 'fromStep': 1},
        {'tool': 'search_music_notes', 'fromStep': 1},
      ],
    );
    await reopen(tester);
    await tester.tap(find.text('运行').hitTestable());
    await waitFor(tester, find.text('稍后再选'));
    await tester.tap(find.text('稍后再选'));
    await waitFor(tester, find.text('选择手札').hitTestable());
    await reopen(tester);
    await tester.tap(find.text('选择手札').hitTestable());
    await waitFor(tester, find.text('沿岸散步时，水面变成了粉色。'));
    await capture(tester, 'preview50-choice');
    await tester.tap(find.text('沿岸散步时，水面变成了粉色。'));
    await waitFor(tester, find.text('选入手札'));
    expect((await repo.agent.task(id)).status, AgentTaskStatus.succeeded);
    expect(find.textContaining('远山'), findsNothing);
    expect(find.text('2026-06-04 · 身体记录'), findsOneWidget);
    await capture(tester, 'preview50-result');
    await tester.pumpWidget(const SizedBox());
  });
}
