import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../companion/companion_memory.dart';
import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_runtime.dart';

enum AgentMemoryCategory {
  preference,
  habit,
  milestone,
  healthNote,
  relationship,
  general,
}

enum MemoryConflictResolution { keepExisting, replaceWithNew, merge }

typedef AgentMemoryConflict = ({
  String id,
  String existingMemoryId,
  String proposalId,
  String reason,
  String operationId,
  AgentMemoryCategory category,
  String? topicKey,
  DateTime createdAt,
  DateTime updatedAt,
});

typedef AgentMemoryMetadata = ({
  String memoryId,
  AgentMemoryCategory category,
  double confidence,
  String? topicKey,
  String operationId,
  DateTime updatedAt,
});

class AgentMemoryGovernance {
  const AgentMemoryGovernance(this.runtime);

  final AgentRuntime runtime;
  Database get _db => runtime.database;

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute(
      '''CREATE TABLE IF NOT EXISTS agent_memory_metadata (
      memory_id TEXT PRIMARY KEY REFERENCES companion_memories(id) ON DELETE CASCADE,
      category TEXT NOT NULL,
      confidence REAL NOT NULL CHECK(confidence >= 0 AND confidence <= 1),
      topic_key TEXT, operation_id TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL)''',
    );
    await db.execute('''CREATE TABLE IF NOT EXISTS agent_memory_conflicts (
      id TEXT PRIMARY KEY,
      existing_memory_id TEXT NOT NULL REFERENCES companion_memories(id) ON DELETE CASCADE,
      proposal_id TEXT NOT NULL REFERENCES agent_memory_proposals(id) ON DELETE CASCADE,
      reason TEXT NOT NULL,
      status TEXT NOT NULL CHECK(status IN ('open', 'resolved', 'dismissed')),
      resolution TEXT, resolved_text TEXT, operation_id TEXT NOT NULL UNIQUE,
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''');
    await db.execute(
      '''CREATE INDEX IF NOT EXISTS agent_memory_conflicts_proposal
      ON agent_memory_conflicts(proposal_id, status)''',
    );
    await db.execute(
      '''CREATE INDEX IF NOT EXISTS agent_memory_conflicts_existing
      ON agent_memory_conflicts(existing_memory_id, status, resolution)''',
    );

    // A merge can contain facts from both sources. Its normal memory row tracks
    // the proposal source; the resolved conflict tracks the other dependency.
    const invalidated = '''SELECT c.proposal_id FROM agent_memory_conflicts c
        JOIN companion_memories m ON m.id = c.existing_memory_id
        JOIN entries e ON e.id = m.source_id
        WHERE c.status = 'resolved' AND c.resolution = 'merge' AND (
          (e.id = NEW.id AND (NEW.allow_ai = 0 OR m.source_revision != NEW.revision
            OR OLD.parent_id IS NOT NEW.parent_id)) OR
          (e.parent_id = NEW.id AND (NEW.allow_ai = 0 OR m.parent_revision IS NOT NEW.revision))
        )''';
    final hasEntries = (await db.query(
      'sqlite_master',
      columns: ['name'],
      where: "type = 'table' AND name = 'entries'",
      limit: 1,
    )).isNotEmpty;
    if (hasEntries) {
      await db.execute(
        '''CREATE TRIGGER IF NOT EXISTS agent_memory_merge_source_update
        AFTER UPDATE OF allow_ai, revision, parent_id ON entries
        WHEN OLD.allow_ai IS NOT NEW.allow_ai OR OLD.revision IS NOT NEW.revision
          OR OLD.parent_id IS NOT NEW.parent_id
        BEGIN ${_stopMergeDescendants(invalidated)} END''',
      );
    }
    await db.execute(
      '''CREATE TRIGGER IF NOT EXISTS agent_memory_merge_link_delete
      BEFORE DELETE ON agent_memory_conflicts
      WHEN OLD.status = 'resolved' AND OLD.resolution = 'merge'
      BEGIN ${_stopMergeDescendants('SELECT OLD.proposal_id')} END''',
    );
  }

  static String _stopMergeDescendants(String seed) =>
      '''
    UPDATE companion_memories SET enabled = 0, revision = revision + 1
    WHERE enabled = 1 AND id IN (
      WITH RECURSIVE affected(id) AS (
        $seed
        UNION
        SELECT c.proposal_id FROM agent_memory_conflicts c
        JOIN affected a ON c.existing_memory_id = a.id
        WHERE c.status = 'resolved' AND c.resolution = 'merge'
      ) SELECT id FROM affected
    );''';

  Future<List<AgentMemoryConflict>> detectConflicts({
    required String proposalId,
    required String text,
    AgentMemoryCategory category = AgentMemoryCategory.general,
    String? topicKey,
  }) async {
    final conflicts = await _db.transaction((txn) async {
      final proposal = await _pendingProposal(txn, proposalId);
      if (proposal['text'] != text.trim()) {
        throw const RecordConflict('记忆提议内容已变更，请重新核对。');
      }
      return _detectOn(txn, proposal, category, _topic(topicKey));
    });
    if (conflicts.isNotEmpty) runtime.repository.notifyChanged();
    return conflicts;
  }

  /// Compare the final wording and commit it in the same transaction. A
  /// concurrent confirmation must see this write or precede the check.
  Future<bool> confirmIfConsistent(
    String proposalId, {
    String? editedText,
  }) async {
    final saved = await _db.transaction((txn) async {
      final proposal = await _pendingProposal(txn, proposalId);
      final text = (editedText ?? proposal['text'] as String).trim();
      if (text.isEmpty) throw const RecordConflict('请填写要记住的内容。');
      final open = await txn.rawQuery(
        """
        SELECT 1 FROM agent_memory_conflicts c
        JOIN companion_memories m ON m.id = c.existing_memory_id
        WHERE c.proposal_id = ? AND c.status = 'open' AND m.enabled = 1
          AND ${CompanionMemoryStore.currentCondition} LIMIT 1""",
        [proposalId],
      );
      if (open.isNotEmpty) return false;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (text != proposal['text']) {
        await txn.update(
          'agent_memory_proposals',
          {'text': text, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [proposalId],
        );
      }
      final category =
          AgentMemoryCategory.values.asNameMap()[proposal['type']] ??
          AgentMemoryCategory.general;
      final conflicts = await _detectOn(
        txn,
        {...proposal, 'text': text},
        category,
        null,
      );
      if (conflicts.isNotEmpty) return false;
      await CompanionMemoryStore.confirmOn(
        database: txn,
        source: _proposalSource(proposal),
        text: text,
        newId: proposalId,
      );
      final count = await txn.update(
        'agent_memory_proposals',
        {'status': AgentMemoryProposalStatus.confirmed.name, 'updated_at': now},
        where: "id = ? AND status = 'pending'",
        whereArgs: [proposalId],
      );
      if (count != 1) throw const RecordConflict('记忆提议已被其他操作处理。');
      return true;
    });
    runtime.repository.notifyChanged();
    return saved;
  }

  static Future<List<AgentMemoryConflict>> _detectOn(
    DatabaseExecutor txn,
    Map<String, Object?> proposal,
    AgentMemoryCategory category,
    String? topic,
  ) async {
    final proposalId = proposal['id'] as String;
    final text = proposal['text'] as String;
    await _checkProposalSource(txn, proposal);
    final active = await CompanionMemoryStore.listOn(txn, forModel: true);
    final time = DateTime.now().millisecondsSinceEpoch;
    final result = <AgentMemoryConflict>[];
    for (final memory in active) {
      final meta = await _metadataOn(txn, memory.id);
      final reason = _reason(
        memory.text,
        text,
        topic != null && meta?.topicKey == topic,
      );
      if (reason == null) continue;
      final op = 'memory-conflict:$proposalId:${memory.id}';
      final rows = await txn.query(
        'agent_memory_conflicts',
        where: 'operation_id = ?',
        whereArgs: [op],
      );
      final details = jsonEncode({
        'label': reason,
        'category': category.name,
        'topic_key': topic,
        'existing_revision': memory.revision,
      });
      final previous = rows.singleOrNull;
      if (previous?['status'] == 'open' && previous?['reason'] == details) {
        result.add(_conflict(previous!));
        continue;
      }
      final row = <String, Object?>{
        'id': previous?['id'] ?? const Uuid().v4(),
        'existing_memory_id': memory.id,
        'proposal_id': proposalId,
        'reason': details,
        'status': 'open',
        'resolution': null,
        'resolved_text': null,
        'operation_id': op,
        'created_at': previous?['created_at'] ?? time,
        'updated_at': time,
      };
      if (previous == null) {
        await txn.insert('agent_memory_conflicts', row);
      } else {
        await txn.update(
          'agent_memory_conflicts',
          row,
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
      result.add(_conflict(row));
    }
    return result;
  }

  Future<void> resolveConflict(
    String conflictId, {
    required MemoryConflictResolution resolution,
    String? mergedText,
    AgentMemoryCategory? category,
  }) async {
    if (resolution == MemoryConflictResolution.merge &&
        (mergedText == null || mergedText.trim().isEmpty)) {
      throw const RecordConflict('请填写合并后的记忆内容。');
    }
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'agent_memory_conflicts',
        where: "id = ? AND status = 'open'",
        whereArgs: [conflictId],
      );
      if (rows.isEmpty) throw const RecordConflict('记忆冲突已处理或不存在。');
      final row = rows.single;
      final conflict = _conflict(row);
      final proposal = await _pendingProposal(txn, conflict.proposalId);
      final keep = resolution == MemoryConflictResolution.keepExisting;
      final time = DateTime.now().millisecondsSinceEpoch;
      String? resolvedText;
      if (!keep) {
        final revision = _details(row)['existing_revision'] as int;
        if (!await _stillActive(txn, conflict.existingMemoryId, revision)) {
          throw const RecordConflict('原记忆或来源已变更，请重新核对。');
        }
        resolvedText =
            (resolution == MemoryConflictResolution.merge
                    ? mergedText!
                    : proposal['text'] as String)
                .trim();
        await CompanionMemoryStore.stopByIdOn(txn, conflict.existingMemoryId);
        // Same ID as AgentRuntime.confirmMemory, so ordinary withdrawal works.
        // confirmOn rechecks source and parent permission/revisions in this txn.
        await CompanionMemoryStore.confirmOn(
          database: txn,
          source: _proposalSource(proposal),
          text: resolvedText,
          newId: conflict.proposalId,
        );
        await txn.insert('agent_memory_metadata', {
          'memory_id': conflict.proposalId,
          'category': (category ?? conflict.category).name,
          'confidence': 1.0,
          'topic_key': conflict.topicKey,
          'operation_id': 'memory-metadata:${conflict.proposalId}',
          'updated_at': time,
        });
      }
      await txn.update(
        'agent_memory_proposals',
        {
          'status':
              (keep
                      ? AgentMemoryProposalStatus.rejected
                      : AgentMemoryProposalStatus.confirmed)
                  .name,
          'updated_at': time,
        },
        where: 'id = ?',
        whereArgs: [conflict.proposalId],
      );
      await txn.update(
        'agent_memory_conflicts',
        {
          'status': 'resolved',
          'resolution': resolution.name,
          'resolved_text': resolvedText,
          'updated_at': time,
        },
        where: 'id = ?',
        whereArgs: [conflictId],
      );
      await txn.update(
        'agent_memory_conflicts',
        {'status': 'dismissed', 'updated_at': time},
        where: "proposal_id = ? AND status = 'open'",
        whereArgs: [conflict.proposalId],
      );
    });
    runtime.repository.notifyChanged();
  }

  Future<List<AgentMemoryConflict>> openConflicts() async {
    final rows = await _db.rawQuery('''
      SELECT c.* FROM agent_memory_conflicts c
      JOIN agent_memory_proposals p ON p.id = c.proposal_id
      JOIN companion_memories m ON m.id = c.existing_memory_id
      WHERE c.status = 'open' AND p.status = 'pending' AND m.enabled = 1
      AND ${CompanionMemoryStore.currentCondition}
      ORDER BY c.created_at DESC, c.id''');
    return rows.map(_conflict).toList();
  }

  Future<AgentMemoryMetadata?> metadataFor(String memoryId) =>
      _metadataOn(_db, memoryId);

  static Future<AgentMemoryMetadata?> _metadataOn(
    DatabaseExecutor db,
    String id,
  ) async {
    final rows = await db.query(
      'agent_memory_metadata',
      where: 'memory_id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (
      memoryId: id,
      category: AgentMemoryCategory.values.byName(row['category'] as String),
      confidence: (row['confidence'] as num).toDouble(),
      topicKey: row['topic_key'] as String?,
      operationId: row['operation_id'] as String,
      updatedAt: _date(row['updated_at']),
    );
  }

  static Future<Map<String, Object?>> _pendingProposal(
    DatabaseExecutor db,
    String id,
  ) async {
    final rows = await db.query(
      'agent_memory_proposals',
      where: 'id = ? AND status = ?',
      whereArgs: [id, AgentMemoryProposalStatus.pending.name],
    );
    if (rows.isEmpty) throw const RecordConflict('记忆提议已处理或不存在。');
    return rows.single;
  }

  static MemorySource _proposalSource(Map<String, Object?> row) => (
    id: row['source_id'] as String,
    revision: row['source_revision'] as int,
    parentRevision: row['parent_revision'] as int?,
  );

  static Future<void> _checkProposalSource(
    DatabaseExecutor db,
    Map<String, Object?> proposal,
  ) async {
    final source = _proposalSource(proposal);
    if (source != await CompanionMemoryStore.sourceOn(db, source.id)) {
      throw const RecordConflict('来源已修订，请重新阅读再确认。');
    }
  }

  static Future<bool> _stillActive(
    DatabaseExecutor db,
    String id,
    int revision,
  ) async {
    final rows = await db.query(
      'companion_memories',
      where:
          'id = ? AND revision = ? AND enabled = 1 AND ${CompanionMemoryStore.currentCondition}',
      whereArgs: [id, revision],
    );
    if (rows.isEmpty) return false;
    final source = _proposalSource(rows.single);
    try {
      return source == await CompanionMemoryStore.sourceOn(db, source.id);
    } on RecordConflict {
      return false;
    }
  }

  // Keep the proposed classification and matched revision with the detection
  // reason (a JSON text payload); no unconfirmed metadata enters the memory table.
  static Map<String, Object?> _details(Map<String, Object?> row) =>
      (jsonDecode(row['reason'] as String) as Map).cast<String, Object?>();

  static AgentMemoryConflict _conflict(Map<String, Object?> row) {
    final details = _details(row);
    return (
      id: row['id'] as String,
      existingMemoryId: row['existing_memory_id'] as String,
      proposalId: row['proposal_id'] as String,
      reason: details['label'] as String,
      operationId: row['operation_id'] as String,
      category: AgentMemoryCategory.values.byName(
        details['category'] as String,
      ),
      topicKey: details['topic_key'] as String?,
      createdAt: _date(row['created_at']),
      updatedAt: _date(row['updated_at']),
    );
  }

  static DateTime _date(Object? value) =>
      DateTime.fromMillisecondsSinceEpoch(value as int);

  static String? _topic(String? value) {
    final key = value?.trim().toLowerCase();
    return key == '' ? null : key;
  }

  static final _punctuation = RegExp(r'[\s，。！？、；：,.!?;:「」“”]');
  static final _subject = RegExp(r'^(?:我|用户|本人)');
  static final _negation = RegExp(r'不(?!仅|但|过|同|少|错)|没(?:有)?|从未|从不|未曾|并非|不能');
  static final _earlyLate = RegExp(r'早睡|早起|晚睡|晚起|熬夜');

  static String? _reason(String existing, String incoming, bool sameTopic) {
    String normalize(String text) => text
        .toLowerCase()
        .replaceAll(_punctuation, '')
        .replaceFirst(_subject, '');
    final old = normalize(existing);
    final next = normalize(incoming);
    if (old.isEmpty || next.isEmpty) return null;
    if (old == next) return '与已有记忆重复';
    final oldNegative = _negation.hasMatch(old);
    final nextNegative = _negation.hasMatch(next);
    final oldCore = old.replaceAll(_negation, '');
    final newCore = next.replaceAll(_negation, '');
    if (oldNegative != nextNegative &&
        (sameTopic || oldCore == newCore || _similar(oldCore, newCore))) {
      return '同一主题出现肯定与否定';
    }
    final oldRoutine = _earlyLate.allMatches(old).map((m) => m[0]!).toSet();
    final nextRoutine = _earlyLate.allMatches(next).map((m) => m[0]!).toSet();
    const early = {'早睡', '早起'};
    const late = {'晚睡', '晚起', '熬夜'};
    bool only(Set<String> routine, Set<String> group) =>
        routine.isNotEmpty && group.containsAll(routine);
    if ((only(oldRoutine, early) && only(nextRoutine, late)) ||
        (only(oldRoutine, late) && only(nextRoutine, early))) {
      return '作息习惯可能不一致';
    }
    if (_similar(old, next)) return '与已有记忆高度相似';
    if (sameTopic && !old.contains(next) && !next.contains(old)) {
      return '同一主题的记忆内容不一致';
    }
    return null;
  }

  static bool _similar(String left, String right) {
    // Dice similarity over adjacent characters, suitable for short Chinese facts.
    Map<String, int> pairs(String text) {
      final counts = <String, int>{};
      for (var i = 1; i < text.length; i++) {
        final pair = text.substring(i - 1, i + 1);
        counts.update(pair, (value) => value + 1, ifAbsent: () => 1);
      }
      return counts;
    }

    if (left.length < 4 || right.length < 4) return false;
    final a = pairs(left);
    final b = pairs(right);
    var overlap = 0;
    for (final entry in a.entries) {
      final count = b[entry.key] ?? 0;
      overlap += count < entry.value ? count : entry.value;
    }
    return 2 * overlap / (left.length + right.length - 2) >= 0.82;
  }
}
