import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

Future<void> taskBackupRestoreWalk({
  required Directory root,
  required DatabaseFactory factory,
}) async {
  final temporary = await root.createTemp('task-backup-');
  addTearDown(() => temporary.delete(recursive: true));
  Future<RecordRepository> open(String install) async {
    final directory = await Directory(
      path.join(temporary.path, install),
    ).create();
    final repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: factory,
    );
    addTearDown(repository.close);
    return repository;
  }

  final original = await open('original');
  final restored = await open('restored');
  const sourceId = 'synthetic-canal-note';
  const originalText = '运河边的观鸟台重新开放了。';
  const memoryText = '去观鸟台时带上望远镜。';
  const deliveredTitle = '整理观鸟观察';
  const draftTitle = '记下观鸟准备';
  const activeTitle = '整理运河手札和记忆';
  final imageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgKN/9HwAD3wIyrLibegAAAABJRU5ErkJggg==',
  );
  final originals = await original.attachments.originalsDirectory.create();
  final image = await File(
    path.join(originals.path, 'synthetic.png'),
  ).writeAsBytes(imageBytes, flush: true);
  final attachment = await original.attachments.registerCopied(
    id: 'synthetic-attachment',
    filePath: image.path,
    kind: AttachmentKind.image,
    mime: 'image/png',
    displayName: '合成原件',
    width: 1,
    height: 1,
    durationMs: 0,
  );
  final source = await original.save(
    RecordDraft(
      id: 'original-operations-id',
      scope: 'synthetic-archive',
      entryId: sourceId,
      kind: DraftKind.create,
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime(2026, 12, 10),
      title: '运河观察',
      body: originalText,
      allowAi: true,
      attachmentIds: [attachment.id],
    ),
  );
  final memoryStore = CompanionMemoryStore(original.database);
  await memoryStore.confirm(
    await CompanionMemoryStore.sourceOn(original.database, source.id),
    memoryText,
  );
  final memory = (await memoryStore.list(forModel: true)).single;
  const recordInput = {'tool': 'get_record', 'id': sourceId};
  const memoryInput = {'tool': 'list_active_memories', 'query': '观鸟台'};
  final runtime = AgentRuntime(
    original,
    provider: FakeAgentProvider([
      (
        content: null,
        toolCalls: [
          for (final (id, title, steps, inputs) in const [
            ('deliver', deliveredTitle, ['读原手札'], [recordInput]),
            ('draft', draftTitle, ['看准备记忆'], [memoryInput]),
            (
              'active',
              activeTitle,
              ['读原手札', '核对记忆'],
              [recordInput, memoryInput],
            ),
          ])
            (
              id: id,
              name: 'create_task',
              arguments: {'title': title, 'steps': steps, 'stepInputs': inputs},
            ),
        ],
      ),
      (content: '请确认整理计划。', toolCalls: const []),
      for (var i = 0; i < 3; i++) (content: '已保存整理计划。', toolCalls: const []),
    ]),
  );
  final thread = await runtime.generalThread();
  final request = await runtime.send(thread.id, '整理运河的手札和观鸟准备。');
  await runtime.answer(request);
  expect(await runtime.tasks(), isEmpty);
  final pending = await runtime.toolConfirmations(pendingOnly: true);
  expect(pending, hasLength(3));
  for (final item in pending) {
    await runtime.confirmTool(item.id);
  }
  final receipts = {
    for (final item in await runtime.toolConfirmations())
      item.taskTitle!: item.resultId!,
  };
  final deliveredId = receipts[deliveredTitle]!;
  final draftId = receipts[draftTitle]!;
  final activeId = receipts[activeTitle]!;
  final runner = AgentTaskRunner(runtime);
  Future<TaskJournalReceipt> makeJournal(String id) async {
    expect((await runner.run(id)).status, AgentTaskStatus.succeeded);
    return TaskJournal(
      runner,
      thread.id,
      id,
    ).createDraft(TaskJournal.excerpts(await runner.review(thread.id, id)));
  }

  final submittedDraft = (await makeJournal(deliveredId)).draft!;
  final submitted = await original.save(submittedDraft);
  final unsaved = (await makeJournal(draftId)).draft!;
  expect(unsaved.body, contains(memoryText));
  final edited = unsaved.withContent(
    title: unsaved.title,
    body: '${unsaved.body}\n带上纸质地图。',
    forXiaotong: false,
    allowAi: false,
    occurredAt: unsaved.occurredAt,
  );
  await original.saveDraft(edited);
  final first = (await runner.progress(thread.id, activeId))!.next!;
  expect(
    (await runner.run(activeId, onlyStep: first)).status,
    AgentTaskStatus.pending,
  );
  final interrupted = (await runtime.claimNextStep(activeId))!;
  final before = await runtime.taskSteps(activeId);
  expect(before.map((step) => step.status), [
    AgentTaskStepStatus.succeeded,
    AgentTaskStepStatus.running,
  ]);
  expect(interrupted.id, before.last.id);

  final archive = File(path.join(temporary.path, 'task-backup.zip'));
  final exported = await LocalBackupStore(
    original,
  ).exportTo(archive, includeHistory: true, includeMemories: true);
  expect(await restored.agent.tasks(), isEmpty);
  final backup = LocalBackupStore(restored);
  expect((await backup.reviewImport(archive)).alreadyRestored, isFalse);
  expect(await restored.listDrafts(), isEmpty);
  expect(await restored.agent.tasks(), isEmpty);
  expect(await restored.attachments.forEntry(sourceId), isEmpty);
  final imported = await backup.importFrom(archive);
  expect(imported.backupId, exported.backupId);
  expect(imported.skipped, isFalse);
  expect((await backup.importFrom(archive)).skipped, isTrue);

  final agent = restored.agent;
  final restoredRunner = AgentTaskRunner(agent);
  expect((await agent.generalThread()).id, thread.id);
  expect((await agent.messages(thread.id)).map((m) => m.id), contains(request));
  expect({
    for (final item in await agent.toolConfirmations())
      item.taskTitle: item.resultId,
  }, receipts);
  expect((await runtime.task(activeId)).status, AgentTaskStatus.running);
  expect((await agent.task(activeId)).status, AgentTaskStatus.pending);
  final recovered = await agent.taskSteps(activeId);
  expect(recovered.first, before.first);
  expect(recovered.last.id, interrupted.id);
  expect(recovered.last.operationId, interrupted.operationId);
  expect(recovered.last.inputJson, interrupted.inputJson);
  expect(recovered.last.status, AgentTaskStepStatus.pending);
  final continuation = (await restoredRunner.progress(
    thread.id,
    activeId,
  ))!.next!;
  expect(continuation.id, interrupted.id);
  expect(
    (await restoredRunner.run(activeId, onlyStep: continuation)).status,
    AgentTaskStatus.succeeded,
  );
  final ready = await agent.taskSteps(activeId);
  expect(ready.first, before.first);
  final parts = TaskJournal.excerpts(
    await restoredRunner.review(thread.id, activeId),
  );
  expect(parts.map((part) => part.id), [sourceId, memory.id]);
  expect(parts.map((part) => part.text), [originalText, memoryText]);

  final delivered = TaskJournal(restoredRunner, thread.id, deliveredId);
  expect((await delivered.receipt()).entryId, submitted.id);
  final replay = await delivered.createDraft(
    TaskJournal.excerpts(await restoredRunner.review(thread.id, deliveredId)),
  );
  expect(replay, (entryId: submitted.id, draft: null));
  expect((await restored.get(submitted.id)).body, submitted.body);
  expect(
    await restored.save(submittedDraft).then((entry) => entry.id),
    submitted.id,
  );
  final savedOperation = await restored.database.query(
    'operations',
    where: 'id = ?',
    whereArgs: [submittedDraft.id],
  );
  expect(savedOperation.single['entry_id'], submitted.id);
  expect((await restored.get(sourceId)).body, originalText);
  final restoredAttachment = (await restored.attachments.forEntry(
    sourceId,
  )).single;
  expect(restoredAttachment.id, attachment.id);
  expect(restoredAttachment.sha256, attachment.sha256);
  final copy = File(restoredAttachment.path);
  final restoredOriginals = await restored.attachments.originalsDirectory
      .resolveSymbolicLinks();
  final copiedPath = await copy.resolveSymbolicLinks();
  expect(path.isWithin(restoredOriginals, copiedPath), isTrue);
  expect(copiedPath, isNot(attachment.path));
  expect(await copy.readAsBytes(), imageBytes);

  final draftJournal = TaskJournal(restoredRunner, thread.id, draftId);
  final resumedDraft = (await draftJournal.receipt()).draft!;
  expect(resumedDraft.id, edited.id);
  expect(resumedDraft.entryId, edited.entryId);
  expect(resumedDraft.body, edited.body);
  final saved = await restored.save(resumedDraft);
  expect((await draftJournal.receipt()).entryId, saved.id);
  expect((await restored.save(resumedDraft)).id, saved.id);
  expect(await restored.listDrafts(), isEmpty);
  expect(
    (await restored.database.query(
      'entries',
      columns: ['id'],
    )).map((row) => row['id']),
    unorderedEquals([sourceId, submitted.id, saved.id]),
  );
  expect(await agent.tasks(), hasLength(3));
  expect(
    (await restoredRunner.completedLookups(
      thread.id,
    )).map((lookup) => lookup.id),
    unorderedEquals([activeId, deliveredId, draftId]),
  );
  expect((await original.listDrafts()).single.body, edited.body);
}
