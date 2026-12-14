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
});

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
  }

  static const _allowed =
      'e.allow_ai = 1 AND (e.parent_id IS NULL OR p.allow_ai = 1)';
  static const _current =
      '$_allowed AND e.revision = m.source_revision AND p.revision IS m.parent_revision';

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
      FROM companion_memories m JOIN entries e ON e.id = m.source_id
      LEFT JOIN entries p ON p.id = e.parent_id
      WHERE m.enabled = 1 AND $_current''',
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
  }) async {
    final conditions = [
      if (forModel) 'm.enabled = 1 AND $_current',
      if (entryId != null) 'm.source_id = ?',
    ];
    final rows = await database.rawQuery(
      '''SELECT m.*, ($_current) AS usable FROM companion_memories m JOIN entries e ON e.id = m.source_id LEFT JOIN entries p ON p.id = e.parent_id ${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}'} ORDER BY m.updated_at DESC, m.id''',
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
        ),
    ];
  }

  /// 先按来源版本和本人授权过滤。中文按连续两字匹配，英文和数字按词匹配。
  /// 同分沿用最近更新时间，命中时不塞入无关的近期事实。
  Future<List<CompanionMemory>> forQuestion(String question) async {
    final memories = await list(forModel: true);
    final terms = _terms(question);
    final ranked = <({int score, int index})>[];
    for (final (index, memory) in memories.indexed) {
      final score = _terms(memory.text).intersection(terms).length;
      if (score > 0) ranked.add((score: score, index: index));
    }
    if (ranked.isEmpty) return memories.take(5).toList();
    ranked.sort(
      (a, b) => a.score == b.score
          ? a.index.compareTo(b.index)
          : b.score.compareTo(a.score),
    );
    return [for (final entry in ranked.take(5)) memories[entry.index]];
  }

  static Set<String> _terms(String text) {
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
  }) => database.transaction((txn) async {
    await confirmOn(
      database: txn,
      source: source,
      text: text,
      original: original,
    );
  });

  static Future<void> confirmOn({
    required DatabaseExecutor database,
    required MemorySource source,
    required String text,
    CompanionMemory? original,
    String? newId,
  }) async {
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
    };
    if (original == null) {
      await database.insert('companion_memories', {
        'id': newId ?? const Uuid().v4(),
        ...values,
      });
    } else {
      final count = await database.update(
        'companion_memories',
        values,
        where: 'id = ? AND revision = ? AND source_id = ?',
        whereArgs: [original.id, original.revision, source.id],
      );
      if (count == 0) throw const RecordConflict('记忆已变更，请重新打开。');
    }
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
