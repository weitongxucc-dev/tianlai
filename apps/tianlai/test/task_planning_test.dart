import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/ui/app_theme.dart';

class _Observer extends FakeAgentProvider {
  _Observer(super.responses) : super(name: '模拟服务');
  final sent = <String>[];
  final schemas = <List<String>>[];
  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) {
    sent.add(jsonEncode(messages));
    schemas.add([
      for (final t in tools) ((t['function'] as Map)['name'] as String),
    ]);
    return super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
  }
}

const AgentProviderResponse clarify = (
  content: null,
  toolCalls: [
    (id: 'ask', name: 'ask_task_detail', arguments: {'question': '想整理哪次旅行？'}),
  ],
);
const AgentProviderResponse plan = (
  content: null,
  toolCalls: [
    (
      id: 'plan',
      name: 'create_task',
      arguments: {
        'title': '盐湖之旅',
        'steps': ['查手札', '查记忆'],
        'stepInputs': [
          {'tool': 'search_records', 'query': '盐湖'},
          {'tool': 'list_active_memories', 'query': '盐湖'},
        ],
      },
    ),
  ],
);
void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('tl-planning-');
    repo = await RecordRepository.open(
      '${temp.path}/db',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(() async {
      await repo.close();
      await temp.delete(recursive: true);
    });
  });

  test('只发送本次规划和连续补充，普通对话不复用规划内容', () async {
    final model = _Observer([clarify, plan, (content: '好的', toolCalls: [])]);
    final runtime = AgentRuntime(repo, provider: model);
    final thread = (await runtime.generalThread()).id;
    await runtime.answerLocally(await runtime.send(thread, '另一个话题的私密信息'));
    final parent = await runtime.answer(
      await runtime.send(thread, '把旅行写成手札', planOnly: true),
    );
    expect(await runtime.toolConfirmations(), isEmpty);
    await runtime.answer(
      await runtime.send(thread, '盐湖', planOnly: true, planFor: parent),
    );
    expect(model.sent[1], contains('想整理哪次旅行'));
    expect(model.sent[1], contains('把旅行写成手札'));
    expect(model.sent[1], isNot(contains('另一个话题的私密信息')));
    expect(
      model.schemas.last,
      unorderedEquals(['ask_task_detail', 'create_task']),
    );
    expect(await runtime.tasks(), isEmpty);
    expect((await runtime.toolConfirmations()).single.status, 'pending');
    await runtime.answer(await runtime.send(thread, '聊点别的'));
    expect(model.sent.last, isNot(contains('盐湖')));
    expect(model.sent.last, isNot(contains('把旅行写成手札')));
    await expectLater(
      runtime.answer(
        await runtime.send(thread, '过时补充', planOnly: true, planFor: parent),
      ),
      throwsA(isA<RecordConflict>()),
    );
    expect(model.sent, hasLength(3));
  });

  test('混合读取和提议全部停止，不降级读本机，也不产生待执行项', () async {
    final model = _Observer([
      (
        content: null,
        toolCalls: [
          ...plan.toolCalls,
          (
            id: 'unexpected',
            name: 'search_records',
            arguments: {'query': '盐湖'},
          ),
        ],
      ),
    ]);
    final runtime = AgentRuntime(repo, provider: model);
    final thread = (await runtime.generalThread()).id;
    final user = await runtime.send(thread, '帮我整理', planOnly: true);
    await expectLater(runtime.answer(user), throwsA(isA<RecordConflict>()));
    expect(await runtime.toolConfirmations(), isEmpty);
    expect(await repo.database.query('agent_tool_calls'), isEmpty);
    expect(await runtime.tasks(), isEmpty);
    expect((await runtime.messages(thread)).single.role.name, 'user');
  });

  test('普通发送先提出计划，未确认前不查资料，保留完整原话', () async {
    final model = _Observer([plan, (content: '可以，聊点别的。', toolCalls: [])]);
    final runtime = AgentRuntime(repo, provider: model);
    final thread = (await runtime.generalThread()).id;
    const goal = '把盐湖那天的手札和确认过的记忆合在一起回顾一下。';
    await runtime.answer(await runtime.send(thread, goal), stream: true);
    expect(model.sent, hasLength(1));
    final item = (await runtime.toolConfirmations()).single;
    expect(item.status, 'pending');
    expect(await runtime.tasks(), isEmpty);
    expect(
      (await repo.database.query(
        'agent_tool_calls',
      )).map((r) => r['tool_name']),
      ['create_task'],
    );
    final task = await runtime.confirmLocalPlan(
      (await TaskReadPreview.load(repo.database, item))!,
    );
    final loop = await TaskLoop.open(
      runtime,
      thread,
      task,
      includePlanning: true,
    );
    expect(loop.originalGoal, goal);
    expect(loop.callsLeft, 19);
    await runtime.answer(await runtime.send(thread, '我们聊点别的吧'));
    expect(model.sent.last, isNot(contains('盐湖')));
  });

  test('普通对话中计划和读取混在一起不会执行', () async {
    final model = _Observer([
      (
        content: null,
        toolCalls: [
          (id: 'read', name: 'search_records', arguments: {'query': '盐湖'}),
          ...plan.toolCalls,
        ],
      ),
    ]);
    final runtime = AgentRuntime(repo, provider: model);
    final thread = (await runtime.generalThread()).id;
    final message = await runtime.send(thread, '帮我对照整理这些记录');
    await expectLater(
      runtime.answer(message, stream: true),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repo.database.query('agent_tool_calls'), isEmpty);
    expect(await runtime.toolConfirmations(), isEmpty);
  });

  test('规划不准猜手札编号，也不能转到本机读取', () async {
    final model = _Observer([
      (
        content: null,
        toolCalls: [
          (
            id: 'guessed',
            name: 'create_task',
            arguments: {
              'title': '读资料',
              'steps': ['读手札'],
              'stepInputs': [
                {'tool': 'get_record', 'id': 'unknown'},
              ],
            },
          ),
        ],
      ),
    ]);
    final runtime = AgentRuntime(repo, provider: model);
    final id = await runtime.send(
      (await runtime.generalThread()).id,
      '看一下资料',
      planOnly: true,
    );
    await expectLater(runtime.answer(id), throwsA(isA<RecordConflict>()));
    await expectLater(
      runtime.answerLocally(id),
      throwsA(isA<RecordConflict>()),
    );
    expect(await runtime.toolConfirmations(), isEmpty);
    expect(await repo.database.query('agent_tool_calls'), isEmpty);
  });
  test('重新打开时保留本人最初条件和补充，不带入无关对话或自动请求', () async {
    final model = _Observer([clarify, plan]);
    final runtime = AgentRuntime(repo, provider: model);
    final thread = (await runtime.generalThread()).id;
    await runtime.answerLocally(await runtime.send(thread, '与计划无关的普通对话'));
    final id = await runtime.answer(
      await runtime.send(thread, '比较旅行前后，缺资料请说明', planOnly: true),
    );
    await runtime.answer(
      await runtime.send(thread, '盐湖', planOnly: true, planFor: id),
    );
    final preview = (await TaskReadPreview.load(
      repo.database,
      (await runtime.toolConfirmations()).single,
    ))!;
    final task = await runtime.confirmLocalPlan(preview);
    final current = await TaskLoop.open(
      runtime,
      thread,
      task,
      includePlanning: true,
    );
    expect(current.callsLeft, 18);
    expect(current.originalGoal, '比较旅行前后，缺资料请说明\n补充：盐湖');
    current.cancel();
    final file = repo.database.path;
    await repo.close();
    repo = await RecordRepository.open(
      file,
      factory: databaseFactoryFfiNoIsolate,
    );
    final resumed = await TaskLoop.open(
      AgentRuntime(repo, provider: model),
      thread,
      task,
    );
    expect(resumed.originalGoal, current.originalGoal);
    expect(resumed.callsLeft, 20);
    expect(model.sent, hasLength(2));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('先列计划，补充后核对再保存 $scale', (tester) async {
      final model = _Observer([clarify, plan]);
      final runtime = AgentRuntime(repo, provider: model);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final boundary = GlobalKey();
      if (Platform.environment.containsKey('TL027_CAPTURES')) {
        await tester.runAsync(() async {
          for (final (family, asset) in [
            ('MiSans', 'assets/fonts/MiSansVF.ttf'),
            ('Noto Sans SC', 'assets/fonts/notosanssc.ttf'),
            ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          ]) {
            await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
          }
        });
      }
      Future<void> capture(String name) async {
        final root = Platform.environment['TL027_CAPTURES'];
        if (root == null) return;
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await Directory(root).create(recursive: true);
            await File(
              '$root/$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 844),
                textScaler: TextScaler.linear(scale),
              ),
              child: AgentWorkbenchScreen(runtime: runtime),
            ),
          ),
        ),
      );
      Future<void> waitFor(Finder f) async {
        for (var i = 0; i < 65 && f.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 70));
        }
        expect(f, findsWidgets);
        await tester.pump(const Duration(milliseconds: 350));
      }

      Future<void> tap(Finder f) async {
        await waitFor(f);
        await tester.ensureVisible(f);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(f);
        await tester.pump();
      }

      await waitFor(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '我想整理旅行资料');
      if (scale == 1.0) {
        await tap(find.byTooltip('发送'));
      } else {
        await tap(find.text('先列计划'));
      }
      await waitFor(find.text('补充这份计划，确认后再查资料'));
      expect(await runtime.tasks(), isEmpty);
      await tester.enterText(find.byType(TextField), '盐湖');
      await tap(find.byTooltip('发送'));
      await waitFor(find.text('确认并开始'));
      expect(await runtime.tasks(), isEmpty);
      expect(find.text('只保存计划'), findsOneWidget);
      if (scale == 1.0) {
        await tester.ensureVisible(find.text('确认并开始'));
        await tester.pumpAndSettle();
        await capture('preview57-proposal');
        await tap(find.text('保存计划并在线核对'));
        await waitFor(find.text('同意并开始'));
        expect(find.textContaining('最多在线判断 18 次'), findsOneWidget);
        expect(find.text('我想整理旅行资料\n补充：盐湖'), findsOneWidget);
        await tester.pumpAndSettle();
        await capture('preview57-scope');
        await tap(find.text('返回，暂不使用在线判断'));
      } else {
        await tap(find.text('只保存计划'));
      }
      await waitFor(find.text('已创建任务'));
      expect((await runtime.tasks()).single.title, '盐湖之旅');
      expect(model.sent, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
