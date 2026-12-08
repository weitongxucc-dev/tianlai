import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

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

  Future<void> seedRecord({String body = '周末去看海，记得带相机。'}) => repository.save(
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
      allowAi: true,
    ),
  );

  Widget screen(RecordRepository value) => MaterialApp(
    theme: buildTheme(),
    home: AgentWorkbenchScreen(runtime: value.agent),
  );

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 12; attempt++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (finder.evaluate().isNotEmpty) return;
    }
    expect(finder, findsWidgets);
  }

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

  testWidgets('离线模式直接用本地 runtime 回复并保留来源', (tester) async {
    await seedRecord();
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.byKey(const Key('agent-offline-status')));
    expect(find.text('本地模式 · 离线可用'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '相机');
    await pumpUntil(tester, find.byTooltip('发送'));
    await tester.tap(find.byTooltip('发送'));
    await pumpUntil(tester, find.text('来源：周末 · 回到记录'));
    expect(await repository.agent.audits(), isNotEmpty);
    expect(find.textContaining('周末去看海'), findsOneWidget);
    expect(find.textContaining('审计：已完成'), findsOneWidget);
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
    await pumpUntil(tester, find.textContaining('会话已恢复 · 任务 1 · 待确认记忆 1'));
    expect(find.textContaining('整理周末记录 · 待执行 · 第 1 步'), findsOneWidget);
    expect(find.textContaining('本人喜欢周末去看海'), findsOneWidget);
    expect(find.text('本地模式 · 离线可用'), findsOneWidget);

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
    await pumpUntil(tester, find.text('正在查找本地资料'));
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
    expect(find.text('处理失败，可重新发送'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('agent-retry:$messageId')));
    await pumpUntil(tester, find.text('来源：周末 · 回到记录'));
    expect(
      (await repository.agent.messages(thread.id)).last.status,
      AgentMessageStatus.done,
    );
  });

  testWidgets('工作台显示工具确认卡并在确认后创建任务', (tester) async {
    final thread = await repository.agent.generalThread();
    await repository.agent.createToolConfirmation(
      threadId: thread.id,
      toolName: 'create_task',
      arguments: {
        'title': '确认后的任务',
        'steps': ['第一步'],
      },
      operationId: 'ui-confirmation-1',
    );
    await tester.pumpWidget(screen(repository));
    await pumpUntil(tester, find.text('要创建「确认后的任务」这个任务吗？'));
    expect(find.text('确认执行'), findsOneWidget);
    await tester.tap(find.text('确认执行'));
    await pumpUntil(tester, find.text('已创建任务'));
    expect((await repository.agent.tasks()).single.title, '确认后的任务');

    await tester.tap(find.text('撤销'));
    await pumpUntil(tester, find.text('已撤销'));
    expect(
      (await repository.agent.tasks()).single.status,
      AgentTaskStatus.cancelled,
    );
  });
}
