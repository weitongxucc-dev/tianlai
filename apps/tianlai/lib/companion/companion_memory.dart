import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';

typedef MemoryOrigin = ({
  int revision,
  String title,
  DateTime date,
  DateTime updatedAt,
  String excerpt,
});
typedef MemorySource = ({String id, int revision, int? parentRevision});
typedef CompanionMemory = ({
  String id,
  String text,
  MemorySource source,
  bool usable,
  bool enabled,
  int revision,
  String? supersededBy,
  DateTime? supersededAt,
  DateTime? expiresAt,
});

extension MemoryTimeline on CompanionMemory {
  bool get isCurrent =>
      enabled &&
      usable &&
      supersededBy == null &&
      (expiresAt == null || expiresAt!.isAfter(DateTime.now()));
}

/// The current card and its parent own permission. A stored version is a
/// reference, never an independent grant to reuse the derived memory.
class CompanionMemoryStore {
  const CompanionMemoryStore(this.database);
  final Database database;

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute(
      '''CREATE TABLE companion_memories (
      id TEXT PRIMARY KEY, source_id TEXT NOT NULL REFERENCES entries(id),
      source_revision INTEGER NOT NULL, parent_revision INTEGER, text TEXT NOT NULL,
      enabled INTEGER NOT NULL, revision INTEGER NOT NULL, updated_at INTEGER NOT NULL)''',
    );
    await upgradeTimeline(db);
  }

  /// Store the link on the predecessor without a cascading foreign key.
  /// Removing a successor must not turn a historical fact back into a current one.
  static Future<void> upgradeTimeline(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info(companion_memories)');
    for (final (name, type) in const [
      ('superseded_by', 'TEXT'),
      ('superseded_at', 'INTEGER'),
      ('expires_at', 'INTEGER'),
    ]) {
      if (!columns.any((column) => column['name'] == name)) {
        await db.execute(
          'ALTER TABLE companion_memories ADD COLUMN $name $type',
        );
      }
    }
  }

  static const _unexpired = '''(expires_at IS NULL OR
    expires_at > ROUND((julianday('now') - 2440587.5) * 86400000))''';

  /// For queries that already check enabled, source grants and revisions.
  static const currentCondition = 'superseded_by IS NULL AND $_unexpired';

  static const _allowed =
      'e.allow_ai = 1 AND (e.parent_id IS NULL OR p.allow_ai = 1)';
  static const _sourceValid =
      '$_allowed AND e.revision = m.source_revision AND p.revision IS m.parent_revision';

  static const _joined = '''companion_memories m
    JOIN entries e ON e.id = m.source_id LEFT JOIN entries p ON p.id = e.parent_id''';

  /// Recheck a stored model citation, including corrections to memory text
  /// that did not change the source record itself.
  Future<({String text, String title, MemorySource source})?> verifiedOrigin(
    String id,
    int revision,
  ) async {
    final rows = await database.rawQuery(
      '''SELECT m.text,e.title,e.id,e.revision,p.revision AS parent_revision FROM $_joined
      WHERE m.id = ? AND m.revision = ? AND m.enabled = 1 AND $_sourceValid AND $currentCondition''',
      [id, revision],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final title = (row['title'] as String).trim();
    return (
      text: row['text'] as String,
      title: title.isEmpty ? '记录' : title,
      source: (
        id: row['id'] as String,
        revision: row['revision'] as int,
        parentRevision: row['parent_revision'] as int?,
      ),
    );
  }

  Future<bool> isCurrent(String id, int revision) =>
      isCurrentOn(database, id, revision);

  static Future<bool> isCurrentOn(
    DatabaseExecutor db,
    String id,
    int revision,
  ) async => (await db.rawQuery(
    '''SELECT 1 FROM $_joined WHERE m.id = ? AND m.revision = ?
      AND m.enabled = 1 AND $_sourceValid AND $currentCondition''',
    [id, revision],
  )).isNotEmpty;

  /// Verify a small batch of already scoped recall candidates in one snapshot.
  /// Compare the full identity as restored data can reuse IDs and revisions.
  Future<Set<String>> currentRecallIds(List<CompanionMemory> candidates) async {
    if (candidates.isEmpty) return const {};
    final byId = {for (final item in candidates) item.id: item};
    final placeholders = List.filled(byId.length, '?').join(', ');
    final rows = await database.rawQuery(
      '''SELECT m.id, m.revision, m.source_id, m.source_revision,
          m.parent_revision, m.text
        FROM $_joined WHERE m.id IN ($placeholders)
          AND m.enabled = 1 AND $_sourceValid AND $currentCondition''',
      byId.keys.toList(),
    );
    final verified = <String>{};
    for (final row in rows) {
      final id = row['id'] as String;
      final expected = byId[id]!;
      if (row['revision'] == expected.revision &&
          row['source_id'] == expected.source.id &&
          row['source_revision'] == expected.source.revision &&
          row['parent_revision'] == expected.source.parentRevision &&
          row['text'] == expected.text) {
        verified.add(id);
      }
    }
    return verified;
  }

  static Future<MemorySource> sourceOn(
    DatabaseExecutor txn,
    String entryId,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT e.id, e.revision, p.revision AS parent_revision FROM entries e LEFT JOIN entries p ON e.parent_id = p.id WHERE e.id = ? AND $_allowed',
      [entryId],
    );
    if (rows.isEmpty) throw const RecordConflict('这份来源已停止供 AI 参考。');
    final row = rows.single;
    return (
      id: entryId,
      revision: row['revision'] as int,
      parentRevision: row['parent_revision'] as int?,
    );
  }

  /// Load the provenance rail in one read, under the same grant and revision
  /// checks as recall. The full record stays in the record detail screen.
  Future<Map<String, MemoryOrigin>> origins() async {
    final rows = await database.rawQuery(
      '''SELECT m.id, m.revision, m.updated_at, e.title, e.occurred_at, substr(e.body,1,120) AS excerpt
      FROM $_joined
      WHERE m.enabled = 1 AND $_sourceValid AND $currentCondition''',
    );
    return {
      for (final row in rows)
        row['id'] as String: (
          revision: row['revision'] as int,
          title: row['title'] as String,
          date: DateTime.fromMillisecondsSinceEpoch(row['occurred_at'] as int),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            row['updated_at'] as int,
          ),
          excerpt: (row['excerpt'] as String).trim(),
        ),
    };
  }

  Future<List<CompanionMemory>> list({
    bool forModel = false,
    String? entryId,
    bool includeHistory = false,
  }) => listOn(
    database,
    forModel: forModel,
    entryId: entryId,
    includeHistory: includeHistory,
  );

  /// Read eligibility in the same SQLite snapshot used for confirmation.
  static Future<List<CompanionMemory>> listOn(
    DatabaseExecutor database, {
    bool forModel = false,
    String? entryId,
    bool includeHistory = false,
  }) async {
    final conditions = [
      if (forModel) 'm.enabled = 1 AND $_sourceValid AND $_unexpired',
      if (forModel && !includeHistory) 'm.superseded_by IS NULL',
      if (entryId != null) 'm.source_id = ?',
    ];
    final rows = await database.rawQuery(
      '''SELECT m.*, ($_sourceValid) AS usable FROM $_joined
      ${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}'}
      ORDER BY m.updated_at DESC, m.id''',
      [?entryId],
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          text: row['text'] as String,
          source: (
            id: row['source_id'] as String,
            revision: row['source_revision'] as int,
            parentRevision: row['parent_revision'] as int?,
          ),
          revision: row['revision'] as int,
          enabled: row['enabled'] == 1,
          usable: row['usable'] == 1,
          supersededBy: row['superseded_by'] as String?,
          supersededAt: _date(row['superseded_at']),
          expiresAt: _date(row['expires_at']),
        ),
    ];
  }

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.fromMillisecondsSinceEpoch(value as int);

  /// Only rank text already allowed for this surface. Scoring grants no access.
  static int relevance(String question, String text) =>
      _overlap(retrievalTerms(question), text);

  static int _overlap(Set<String> query, String text) =>
      retrievalTerms(text).intersection(query).length;

  /// 先按来源版本和本人授权过滤。中文按连续两字匹配，英文和数字按词匹配。
  /// 同分沿用最近更新时间，命中时不塞入无关的近期事实。
  Future<List<CompanionMemory>> forQuestion(
    String question, {
    String? entryId,
    Set<String> continuationSources = const {},
    bool includeHistory = false,
  }) async {
    final memories = await list(
      forModel: true,
      entryId: entryId,
      includeHistory: includeHistory,
    );
    final terms = retrievalTerms(question);
    final ranked = <({int score, int index})>[];
    for (final (index, memory) in memories.indexed) {
      final score = _overlap(terms, memory.text);
      if (score > 0) ranked.add((score: score, index: index));
    }
    // Recency alone is not evidence that a private fact belongs in a prompt.
    if (ranked.isEmpty) {
      return memories
          .where(
            (m) => m.isCurrent && continuationSources.contains(m.source.id),
          )
          .take(5)
          .toList();
    }
    ranked.sort(
      (a, b) => a.score == b.score
          ? a.index.compareTo(b.index)
          : b.score.compareTo(a.score),
    );
    final matches = ranked.map((entry) => memories[entry.index]);
    if (!includeHistory) return matches.take(5).toList();

    // A question may mention only the old or only the new wording. Expand
    // explicit links only within the already authorized, scoped result set.
    final byId = {for (final m in memories) m.id: m};
    final previous = <String, List<CompanionMemory>>{};
    for (final memory in memories) {
      if (memory.supersededBy case final next?) {
        (previous[next] ??= []).add(memory);
      }
    }
    final result = <String, CompanionMemory>{};
    for (final match in matches) {
      if (result.containsKey(match.id)) continue;
      // Keep both the matched wording and the latest accessible fact even
      // when the chain is longer than the five-item prompt budget.
      var latest = match;
      final visited = {match.id};
      while (latest.supersededBy != null) {
        final next = byId[latest.supersededBy];
        if (next == null || !visited.add(next.id)) break;
        latest = next;
      }
      final queue = [match, latest];
      for (var i = 0; i < queue.length; i++) {
        final m = queue[i];
        if (result.containsKey(m.id)) continue;
        result[m.id] = m;
        if (result.length == 5) return result.values.toList();
        queue.addAll(previous[m.id] ?? const []);
      }
    }
    return result.values.toList();
  }

  /// Shared by the offline ranking comparison so tokenization stays identical.
  static Set<String> retrievalTerms(String text) {
    final terms = <String>{};
    for (final match in RegExp(
      r'[一-鿿]+|[a-z0-9]+',
    ).allMatches(text.toLowerCase())) {
      final word = match[0]!;
      if (word.codeUnitAt(0) < 0x4e00) {
        terms.add(word);
      } else {
        for (var i = 1; i < word.length; i++) {
          terms.add(word.substring(i - 1, i + 1));
        }
      }
    }
    // Match relative time in a question with the same time of day in a habit.
    if (RegExp('今晚|明晚|晚上|晚饭|晚餐|夜间').hasMatch(text)) terms.add('@evening');
    if (RegExp('今早|明早|早上|早饭|早餐|清晨').hasMatch(text)) terms.add('@morning');
    return terms..removeAll(const {
      '什么',
      '怎么',
      '我的',
      '我们',
      '那个',
      '这个',
      '一下',
      '我在',
      '记得',
      '以前',
    });
  }

  Future<void> confirm(
    MemorySource source,
    String text, {
    CompanionMemory? original,
    CompanionMemory? replaces,
    DateTime? expiresAt,
  }) => database.transaction((txn) async {
    await confirmOn(
      database: txn,
      source: source,
      text: text,
      original: original,
      replaces: replaces,
      expiresAt: expiresAt,
    );
  });

  static Future<void> confirmOn({
    required DatabaseExecutor database,
    required MemorySource source,
    required String text,
    CompanionMemory? original,
    String? newId,
    CompanionMemory? replaces,
    DateTime? expiresAt,
  }) async {
    if (replaces != null && original != null) {
      throw const RecordConflict('更正原记忆时不能同时替代另一条记忆。');
    }
    if (source != await sourceOn(database, source.id)) {
      throw const RecordConflict('来源已修订，请重新阅读再确认。');
    }
    if (text.trim().isEmpty) throw const RecordConflict('请填写要记住的内容。');
    final values = {
      'source_id': source.id,
      'source_revision': source.revision,
      'parent_revision': source.parentRevision,
      'text': text.trim(),
      'enabled': 1,
      'revision': (original?.revision ?? 0) + 1,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      if (expiresAt != null) 'expires_at': expiresAt.millisecondsSinceEpoch,
    };
    if (original == null) {
      final id = newId ?? const Uuid().v4();
      await database.insert('companion_memories', {'id': id, ...values});
      if (replaces != null) {
        await _supersedeOn(database, replaces, id, 1, source.id);
      }
    } else {
      final count = await database.update(
        'companion_memories',
        values,
        where:
            'id = ? AND revision = ? AND source_id = ? AND $currentCondition',
        whereArgs: [original.id, original.revision, source.id],
      );
      if (count == 0) throw const RecordConflict('记忆已变更，请重新打开。');
    }
  }

  /// Only an explicit user decision links two already confirmed facts.
  Future<void> supersede({
    required CompanionMemory previous,
    required CompanionMemory current,
  }) => database.transaction(
    (txn) => _supersedeOn(
      txn,
      previous,
      current.id,
      current.revision,
      current.source.id,
    ),
  );

  static Future<void> _supersedeOn(
    DatabaseExecutor db,
    CompanionMemory previous,
    String currentId,
    int currentRevision,
    String currentSourceId,
  ) async {
    if (previous.source.id == currentSourceId ||
        previous.id == currentId ||
        !await isCurrentOn(db, previous.id, previous.revision) ||
        !await isCurrentOn(db, currentId, currentRevision)) {
      throw const RecordConflict('请重新核对两条不同来源、当前生效的记忆。');
    }
    await db.update(
      'companion_memories',
      {
        'superseded_by': currentId,
        'superseded_at': DateTime.now().millisecondsSinceEpoch,
        'revision': previous.revision + 1,
      },
      where: 'id = ? AND revision = ?',
      whereArgs: [previous.id, previous.revision],
    );
  }

  Future<void> stop(CompanionMemory memory) async {
    final count = await database.update(
      'companion_memories',
      {'enabled': 0, 'revision': memory.revision + 1},
      where: 'id = ? AND revision = ?',
      whereArgs: [memory.id, memory.revision],
    );
    if (count == 0) throw const RecordConflict('记忆已变更，请重新打开。');
  }

  static Future<void> stopByIdOn(DatabaseExecutor db, String id) async {
    final count = await db.rawUpdate(
      'UPDATE companion_memories SET enabled = 0, revision = revision + 1 WHERE id = ? AND enabled = 1',
      [id],
    );
    if (count == 0) throw const RecordConflict('这条记忆已停止使用或无法关联。');
  }

  Future<void> remove(CompanionMemory memory) async {
    final count = await database.delete(
      'companion_memories',
      where: 'id = ? AND revision = ?',
      whereArgs: [memory.id, memory.revision],
    );
    if (count == 0) throw const RecordConflict('记忆已变更，请重新打开。');
  }
}
