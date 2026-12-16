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
import 'package:tianlai/agent/task_revision.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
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
      {'tool': 'list_active_memories', 'fromStep': 1, 'dayOffset': 1},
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
  test('删掉引用步骤后仍只展示选定手札，旧计划和手动操作不能覆盖新步骤', () async {
    await entry(4);
    await entry(5);
    final runner = AgentTaskRunner(repo.agent);
    await runner.run(id);
    final link = TaskRecordLink(repo.agent);
    await link.choose(thread, (await link.choices(id, thread)).last);
    final receipt = (await repo.agent.taskSteps(id)).first;
    final old = (await runner.progress(thread, id))!.next!;
    final edit = await TaskRevision.load(repo.agent, thread, id);
    final initial = await edit.initial();
    final change = await edit.revise(initial, [
      {'tool': 'query_life_metrics', 'days': 3},
    ]);
    expect(await repo.agent.taskSteps(id), hasLength(5));
    await edit.save(change);
    await expectLater(edit.save(change), throwsA(isA<RecordConflict>()));
    expect(
      (await runner.run(id, onlyStep: old)).status,
      AgentTaskStatus.pending,
    );
    expect((await repo.agent.taskSteps(id)).first, receipt);
    await repo.close();
    await open();
    final reopened = AgentTaskRunner(repo.agent);
    await reopened.run(id);
    final out = await reopened.review(thread, id);
    expect(out.first.sources.single.id, 'diary4');
    expect((out.last.data!['metrics'] as Map)['days'], 3);
  });

  test('调整中的来源被撤权或任务被取消，保留原步骤与用户选择', () async {
    await entry(4);
    final runner = AgentTaskRunner(repo.agent);
    await runner.run(id, onlyStep: (await runner.progress(thread, id))!.next);
    final edit = await TaskRevision.load(repo.agent, thread, id);
    final changed = await (await edit.initial()).remove(0);
    final before = await repo.agent.taskSteps(id);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['diary4'],
    );
    await expectLater(edit.save(changed), throwsA(isA<RecordConflict>()));
    expect(await repo.agent.taskSteps(id), before);
    await repo.agent.cancelTask(id);
    await expectLater(edit.save(changed), throwsA(isA<RecordConflict>()));
    expect((await repo.agent.task(id)).status, AgentTaskStatus.cancelled);
  });

  test('重排保留的步骤会修正关联，省略来源、猜编号与外部动作不会执行', () async {
    final edit = await TaskRevision.load(repo.agent, thread, id);
    final draft = await edit.initial();
    final revised = await edit.revise(draft, [
      {'tool': 'query_life_metrics', 'days': 5},
      {'keepStep': 1},
      {'keepStep': 2},
    ]);
    expect(revised.inputs.last['fromStep'], 2);
    for (final action in [
      {'keepStep': 2},
      {'tool': 'get_record', 'id': 'diary4'},
      {'tool': 'send_mail'},
    ]) {
      await expectLater(
        edit.revise(draft, [action]),
        throwsA(anyOf(isA<RecordConflict>(), isA<AgentToolFailure>())),
      );
    }
    expect(await repo.agent.taskSteps(id), hasLength(5));
  });

  test('在线改计划不外发原查询词、标题及查找结果', () async {
    await entry(4);
    final runner = AgentTaskRunner(repo.agent);
    await runner.run(id, onlyStep: (await runner.progress(thread, id))!.next);
    final provider = _RevisionProvider();
    final runtime = AgentRuntime(repo, provider: provider);
    final edit = await TaskRevision.load(runtime, thread, id);
    final change = await edit.propose(
      await edit.initial(),
      '只留原来最后一项',
      AgentCancellationToken(),
    );
    expect(change.inputs.single['fromStep'], 1);
    expect(change.inputs.single['tool'], 'query_life_metrics');
    expect(provider.seen, contains('只留原来最后一项'));
    for (final word in ['盐湖', '沿岸', '夜曲', '沿途回忆', 'diary4']) {
      expect(provider.seen, isNot(contains(word)));
    }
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

  Future<void> prepare(WidgetTester tester) async {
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
  }

  testWidgets('边查边判断先说明范围，追问后按本人补充接续并显示原文', (tester) async {
    await prepare(tester);
    await entry(4);
    await repo.agent.cancelTask(id);
    await repo.agent.createTask(
      title: '那次盐湖散步时，湖面是什么颜色？',
      threadId: thread,
      steps: ['找手札', '查生活指标'],
      stepInputs: [
        {'tool': 'search_records', 'query': '盐湖'},
        {'tool': 'query_life_metrics', 'fromStep': 1},
      ],
    );
    AgentProviderResponse reply(String action, String text) => (
      content: null,
      toolCalls: [
        (
          id: 'lookup',
          name: 'decide_task_loop',
          arguments: {
            'action': action,
            'text': text,
            'citations': [
              if (action == 'finish') {'step': 2, 'item': 1},
            ],
            if (action == 'revise')
              'steps': [
                {'tool': 'get_record', 'fromStep': 1},
              ],
          },
        ),
      ],
    );
    final provider = FakeAgentProvider([
      reply('ask', '你指的是沿岸散步的那次吗？'),
      reply('revise', '生活指标里没有湖面的颜色，我想回到你那天写的手札里核对。'),
      reply('finish', '那天，湖面是粉色的。'),
      // The selected search hit and the opened entry show the same text.
      for (final withOther in [true, false])
        (
          content: null,
          toolCalls: [
            (
              id: 'review',
              name: 'review_task_answer',
              arguments: {
                if (withOther) 'otherFindings': ['unused'],
                'checks': [
                  {
                    'goal': '湖面颜色',
                    'verdict': 'supported',
                    'evidence': [1],
                    'gap': '',
                  },
                ],
              },
            ),
          ],
        ),
      (
        content: null,
        toolCalls: [
          (
            id: 'extra',
            name: 'decide_task_loop',
            arguments: {
              'action': 'revise',
              'text': '手札写了湖面的颜色。还需要查一下那天的步数。',
              'citations': [],
              'steps': [
                {'tool': 'query_life_metrics', 'fromStep': 1},
              ],
            },
          ),
        ],
      ),
      reply('partial', '这天没有保存步数。'),
    ], name: '模拟服务');
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: AgentWorkbenchScreen(
            runtime: AgentRuntime(repo, provider: provider),
          ),
        ),
      ),
    );
    await waitFor(tester, find.text('边查边判断'));
    await tester.ensureVisible(find.text('边查边判断'));
    await tester.tap(find.text('边查边判断'));
    await waitFor(tester, find.text('同意并开始'));
    expect(find.textContaining('模拟服务'), findsOneWidget);
    expect(find.textContaining('最多在线判断 20 次'), findsOneWidget);
    await capture(tester, 'preview53-consent');
    await tester.tap(find.text('同意并开始'));
    await waitFor(tester, find.text('补充后继续'));
    await tester.enterText(find.byType(TextField).last, '对，就是这次。');
    await tester.pump();
    await tester.tap(find.text('补充后继续'));
    await waitFor(tester, find.text('同意调整并继续'));
    expect(find.textContaining('当天的生活指标'), findsOneWidget);
    await capture(tester, 'preview53-change');
    await tester.tap(find.text('同意调整并继续'));
    await waitFor(tester, find.text('查看整理结果'));
    expect(find.text('那天，湖面是粉色的。'), findsOneWidget);
    expect(find.textContaining('沿岸散步时，水面变成了粉色。'), findsOneWidget);
    await capture(tester, 'preview53-loop');
    await tester.tap(find.text('查看整理结果'));
    await waitFor(tester, find.text('选入手札'));
    await tester.tap(find.text('在线核对结果'));
    await waitFor(tester, find.text('同意并开始'));
    await tester.pageBack();
    await waitFor(tester, find.text('在线核对结果'));
    await tester.tap(find.text('在线核对结果'));
    await waitFor(tester, find.text('同意并开始'));
    await tester.enterText(find.byType(TextField).last, '那天湖面什么颜色，又走了多少步？');
    await tester.pump();
    await tester.ensureVisible(find.text('同意并开始'));
    await tester.tap(find.text('同意并开始'));
    await waitFor(tester, find.text('同意并补查'));
    await capture(tester, 'preview54-supplement');
    await tester.tap(find.text('同意并补查'));
    await waitFor(tester, find.text('这天没有保存步数。'));
    await tester.tap(find.text('查看整理结果').hitTestable());
    await waitFor(tester, find.text('补查 · 那次盐湖散步时，湖面是什么颜色？').hitTestable());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('途中改计划，移除一步并修改日期，保存后手动继续', (tester) async {
    await prepare(tester);
    await entry(4);
    final runner = AgentTaskRunner(repo.agent);
    await runner.run(id, onlyStep: (await runner.progress(thread, id))!.next);
    await reopen(tester);
    await tester.tap(find.text('调整计划').hitTestable());
    await waitFor(tester, find.text('接下来'));
    await tester.tap(find.byTooltip('移除第 2 步'));
    await waitFor(tester, find.text('恢复原计划'));
    await tester.tap(find.textContaining('当天的生活指标'));
    await waitFor(tester, find.text('放入计划'));
    await tester.tap(find.byTooltip('减少查找日期'));
    await tester.pump();
    await tester.tap(find.text('放入计划'));
    await waitFor(tester, find.textContaining('前一天的生活指标'));
    await capture(tester, 'preview51-revise');
    await tester.tap(find.text('保存'));
    await waitFor(tester, find.text('继续').hitTestable());
    expect((await repo.agent.task(id)).status, AgentTaskStatus.pending);
    expect(await repo.agent.taskSteps(id), hasLength(4));
    await tester.tap(find.text('继续').hitTestable());
    await waitFor(tester, find.text('选入手札'));
    expect(find.text('2026-06-03 · 身体记录'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('先收起选择，重进后点手札继续到结果页', (tester) async {
    await prepare(tester);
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

class _RevisionProvider extends FakeAgentProvider {
  _RevisionProvider() : super([]);
  String seen = '';
  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    seen = messages.toString();
    return (
      content: null,
      toolCalls: [
        (
          id: 'revise',
          name: 'revise_remaining',
          arguments: <String, Object?>{
            'remaining': [
              <String, Object?>{'keepStep': 5},
            ],
          },
        ),
      ],
    );
  }
}
