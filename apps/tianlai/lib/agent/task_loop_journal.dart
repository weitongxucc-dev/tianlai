import 'dart:convert';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';
import 'agent_contract.dart';
import 'loop_evidence.dart';
import 'task_journal.dart';
import 'task_loop.dart';

typedef JournalReference = ({String label, String quote});

/// One local copy per checked answer. Keeping it separate from the task's
/// excerpt draft preserves any edits made in the ordinary journal workflow.
final class TaskLoopJournal {
  TaskLoopJournal(this.session, this.result, this.title, {this.question});

  final TaskLoop session;
  final TaskLoopResult result;
  // Keep the original goal in the operation key so previous drafts reopen.
  final String title;
  final String? question;

  String get draftTitle {
    const limit = 28;
    final line = title.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (line.characters.length <= limit) return line;
    final first = title
        .trim()
        .split(RegExp(r'(?<=[。！？!?])|[\r\n]'))
        .first
        .trim();
    if (first.characters.length <= limit) return first;
    return '${first.characters.take(limit - 1).toString().trimRight()}…';
  }

  /// Resolve the current plan, including any approved replacement steps.
  /// Only the verified quote supplies a date, never the goal or search day.
  static Future<List<JournalReference>> references(
    TaskLoop session,
    TaskLoopResult result,
  ) async {
    final sources = await _labelQuotes(session, result);
    // Reading the plan is asynchronous. A checked answer can become stale
    // before its excerpts are displayed, just as it can before saving.
    if (result.stop == LoopStop.answered) await session.verifyDelivery(result);
    return sources;
  }

  static Future<List<JournalReference>> _labelQuotes(
    TaskLoop session,
    TaskLoopResult result,
  ) async {
    if (result.citations.isEmpty) return const [];
    final steps = await session.runtime.taskSteps(session.taskId);
    final tools = <int, Object?>{
      for (final step in steps)
        if (step.status == AgentTaskStepStatus.succeeded &&
            step.inputJson != null)
          step.position + 1: jsonDecode(step.inputJson!)['tool'],
    };
    final references = <JournalReference>[];
    for (final (index, c) in result.citations.indexed) {
      final context = LoopEvidence.citationContext(tools[c.step], c.quote);
      if (context == null) {
        throw const RecordConflict('资料来源有变化，请回到对话重新核对。');
      }
      // A dated quote already includes its exact date and its meaning.
      final label = [
        '〔${index + 1}〕${context['source']}',
        if (context['sourceDay'] == null) '未注明日期',
      ].join(' · ');
      references.add((label: label, quote: c.quote));
    }
    return references;
  }

  late final String _answerId = const Uuid().v5(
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
  late final String _id =
      '${TaskJournal.checkedPrefix(session.threadId, session.taskId)}$_answerId';
  String get _scope => 'task-answer:$_answerId';

  Future<TaskJournalReceipt> _receipt(DatabaseExecutor db) async {
    final saved = await db.query(
      'operations',
      columns: ['entry_id'],
      where: 'id IN (?, ?)',
      whereArgs: [_id, _answerId],
    );
    if (saved.isNotEmpty) {
      return (entryId: saved.single['entry_id'] as String, draft: null);
    }
    final rows = await db.query(
      'drafts',
      columns: ['payload'],
      where: 'scope = ? AND id IN (?, ?)',
      whereArgs: [_scope, _id, _answerId],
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
    final sources = await _labelQuotes(session, result);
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
        title: draftTitle,
        occurredAt: DateTime.now(),
        allowAi: false,
        forXiaotong: false,
        body: [
          '问题\n${(question ?? title).trim()}',
          '核对结果\n${result.text.trim()}',
          '参考原文',
          for (final source in sources) '${source.label}\n${source.quote}',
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
