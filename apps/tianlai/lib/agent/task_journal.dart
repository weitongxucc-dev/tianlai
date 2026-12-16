import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../companion/companion_memory.dart';
import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_runtime.dart';
import 'agent_task_runner.dart';

typedef JournalExcerpt = ({
  String id,
  String sourceId,
  int revision,
  int? parentRevision,
  bool memory,
  String heading,
  String text,
});

typedef TaskJournalReceipt = ({String? entryId, RecordDraft? draft});
typedef CheckedJournal = ({
  String id,
  String title,
  TaskJournalReceipt receipt,
});
typedef JournalAction = ({String original, String title});
typedef SavedJournalAction = ({
  String id,
  String title,
  AgentTaskStatus status,
});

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
  // The answer itself is transient. A task-specific prefix lets the result
  // sheet find its copies in the existing draft and operation indexes.
  static String checkedPrefix(String threadId, String taskId) =>
      'task-answer:${const Uuid().v5(Namespace.url.value, jsonEncode([threadId, taskId]))}:';

  Future<List<CheckedJournal>> checkedCopies() =>
      _runtime.database.transaction((txn) async {
        await _checkTask(txn);
        final pattern = '${checkedPrefix(threadId, taskId)}*';
        final saved = await txn.rawQuery(
          '''SELECT o.id, o.entry_id, e.title FROM operations o
             JOIN entries e ON e.id = o.entry_id
             WHERE o.id GLOB ? ORDER BY o.rowid DESC''',
          [pattern],
        );
        final drafts = await txn.query(
          'drafts',
          columns: ['id', 'payload'],
          where: 'id GLOB ?',
          whereArgs: [pattern],
          orderBy: 'rowid DESC',
        );
        final copies = <CheckedJournal>[];
        for (final row in drafts) {
          final draft = RecordDraft.fromJson(
            jsonDecode(row['payload'] as String) as Map<String, dynamic>,
          );
          if (draft.id != row['id'] || draft.kind != DraftKind.create) {
            throw const RecordConflict('草稿有变化，请重新查看。');
          }
          copies.add((
            id: draft.id,
            title: draft.title,
            receipt: (entryId: null, draft: draft),
          ));
        }
        for (final row in saved) {
          copies.add((
            id: row['id'] as String,
            title: row['title'] as String,
            receipt: (entryId: row['entry_id'] as String, draft: null),
          ));
        }
        return copies;
      });

  static String _digest(String text) =>
      sha256.convert(utf8.encode(text)).toString().substring(0, 32);
  String get _actionPrefix =>
      'follow-up:${_digest('journal:$threadId:$taskId')}';
  String actionId(String original) =>
      '$_actionPrefix${_digest(original.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase())}';

  static final _actionLine = RegExp(
    r'^\s*(?:(?:[-•]\s*)?(?:待办|下一步|行动项)[：:]\s*|[-*]\s+\[\s\]\s+)(.+)$',
  );

  static List<JournalAction> suggestedActions(Iterable<JournalExcerpt> parts) {
    final values = <String>{};
    for (final part in parts) {
      for (final line in const LineSplitter().convert(part.text)) {
        final text = _actionLine.firstMatch(line)?[1]?.trim();
        if (text != null &&
            text.isNotEmpty &&
            text.length <= 80 &&
            !RegExp(r'^(?:已完成|取消|不用|无需|不要|如果|是否)|[？?]$').hasMatch(text)) {
          values.add(text);
        }
      }
    }
    return [for (final title in values) (original: title, title: title)];
  }

  static String extractSummary(Iterable<JournalExcerpt> parts) {
    final excerpts = <String>{};
    for (final group in TaskJournal.group(parts)) {
      for (final line in const LineSplitter().convert(group.first.text)) {
        final text = line.trim();
        if (text.isEmpty || _actionLine.hasMatch(text)) continue;
        final end = text.indexOf(RegExp(r'[。！？]'));
        excerpts.add(end < 0 ? text : text.substring(0, end + 1));
        break;
      }
      if (excerpts.length == 4) break;
    }
    return [for (final text in excerpts) '• $text'].join('\n');
  }

  Future<List<SavedJournalAction>> savedActions() =>
      _savedActions(_runtime.database);

  Future<List<SavedJournalAction>> _savedActions(DatabaseExecutor db) async {
    final rows = await db.query(
      'agent_tasks',
      columns: ['id', 'title', 'status'],
      where: 'thread_id = ? AND id LIKE ?',
      whereArgs: [threadId, '$_actionPrefix%'],
      orderBy: 'created_at, id',
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          title: row['title'] as String,
          status: AgentTaskStatus.parse(row['status'] as String),
        ),
    ];
  }

  Future<int> saveActions(
    List<JournalExcerpt> selection,
    List<JournalAction> actions,
  ) async {
    if (selection.isEmpty ||
        actions.isEmpty ||
        actions.any(
          (a) => a.title.trim().isEmpty || a.title.trim().length > 80,
        )) {
      throw const RecordConflict('请核对所选事项的标题。');
    }
    final current = excerpts(await runner.review(threadId, taskId)).toSet();
    if (!current.containsAll(selection)) throw _changed;
    final existing = {for (final action in await savedActions()) action.id};
    var added = 0;
    try {
      for (final action in actions) {
        final id = actionId(action.original);
        if (existing.contains(id)) continue;
        try {
          await _runtime.createTask(
            title: action.title.trim(),
            steps: const ['本人跟进'],
            input: const {'kind': 'personal_follow_up', 'source': '对话草稿'},
            threadId: threadId,
            waitingForUser: true,
            stableTaskId: id,
            beforeInsert: (txn) async {
              await _checkTask(txn);
              for (final part in selection) {
                await _sourceLabel(txn, part);
              }
            },
          );
          added++;
        } on DatabaseException catch (error) {
          if (!error.isUniqueConstraintError() ||
              !(await savedActions()).any((item) => item.id == id)) {
            rethrow;
          }
        }
        existing.add(id);
      }
      return added;
    } finally {
      if (added > 0) _runtime.repository.notifyChanged();
    }
  }

  static List<JournalExcerpt> excerpts(List<LookupSection> sections) {
    final values = <(bool, String, int, int?), JournalExcerpt>{};
    for (final section in sections) {
      for (final source in section.sources) {
        if (source.body.trim().isEmpty) continue;
        values.putIfAbsent(
          (false, source.id, source.revision, source.parentRevision),
          () => (
            id: source.id,
            sourceId: source.id,
            revision: source.revision,
            parentRevision: source.parentRevision,
            memory: false,
            heading: source.title.trim().isEmpty ? '手札' : source.title.trim(),
            text: source.body,
          ),
        );
      }
      if (section.data?['memories'] case final List items) {
        for (final item in items) {
          if (item case {
            'id': String id,
            'sourceId': String sourceId,
            'revision': int revision,
            'text': String text,
          }) {
            if (text.trim().isEmpty) continue;
            values.putIfAbsent(
              (true, id, revision, null),
              () => (
                id: id,
                sourceId: sourceId,
                revision: revision,
                parentRevision: null,
                memory: true,
                heading: '已确认的记忆',
                text: text,
              ),
            );
          }
        }
      }
    }
    return values.values.toList(growable: false);
  }

  /// Normalize surrounding space and line endings only. Similar wording can
  /// describe different events and should stay available as separate choices.
  static List<List<JournalExcerpt>> group(Iterable<JournalExcerpt> parts) {
    final groups = <String, List<JournalExcerpt>>{};
    for (final part in parts) {
      final key = part.text.replaceAll('\r\n', '\n').trim();
      (groups[key] ??= []).add(part);
    }
    return groups.values.toList(growable: false);
  }

  static const _changed = RecordConflict('选中的内容已更改或不再可用，请重新选择。');

  Future<String> _sourceLabel(DatabaseExecutor db, JournalExcerpt part) async {
    if (part.memory) {
      if (!await CompanionMemoryStore.isCurrentOn(db, part.id, part.revision)) {
        throw _changed;
      }
      final row = (await db.query(
        'companion_memories',
        columns: ['source_id', 'text'],
        where: 'id = ?',
        whereArgs: [part.id],
      )).single;
      if (row['source_id'] != part.sourceId || row['text'] != part.text) {
        throw _changed;
      }
    } else {
      final source = await CompanionMemoryStore.sourceOn(db, part.sourceId);
      if (source.revision != part.revision ||
          source.parentRevision != part.parentRevision) {
        throw _changed;
      }
    }
    final entry = (await db.query(
      'entries',
      columns: ['title', 'occurred_at', if (!part.memory) 'body'],
      where: 'id = ?',
      whereArgs: [part.sourceId],
    )).single;
    if (!part.memory && (entry['body'] as String).trim() != part.text.trim()) {
      throw _changed;
    }
    final title = (entry['title'] as String).trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final date = DateTime.fromMillisecondsSinceEpoch(
      entry['occurred_at'] as int,
    );
    final label = title.isEmpty ? '未命名手札' : '《$title》';
    final kind = part.memory ? '记忆来自' : '手札';
    return '$kind $label · ${date.toIso8601String().substring(0, 10)}';
  }

  Future<Map<JournalExcerpt, String>> availableExcerpts() async {
    final current = excerpts(await runner.review(threadId, taskId));
    return _runtime.database.transaction((txn) async {
      await _checkTask(txn);
      final available = <JournalExcerpt, String>{};
      for (final part in current) {
        try {
          available[part] = await _sourceLabel(txn, part);
        } on RecordConflict {
          // A change after the review removes this choice from the picker.
        }
      }
      return available;
    });
  }

  String _body(Map<JournalExcerpt, String> choices) {
    final notes = <String>[];
    final memories = <String>[];
    for (final group in TaskJournal.group(choices.keys)) {
      final labels = {for (final part in group) choices[part]!};
      final content = '${group.first.text.trim()}\n出处 · ${labels.join('；')}';
      (group.every((part) => part.memory) ? memories : notes).add(content);
    }
    return [
      if (notes.isNotEmpty) '手札摘录\n\n${notes.join('\n\n')}',
      if (memories.isNotEmpty) '记忆摘录\n\n${memories.join('\n\n')}',
    ].join('\n\n');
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
    Iterable<JournalExcerpt> selection, {
    String? summary,
    List<String> actions = const [],
    List<SavedJournalAction>? reviewedActions,
  }) async {
    final chosen = selection.toSet();
    if (chosen.isEmpty) throw const RecordConflict('请先选一段文字。');
    final existing = await receipt();
    if (existing.entryId != null || existing.draft != null) return existing;
    final current = excerpts(await runner.review(threadId, taskId)).toSet();
    if (!current.containsAll(chosen)) throw _changed;
    return _runtime.database.transaction((txn) async {
      final title = await _checkTask(txn);
      final found = await _receipt(txn);
      if (found.entryId != null || found.draft != null) return found;
      if (reviewedActions != null &&
          !listEquals(reviewedActions, await _savedActions(txn))) {
        throw const RecordConflict('待办有变化，请核对更新后的清单再保存。');
      }
      final sources = {
        for (final part in chosen) part: await _sourceLabel(txn, part),
      };
      final draft = RecordDraft(
        id: _operation,
        scope: _scope,
        entryId: const Uuid().v4(),
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        title: title,
        body: [
          if (summary != null && summary.trim().isNotEmpty)
            '摘要\n\n${summary.trim()}',
          if (actions.isNotEmpty)
            '行动清单\n\n${actions.map((line) => '□ ${line.trim()}').join('\n')}',
          _body(sources),
        ].join('\n\n'),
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
