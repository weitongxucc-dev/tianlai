import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';
import 'task_journal.dart';
import 'task_loop.dart';

/// One local copy per checked answer. Keeping it separate from the task's
/// excerpt draft preserves any edits made in the ordinary journal workflow.
final class TaskLoopJournal {
  TaskLoopJournal(this.session, this.result, this.title);

  final TaskLoop session;
  final TaskLoopResult result;
  final String title;

  late final String _id = const Uuid().v5(
    Namespace.url.value,
    jsonEncode([
      'tianlai:checked-answer',
      session.threadId,
      session.taskId,
      title,
      result.text,
      for (final c in result.citations) [c.step, c.quote],
    ]),
  );
  String get _scope => 'task-answer:$_id';

  Future<TaskJournalReceipt> _receipt(DatabaseExecutor db) async {
    final saved = await db.query(
      'operations',
      columns: ['entry_id'],
      where: 'id = ?',
      whereArgs: [_id],
    );
    if (saved.isNotEmpty) {
      return (entryId: saved.single['entry_id'] as String, draft: null);
    }
    final rows = await db.query(
      'drafts',
      columns: ['payload'],
      where: 'scope = ? AND id = ?',
      whereArgs: [_scope, _id],
    );
    return (
      entryId: null,
      draft: rows.isEmpty
          ? null
          : RecordDraft.fromJson(
              jsonDecode(rows.single['payload'] as String)
                  as Map<String, dynamic>,
            ),
    );
  }

  Future<TaskJournalReceipt> preview() async {
    await session.verifyDelivery(result);
    return session.runtime.database.transaction(_receipt);
  }

  Future<TaskJournalReceipt> confirm({
    required bool Function() isCurrent,
  }) async {
    final db = session.runtime.database;
    // Detect a concurrent write between re-reading the authorized sources and
    // claiming the draft on this archive's SQLite connection.
    Future<int> writes(DatabaseExecutor db) async =>
        Sqflite.firstIntValue(await db.rawQuery('SELECT total_changes()'))!;
    final before = await writes(db);
    await session.verifyDelivery(result);
    return db.transaction((txn) async {
      final existing = await _receipt(txn);
      if (existing.entryId != null || existing.draft != null) return existing;
      if (await writes(txn) != before || !isCurrent()) {
        throw const RecordConflict('资料有变化，请回到对话重新核对。');
      }
      final draft = RecordDraft(
        id: _id,
        scope: _scope,
        entryId: const Uuid().v4(),
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        title: title.trim(),
        occurredAt: DateTime.now(),
        allowAi: false,
        forXiaotong: false,
        body: [
          result.text.trim(),
          '参考原文',
          for (final c in result.citations) '第 ${c.step} 步\n${c.quote}',
        ].join('\n\n'),
      );
      await txn.insert('drafts', {
        'id': draft.id,
        'scope': draft.scope,
        'payload': jsonEncode(draft.toJson()),
      });
      return (draft: draft, entryId: null);
    });
  }
}
