import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_voice_playback.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/phone_sources_screen.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/voice/voice_service.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

class _ReviewRuntime extends AgentRuntime {
  _ReviewRuntime(super.repository);
  bool? approved;
  bool? stopped;
  @override
  Future<String> answer(
    String userMessageId, {
    AgentProvider? overrideProvider,
    Future<bool> Function(AgentFallbackReview)? reviewFallback,
    AgentCancellationToken? cancellation,
    bool stream = false,
    void Function(String delta)? onDelta,
  }) async {
    approved = await reviewFallback!((
      destination: 'https://api.deepseek.com',
      customDestination: false,
      historyCount: 0,
      memoryCount: 0,
    ));
    stopped = cancellation?.cancelled;
    throw const AgentProviderCancelled();
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-agent-ui-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<void> seedRecord({String body = '周末去看海，记得带相机。', SongSnapshot? song}) =>
      repository.save(
        RecordDraft(
          id: 'agent-ui-create',
          scope: 'agent-ui',
          entryId: 'agent-ui-source',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 12, 1),
          title: '周末',
          body: body,
          song: song,
          allowAi: true,
        ),
      );

  Widget screen(
    RecordRepository value, {
    AgentVoiceSynthesizer? synthesize,
    AgentVoicePlayerFactory? createPlayer,
    AgentLocalReader Function()? createReader,
    double scale = 1,
  }) => MaterialApp(
    theme: buildTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: AgentWorkbenchScreen(
      runtime: value.agent,
      synthesizeReply: synthesize,
      createVoicePlayer: createPlayer,
      createLocalReader: createReader,
    ),
  );

  Future<String> seedReply(
    String text, {
    List<Map<String, Object?>> artifacts = const [],
    bool online = false,
  }) async {
    final thread = await repository.agent.generalThread();
    final user = await repository.agent.send(thread.id, '测试请求 $text');
    final assistant = await repository.agent.answerLocally(user);
    await repository.database.update(
      'agent_messages',
      {
        'text': text,
        if (online) 'provider': 'DeepSeek',
        'context_json': jsonEncode({'artifacts': artifacts}),
      },
      where: 'id = ?',
      whereArgs: [assistant],
    );
    return assistant;
  }

  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    bool absent = false,
  }) async {
    for (var attempt = 0; attempt < 12; attempt++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (finder.evaluate().isEmpty == absent) return;
    }
    expect(finder, absent ? findsNothing : findsWidgets);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await pumpUntil(tester, finder);
    await tester.ensureVisible(finder);
    final target = finder.hitTestable();
    await pumpUntil(tester, target);
    await tester.tap(target);
    await tester.pump();
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('称呼在原对话确认、编辑、撤销，字号 $scale', (tester) async {
      final thread = await repository.agent.generalThread();
      await repository.saveProfile(
        PersonalProfile(
          address: '青禾',
          albumName: '春天',
          readerName: '朋友',
          recordStyle: ReplyStyle.detailed,
        ),
      );
      await repository.agent.answer(
        await repository.agent.send(thread.id, '以后叫我小满吧'),
      );
      await tester.pumpWidget(screen(repository, scale: scale));
      await tapVisible(tester, find.text('核对称呼'));
      await tester.pumpAndSettle();
      expect(find.text('现在叫你「青禾」。'), findsOneWidget);
      await tapVisible(tester, find.text('取消'));
      await tester.pumpAndSettle();
      expect(repository.profile.address, '青禾');
      await tapVisible(tester, find.text('核对称呼'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '冬青');
      await tester.pump();
      await tapVisible(tester, find.text('保存称呼'));
      await pumpUntil(tester, find.text('撤销').hitTestable());
      expect(repository.profile.address, '冬青');
      expect(repository.profile.recordStyle, ReplyStyle.detailed);
      expect(repository.profile.albumName, '春天');
      expect(repository.profile.readerName, '朋友');
      await tapVisible(tester, find.text('撤销'));
      await tester.pumpAndSettle();
      expect(repository.profile.address, '青禾');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('日常对话提议预选详略，取消无效，确认后下次生效', (tester) async {
    final thread = await repository.agent.generalThread();
    final user = await repository.agent.send(thread.id, '以后都详细一点');
    await repository.agent.answer(user);
    final version = repository.profile.revision;
    await tester.pumpWidget(screen(repository));
    for (final save in [false, true]) {
      await tapVisible(tester, find.text('核对偏好'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<RadioGroup<ReplyStyle>>(find.byType(RadioGroup<ReplyStyle>))
            .groupValue,
        ReplyStyle.detailed,
      );
      await tapVisible(tester, find.text(save ? '保存偏好' : '取消'));
      await tester.pumpAndSettle();
      if (!save) expect(repository.profile.revision, version);
    }
    await pumpUntil(tester, find.text('撤销'));
    expect(repository.profile.chatStyle, ReplyStyle.detailed);
    expect(find.text('核对偏好'), findsNothing);
    expect(repository.profile.recordStyle, ReplyStyle.automatic);
  });

  testWidgets('回复反馈取消不写入，确认只改日常，撤销不能覆盖后来的选择', (tester) async {
    await repository.saveProfile(
      PersonalProfile(address: '阿远', recordStyle: ReplyStyle.detailed),
    );
    final revision = repository.profile.revision;
    final reply = await seedReply('测试回复。');
    await tester.pumpWidget(screen(repository));
    Future<void> choose({bool save = true}) async {
      await tapVisible(
        tester,
        find.byKey(ValueKey('agent-reply-style:$reply')),
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('简短'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(save ? '保存偏好' : '取消'));
      await tester.pumpAndSettle();
      if (save) await pumpUntil(tester, find.text('撤销').hitTestable());
    }

    await choose(save: false);
    expect(repository.profile.revision, revision);
    await choose();
    expect(repository.profile.chatStyle, ReplyStyle.concise);
    expect(repository.profile.recordStyle, ReplyStyle.detailed);
    await tapVisible(tester, find.text('撤销'));
    await tester.pumpAndSettle();
    expect(repository.profile.chatStyle, ReplyStyle.automatic);
    await choose();
    await repository.saveProfile(
      repository.profile.copyWith(
        address: '新称呼',
        chatStyle: ReplyStyle.detailed,
      ),
    );
    await tapVisible(tester, find.text('撤销'));
    await tester.pumpAndSettle();
    expect(repository.profile.chatStyle, ReplyStyle.detailed);
    expect(repository.profile.address, '新称呼');
    expect(tester.takeException(), isNull);
  });

  testWidgets('来源撤回后工作台显示失效引用', (tester) async {
    await seedRecord();
    final thread = await repository.agent.generalThread();
    final message = await repository.agent.send(thread.id, '相机');
    await repository.agent.answerLocally(message);

    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('来源：周末 · 回到记录'));
    await tester.tap(find.text('来源：周末 · 回到记录'));
    await pumpUntil(tester, find.byType(RecordDetail));
    await tester.pageBack();
    await tester.pump();

    await repository.save(
      RecordDraft(
        id: 'agent-ui-edit',
        scope: 'agent-ui',
        entryId: 'agent-ui-source',
        kind: DraftKind.edit,
        targetId: 'agent-ui-source',
        baseRevision: 1,
        occurredAt: DateTime(2026, 12, 1),
        title: '周末',
        body: '周末改成去爬山。',
        allowAi: true,
      ),
    );
    final messages = await repository.agent.messages(thread.id);
    expect(messages.last.citations.single.valid, isFalse);
  });

  testWidgets('联系人只在确认后追加到原草稿，不自动发送', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      phoneChannel,
      (call) async => switch (call.method) {
        'status' => {'sms': false, 'notices': false},
        'contact' => {'name': '测试小雨'},
        _ => throw StateError(call.method),
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), '请帮我记住');
    for (final target in [
      find.byTooltip('引用手机资料'),
      find.text('联系人'),
      find.text('取消'),
      find.text('联系人'),
      find.text('放入草稿'),
    ]) {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '请帮我记住\n【联系人摘录】测试小雨',
    );
    final thread = await repository.agent.generalThread();
    expect(await repository.agent.messages(thread.id), isEmpty);
  });

  testWidgets('开启连续朗读只播放完成的新回复，输入即停止', (tester) async {
    final player = _TestReader();
    var sent = 0;
    await seedRecord();
    await tester.pumpWidget(
      screen(
        repository,
        synthesize: (_) async => Uint8List(++sent),
        createReader: () => player,
      ),
    );
    await pumpUntil(tester, find.byType(TextField));
    await tester.tap(find.byTooltip('连续朗读'));
    await tester.pumpAndSettle();
    expect(player.text, isNull);
    await tester.tap(find.text('开启朗读'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '相机');
    await pumpUntil(tester, find.byTooltip('发送'));
    await tester.tap(find.byTooltip('发送'));
    await pumpUntil(tester, find.byTooltip('停止朗读'));
    expect(player.text, contains('相机'));
    expect(sent, 0);
    await tester.enterText(find.byType(TextField), '新的内容');
    await tester.pump();
    expect(player.stopped, isTrue);
  });

  testWidgets('更换服务前离开应用，关闭弹窗并停止本次发送', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final runtime = _ReviewRuntime(repository);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AgentWorkbenchScreen(runtime: runtime),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('agent-offline-status')));
    await tester.enterText(find.byType(TextField), '请帮我找一找');
    await pumpUntil(tester, find.byTooltip('发送'));
    await tester.tap(find.byTooltip('发送'));
    await pumpUntil(tester, find.text('仅这次发送'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('仅这次发送'), findsNothing);
    expect(runtime.approved, isFalse);
    expect(runtime.stopped, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('回复下说明这次的要求，后续设置变化不会改写旧说明', (tester) async {
    final agent = repository.agent;
    final thread = await agent.generalThread();
    await agent.answer(
      await agent.send(thread.id, '这次简单说，为什么会下雨？'),
      overrideProvider: FakeAgentProvider([(content: '水滴落下来。', toolCalls: [])]),
    );
    await repository.saveProfile(
      PersonalProfile(chatStyle: ReplyStyle.detailed),
    );
    await tester.pumpWidget(screen(repository));
    final audit = (await agent.audits()).single;
    final row = find.byKey(ValueKey('agent-audit:${audit.messageId}'));
    await pumpUntil(tester, row);
    await tapVisible(tester, row);
    await pumpUntil(tester, find.textContaining('这次你希望'));
    expect(find.textContaining('简短回答'), findsOneWidget);
    expect(find.textContaining('详细说明'), findsNothing);
  });

  testWidgets('离线模式直接用本地 runtime 回复并保留来源', (tester) async {
    await seedRecord();
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.byKey(const Key('agent-offline-status')));
    expect(find.text('只在本机查找，离线也能用'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '相机');
    await pumpUntil(tester, find.byTooltip('发送'));
    await tester.tap(find.byTooltip('发送'));
    await pumpUntil(tester, find.text('来源：周末 · 回到记录'));
    final audit = (await repository.agent.audits()).single;
    expect(find.textContaining('周末去看海'), findsOneWidget);
    final auditRow = find.byKey(ValueKey('agent-audit:${audit.messageId}'));
    final detail = find.textContaining('没有把问题发给在线对话服务');
    expect(auditRow, findsOneWidget);
    expect(detail, findsNothing);

    await repository.database.update(
      'agent_run_audits',
      {
        'fallback_reason': '主用连接超时 private-marker',
        'failure_reason': 'Exception: token private-marker',
      },
      where: 'id = ?',
      whereArgs: [audit.id],
    );
    await tester.tap(find.byTooltip('刷新对话'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
    await tapVisible(tester, auditRow);
    await pumpUntil(tester, detail);
    expect(find.text('在本机处理'), findsOneWidget);
    for (final raw in [
      'private-marker',
      'local-v1',
      'token',
      '耗时',
      '主用连接超时',
      '工具结果',
      '输入 ${audit.inputChars}',
    ]) {
      expect(find.textContaining(raw), findsNothing);
    }
  });

  testWidgets('回顾点击运行后显示本地数值与来源，取消不产生结果', (tester) async {
    await LifeStore.of(repository).saveSteps(DateTime.now(), 6812);
    Future<String> review(String name) => repository.agent.createTask(
      title: name,
      steps: [name],
      input: {'tool': 'query_life_metrics', 'days': 1},
    );
    final cancelled = await review('待取消回顾');
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('取消'));
    await tester.tap(find.text('取消'));
    // A SQLite transaction and platform configuration read outlive animation
    // settlement. Wait for the refreshed task list, then check persisted state.
    final cancelledRow = find.textContaining('待取消回顾');
    await pumpUntil(tester, cancelledRow, absent: true);
    await tester.pumpAndSettle();
    expect(cancelledRow, findsNothing);
    final task = await repository.agent.task(cancelled);
    expect(task.status, AgentTaskStatus.cancelled);
    expect(task.resultJson, isNull);
    await tester.pumpWidget(const SizedBox());
    await review('今日回顾');
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('运行'));
    await tester.tap(find.text('运行'));
    await pumpUntil(tester, find.text('来源：本机生活记录'));
    expect(find.textContaining('6812 步'), findsOneWidget);
  });

  testWidgets('失败的任务从工作台重试，读回原件后才能成功', (tester) async {
    final id = await repository.agent.createTask(
      title: '找原文',
      steps: ['读原文'],
      input: {'tool': 'get_record', 'id': 'agent-ui-source'},
    );
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('运行'));
    await tester.tap(find.text('运行'));
    await pumpUntil(tester, find.text('重试'));
    expect(find.text('暂停'), findsNothing);
    expect((await repository.agent.task(id)).status, AgentTaskStatus.failed);
    await seedRecord();
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    final result = await repository.agent.task(id);
    expect(result.status, AgentTaskStatus.succeeded);
    expect(result.resultJson, contains('agent-ui-source'));
  });

  testWidgets('工作台从 runtime 读取任务和待确认记忆', (tester) async {
    await seedRecord();
    final thread = await repository.agent.generalThread();
    await repository.agent.createTask(
      title: '整理周末记录',
      steps: ['查找记录', '生成草稿'],
      threadId: thread.id,
    );
    await repository.agent.proposeMemory(
      sourceId: 'agent-ui-source',
      threadId: thread.id,
      text: '本人喜欢周末去看海',
      type: 'preference',
    );

    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.textContaining('1 项任务 · 1 条记忆等你确认'));
    expect(find.textContaining('整理周末记录 · 待执行 · 第 1 步'), findsOneWidget);
    expect(find.textContaining('本人喜欢周末去看海'), findsOneWidget);
    expect(find.text('只在本机查找，离线也能用'), findsOneWidget);

    await tester.tap(find.text('暂停'));
    await pumpUntil(tester, find.textContaining('整理周末记录 · 已暂停'));
    await tester.tap(find.text('恢复'));
    await pumpUntil(tester, find.textContaining('整理周末记录 · 待执行'));
  });

  testWidgets('未完成消息在工作台显示处理中状态', (tester) async {
    final thread = await repository.agent.generalThread();
    final messageId = await repository.agent.send(thread.id, '正在查找');
    await repository.database.update(
      'agent_messages',
      {'status': AgentMessageStatus.processing.name},
      where: 'id = ?',
      whereArgs: [messageId],
    );

    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('正在准备回复'));
    expect(
      find.byKey(ValueKey('agent-message-status:$messageId')),
      findsOneWidget,
    );
  });

  testWidgets('失败消息显示重试并可恢复本地回答', (tester) async {
    await seedRecord();
    final thread = await repository.agent.generalThread();
    final messageId = await repository.agent.send(thread.id, '相机');
    await repository.database.update(
      'agent_messages',
      {'status': AgentMessageStatus.failed.name, 'error': '临时失败'},
      where: 'id = ?',
      whereArgs: [messageId],
    );

    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.byKey(ValueKey('agent-retry:$messageId')));
    expect(find.text('这次没能回复，点「重试」再试一次'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('agent-retry:$messageId')));
    await pumpUntil(tester, find.text('来源：周末 · 回到记录'));
    expect(
      (await repository.agent.messages(thread.id)).last.status,
      AgentMessageStatus.done,
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('核对后直接执行并打开这份结果，重进从原对话找回 $scale', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedRecord();
      final runtime = repository.agent;
      final thread = await runtime.generalThread();
      await runtime.answer(
        await runtime.send(thread.id, '整理相机相关的手札和记忆'),
        overrideProvider: FakeAgentProvider([
          (
            content: null,
            toolCalls: [
              (
                id: 'find-camera',
                name: 'create_task',
                arguments: {
                  'title': '相机笔记',
                  'steps': ['相机手札', '相关记忆'],
                  'stepInputs': [
                    {'tool': 'search_records', 'query': '相机'},
                    {'tool': 'list_active_memories', 'query': '相机'},
                  ],
                },
              ),
            ],
          ),
          (content: '请先核对。', toolCalls: const []),
        ]),
      );
      await tester.pumpWidget(screen(repository, scale: scale));
      await pumpUntil(tester, find.text('确认并开始'));
      expect(find.textContaining('查看已确认的记忆「相机」'), findsOneWidget);
      expect(await runtime.tasks(), isEmpty);
      await tapVisible(tester, find.text('确认并开始'));
      await pumpUntil(tester, find.text('选入手札'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('选入手札'), findsOneWidget);
      final task = (await runtime.tasks()).single;
      expect(task.status, AgentTaskStatus.succeeded);
      expect(
        (await runtime.taskSteps(
          task.id,
        )).every((s) => s.status == AgentTaskStepStatus.succeeded),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(screen(repository, scale: scale));
      await tapVisible(tester, find.text('查看结果'));
      await pumpUntil(tester, find.text('选入手札'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('选入手札'), findsOneWidget);
      expect((await runtime.tasks()).single.id, task.id);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('只保存计划时不执行，已撤回的指定记录不能开始', (tester) async {
    await seedRecord();
    final runtime = repository.agent;
    final thread = await runtime.generalThread();
    for (final id in ['agent-ui-source', 'missing']) {
      await runtime.createToolConfirmation(
        threadId: thread.id,
        toolName: 'create_task',
        operationId: 'prepare-$id',
        arguments: {
          'title': '整理手札',
          'steps': ['看手札'],
          'tool': 'get_record',
          'id': id,
        },
      );
    }
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('只保存计划'));
    expect(find.textContaining('手札「周末」'), findsOneWidget);
    expect(find.textContaining('有资料已无法查看'), findsOneWidget);
    expect(find.text('确认并开始'), findsOneWidget);
    await tapVisible(tester, find.text('只保存计划'));
    await pumpUntil(tester, find.text('已创建任务'));
    final task = (await runtime.tasks()).single;
    expect(task.status, AgentTaskStatus.pending);
    expect((await runtime.taskSteps(task.id)).single.resultJson, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('工作台显示工具确认卡并在确认后创建任务', (tester) async {
    final thread = await repository.agent.generalThread();
    await repository.agent.createToolConfirmation(
      threadId: thread.id,
      toolName: 'create_task',
      arguments: {
        'title': '确认后的任务',
        'tool': 'list_active_memories',
        'steps': ['第一步'],
      },
      operationId: 'ui-confirmation-1',
    );
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('只保存计划'));
    await tapVisible(tester, find.text('只保存计划'));
    await pumpUntil(tester, find.text('已创建任务'));
    expect((await repository.agent.tasks()).single.title, '确认后的任务');

    await tester.tap(find.text('撤销'));
    await pumpUntil(tester, find.text('已撤销'));
    expect(
      (await repository.agent.tasks()).single.status,
      AgentTaskStatus.cancelled,
    );
  });

  testWidgets('身体结果只显示客观数据，相册在缺图时仍显示日期和备注', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await seedReply(
      '这些是近期记录。',
      artifacts: [
        {
          'kind': 'life_metrics',
          'days': 7,
          'totalDietEntries': 3,
          'latest': {
            'bloodPressure': {
              'date': '2026-12-08',
              'systolic': 118,
              'diastolic': 76,
              'label': '高血压诊断，请立即用药',
            },
            'weight': {'date': '2026-12-07', 'weightKg': 62.5},
            'steps': {'date': '2026-12-08', 'steps': 5400},
          },
          'items': [
            {'date': '2026-12-07', 'pulse': 68, 'dietCount': 1},
            {'date': '2026-12-08', 'dietCount': 2},
          ],
        },
        {
          'kind': 'album_photos',
          'items': [
            {
              'mediaPath': path.join(temporary.path, 'missing.png'),
              'capturedDate': '2026-12-06',
              'caption': '已授权的相册备注',
            },
            {'capturedDate': '2026-12-05'},
            {'capturedDate': '2026-12-04'},
          ],
        },
      ],
    );
    await tester.pumpWidget(screen(repository, scale: 2));
    await pumpUntil(tester, find.text('近 7 天的身体记录'));
    expect(find.text('血压 · 118/76 mmHg · 2026-12-08'), findsOneWidget);
    expect(find.text('心率 · 68 次/分 · 2026-12-07'), findsOneWidget);
    expect(find.textContaining('62.5 kg'), findsOneWidget);
    expect(find.textContaining('5400 步'), findsOneWidget);
    expect(find.text('记录饮食 2 天 · 3 条'), findsOneWidget);
    expect(find.textContaining(RegExp('诊断|告警|用药')), findsNothing);
    final album = find.text('相册照片');
    await tester.ensureVisible(album);
    await pumpUntil(tester, find.text('已授权的相册备注'));
    expect(find.text('2026-12-06'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(find.byIcon(Icons.image_not_supported_outlined), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('音乐随感显示工具返回的歌曲信息并可打开对应记录', (tester) async {
    await seedRecord(
      song: const SongSnapshot(
        id: 's2-song',
        title: '回声',
        artist: '示例歌手',
        positionMs: 68321,
      ),
    );
    final result = await repository.agent.searchMusicNotes(query: '回声');
    await seedReply(
      '找到一条随感。',
      artifacts: [
        {'kind': 'music_notes', 'items': result.items},
      ],
    );
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('回声'));
    expect(find.text('示例歌手 · 01:08 · 2026-12-01'), findsOneWidget);
    expect(find.text('周末去看海，记得带相机。'), findsOneWidget);
    await tapVisible(tester, find.text('回声'));
    await pumpUntil(tester, find.byType(RecordDetail));
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      'agent-ui-source',
    );
  });

  for (final (tool, args, title, question)
      in <(String, Map<String, Object?>, String, String)>[
        (
          'draft_growth_fragment',
          {'title': '随记题目', 'body': '随记正文'},
          '随记题目',
          '要先把「随记题目」保存为随记草稿吗？',
        ),
        (
          'propose_weekly_review',
          {'days': 7, 'title': '回顾题目'},
          '回顾题目',
          '要把这份近 7 天的回顾存为草稿吗？',
        ),
      ]) {
    testWidgets('$tool 的预览只确认一次，可撤销未转正的草稿', (tester) async {
      final thread = await repository.agent.generalThread();
      final result = await repository.agent.toolRegistry.execute(
        name: tool,
        arguments: args,
        threadId: thread.id,
        operationId: 'ui-$tool',
      );
      final artifact = result.artifact!;
      await seedReply('先看看这份草稿。', artifacts: [artifact]);
      await tester.pumpWidget(screen(repository));
      await pumpUntil(tester, find.text(question));
      expect(find.text(title), findsOneWidget);
      expect(find.text(artifact['body'] as String), findsOneWidget);
      if (tool == 'propose_weekly_review') {
        expect(
          find.textContaining('手札 0 条 · 音乐随感 0 条 · 生活记录 0 天'),
          findsOneWidget,
        );
      }
      final confirm = find.text('确认执行');
      expect(confirm, findsOneWidget);
      expect(await repository.listDrafts(), isEmpty);
      await tapVisible(tester, confirm);
      await pumpUntil(tester, find.text('已存为草稿'));
      final draft = (await repository.listDrafts()).single;
      expect(draft.title, title);
      expect(draft.body, artifact['body']);
      await tapVisible(tester, find.text('撤销'));
      await pumpUntil(tester, find.text('已撤销'));
      expect(await repository.listDrafts(), isEmpty);
      expect(
        (await repository.agent.toolConfirmations()).single.status,
        'reverted',
      );
    });
  }

  testWidgets('转正式保存的草稿再打开时没有撤销入口', (tester) async {
    final thread = await repository.agent.generalThread();
    final id = await repository.agent.createToolConfirmation(
      threadId: thread.id,
      toolName: 'draft_growth_fragment',
      arguments: {'title': '转正的随记', 'body': '记录正文'},
      operationId: 'ui-promote',
    );
    await repository.agent.confirmTool(id);
    final draft = (await repository.listDrafts()).single;
    final entry = await repository.save(draft);
    expect(await repository.listDrafts(), isEmpty);
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('已存为草稿'));
    expect(find.text('撤销'), findsNothing);
    expect((await repository.get(entry.id)).title, '转正的随记');
  });

  testWidgets('朗读按条播放，可停止、重听，切换回复或开始发言即打断', (tester) async {
    final first = await seedReply('第一条完整回复。', online: true);
    final second = await seedReply('第二条完整回复。', online: true);
    final players = <_FakeVoicePlayer>[];
    final spoken = <String>[];
    await tester.pumpWidget(
      screen(
        repository,
        synthesize: (text) async {
          spoken.add(text);
          return Uint8List.fromList([42]);
        },
        createPlayer: () {
          final player = _FakeVoicePlayer();
          players.add(player);
          return player;
        },
      ),
    );
    final firstButton = find.byKey(ValueKey('agent-read:$first'));
    final secondButton = find.byKey(ValueKey('agent-read:$second'));
    await tapVisible(tester, firstButton);
    expect(tester.getSize(firstButton).height, greaterThanOrEqualTo(48));
    expect(
      find.descendant(of: firstButton, matching: find.byTooltip('停止朗读')),
      findsOneWidget,
    );
    expect(players.single.bytes, [42]);
    await tapVisible(tester, firstButton);
    expect(players.single.stopped, isTrue);
    expect(
      find.descendant(of: firstButton, matching: find.byTooltip('朗读这条回复')),
      findsOneWidget,
    );
    await tapVisible(tester, firstButton);
    expect(players, hasLength(2));
    await tapVisible(tester, secondButton);
    expect(players[1].stopped, isTrue);
    expect(players[2].stopped, isFalse);
    expect(spoken, ['第一条完整回复。', '第一条完整回复。', '第二条完整回复。']);
    await tester.enterText(find.byType(TextField), '新的发言');
    await tester.pump();
    expect(players.last.stopped, isTrue);
    expect(find.byTooltip('停止朗读'), findsNothing);
    expect(find.text('第二条完整回复。'), findsOneWidget);
  });

  testWidgets('在线朗读失败后点用手机重读，不再发送文字', (tester) async {
    final reader = _TestReader();
    var sent = 0;
    final id = await seedReply('保留完整的回复。', online: true);
    await tester.pumpWidget(
      screen(
        repository,
        synthesize: (_) async {
          sent++;
          throw const VoiceFailure('示例错误');
        },
        createReader: () => reader,
      ),
    );
    await tapVisible(tester, find.byKey(ValueKey('agent-read:$id')));
    await tapVisible(tester, find.text('用手机重读'));
    await pumpUntil(tester, find.byTooltip('停止朗读'));
    expect(reader.text, '保留完整的回复。');
    expect(sent, 1);
    await tapVisible(tester, find.byTooltip('停止朗读'));
    expect(reader.stopped, isTrue);
    expect(find.text('示例错误'), findsNothing);
  });

  testWidgets('打断合成后迟到的音频不播放，失败时仍保留完整原文', (tester) async {
    const reply = '回复内容完整保留，可以直接阅读。\n这是第二段。';
    final id = await seedReply(reply, online: true);
    final delayed = Completer<Uint8List>();
    var calls = 0;
    var players = 0;
    await tester.pumpWidget(
      screen(
        repository,
        synthesize: (_) async {
          switch (++calls) {
            case 1:
              return delayed.future;
            case 2:
              throw const VoiceNotConfigured();
            default:
              throw const VoiceFailure('合成测试失败');
          }
        },
        createPlayer: () {
          players++;
          return _FakeVoicePlayer();
        },
      ),
    );
    final button = find.byKey(ValueKey('agent-read:$id'));
    await tapVisible(tester, button);
    await tapVisible(tester, button);
    delayed.complete(Uint8List.fromList([1, 2, 3]));
    await tester.pump();
    expect(players, 0);
    await tapVisible(tester, button);
    expect(find.text('手机暂时无法离线朗读，可以先看文字。'), findsOneWidget);
    await tapVisible(tester, button);
    expect(find.text('这次没能朗读，稍后可以再试。'), findsOneWidget);
    expect(find.text(reply), findsOneWidget);
    expect(find.byTooltip('朗读这条回复'), findsOneWidget);
    expect(players, 0);
  });
}

class _TestReader implements AgentLocalReader {
  String? text;
  bool stopped = false;
  final _ended = Completer<void>();
  @override
  Future<void> read(String value) {
    text = value;
    return _ended.future;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    if (!_ended.isCompleted) _ended.complete();
  }
}

class _FakeVoicePlayer implements AgentVoicePlayer {
  final _ended = Completer<void>();
  Uint8List? bytes;
  bool stopped = false;

  @override
  Future<void> play(Uint8List bytes) {
    this.bytes = bytes;
    return _ended.future;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    _ended.complete();
  }
}
