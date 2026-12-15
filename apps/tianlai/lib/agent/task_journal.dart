import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../companion/companion_memory.dart';
import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_runtime.dart';
import 'agent_task_runner.dart';

typedef JournalExcerpt = ({
  String id,
  int revision,
  int? parentRevision,
  bool memory,
  String heading,
  String text,
});

typedef TaskJournalReceipt = ({String? entryId, RecordDraft? draft});

/// A completed lookup can have one user-owned journal copy. Its operation
/// survives draft recovery, editing the saved entry and restarting the app.
class TaskJournal {
  const TaskJournal(this.runner, this.threadId, this.taskId);
  final AgentTaskRunner runner;
  final String threadId, taskId;
  AgentRuntime get _runtime => runner.runtime;
  String get _scope => 'task-journal:$taskId';
  String get _operation =>
      const Uuid().v5(Namespace.url.value, 'tianlai:$_scope');

  static List<JournalExcerpt> excerpts(List<LookupSection> sections) {
    final values = <JournalExcerpt>{};
    for (final section in sections) {
      for (final source in section.sources) {
        if (source.body.trim().isEmpty) continue;
        values.add((
          id: source.id,
          revision: source.revision,
          parentRevision: source.parentRevision,
          memory: false,
          heading: source.title.trim().isEmpty ? '手札' : source.title.trim(),
          text: source.body,
        ));
      }
      if (section.data?['memories'] case final List items) {
        for (final item in items) {
          if (item case {
            'id': String id,
            'revision': int revision,
            'text': String text,
          }) {
            values.add((
              id: id,
              revision: revision,
              parentRevision: null,
              memory: true,
              heading: '已确认的记忆',
              text: text,
            ));
          }
        }
      }
    }
    return values.toList(growable: false);
  }

  Future<String> _checkTask(DatabaseExecutor db) async {
    await AgentRuntime.checkTaskScope(db, threadId);
    final rows = await db.query(
      'agent_tasks',
      columns: ['title'],
      where:
          'id = ? AND thread_id = ? AND status = ? AND result_json IS NOT NULL',
      whereArgs: [taskId, threadId, AgentTaskStatus.succeeded.storageName],
    );
    if (rows.isEmpty) throw const RecordConflict('请回到原对话，重新查看整理结果。');
    return rows.single['title'] as String;
  }

  Future<TaskJournalReceipt> _receipt(DatabaseExecutor db) async {
    final saved = await db.query(
      'operations',
      columns: ['entry_id'],
      where: 'id = ?',
      whereArgs: [_operation],
    );
    if (saved.isNotEmpty) {
      return (entryId: saved.single['entry_id'] as String, draft: null);
    }
    final drafts = await db.query(
      'drafts',
      columns: ['payload'],
      where: 'scope = ? AND id = ?',
      whereArgs: [_scope, _operation],
    );
    return (
      entryId: null,
      draft: drafts.isEmpty
          ? null
          : RecordDraft.fromJson(
              jsonDecode(drafts.single['payload'] as String)
                  as Map<String, dynamic>,
            ),
    );
  }

  Future<TaskJournalReceipt> receipt() =>
      _runtime.database.transaction((txn) async {
        await _checkTask(txn);
        return _receipt(txn);
      });

  Future<TaskJournalReceipt> createDraft(
    Iterable<JournalExcerpt> selection,
  ) async {
    final chosen = selection.toSet();
    if (chosen.isEmpty) throw const RecordConflict('请先选一段文字。');
    final existing = await receipt();
    if (existing.entryId != null || existing.draft != null) return existing;
    final current = excerpts(await runner.review(threadId, taskId)).toSet();
    const changed = RecordConflict('选中的内容已更改或不再可用，请重新选择。');
    if (!current.containsAll(chosen)) throw changed;
    return _runtime.database.transaction((txn) async {
      final title = await _checkTask(txn);
      final found = await _receipt(txn);
      if (found.entryId != null || found.draft != null) return found;
      for (final part in chosen) {
        if (part.memory) {
          if (!await CompanionMemoryStore.isCurrentOn(
            txn,
            part.id,
            part.revision,
          )) {
            throw changed;
          }
        } else {
          final source = await CompanionMemoryStore.sourceOn(txn, part.id);
          if (source.revision != part.revision ||
              source.parentRevision != part.parentRevision) {
            throw changed;
          }
        }
      }
      final draft = RecordDraft(
        id: _operation,
        scope: _scope,
        entryId: const Uuid().v4(),
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        title: title,
        body: chosen.map((p) => '${p.heading}\n${p.text}').join('\n\n'),
        forXiaotong: false,
        allowAi: false,
      );
      await txn.insert('drafts', {
        'id': draft.id,
        'scope': draft.scope,
        'payload': jsonEncode(draft.toJson()),
      });
      return (entryId: null, draft: draft);
    });
  }
}
