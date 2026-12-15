import 'package:sqflite/sqflite.dart';

import '../companion/companion_memory.dart';
import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_tools.dart';

/// Use the actual read scope for both a first run and a later repeat.
Future<String> describeTaskRead(
  DatabaseExecutor db,
  Map<String, Object?> input,
  List<MemorySource> versions,
) async {
  AgentToolRegistry.validateLocalInput(input);
  final tool = input['tool'];
  final label = AgentToolRegistry.taskLabel(tool);
  if (label == null) throw const RecordConflict('请先核对要查看的资料。');
  final query = (input['query'] as String?)?.trim() ?? '';
  if (input['fromStep'] case final int from) {
    final origin = '第 $from 步选定的手札';
    if (tool == 'get_record') return '读取$origin';
    if (tool == 'list_active_memories') {
      return '只查来自$origin的记忆${query.isEmpty ? "" : "「$query」"}';
    }
    final delta = (input['dayOffset'] as int?) ?? 0;
    final when = switch (delta) {
      0 => '当天',
      -1 => '前一天',
      1 => '后一天',
      _ => delta < 0 ? '往前第 ${-delta} 天' : '往后第 $delta 天',
    };
    if (tool == 'query_life_metrics') return '查看$origin$when的生活指标';
    final photos = tool == 'search_album_photos';
    final limit = input['limit'] ?? (photos ? 6 : 8);
    return '查找$origin$when的${photos ? "照片备注" : "音乐随感"}${query.isEmpty ? "" : "「$query」"}，最多 $limit 条';
  }
  if (tool == 'get_record') {
    final id = input['id'] as String;
    versions.add(await CompanionMemoryStore.sourceOn(db, id));
    final record = (await db.query(
      'entries',
      columns: ['title', 'occurred_at'],
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    final name = (record['title'] as String).trim();
    final date = DateTime.fromMillisecondsSinceEpoch(
      record['occurred_at'] as int,
    ).toString().substring(0, 10);
    return ('读取 $date 的手札${name.isEmpty ? "" : "「$name」"}');
  } else if (tool == 'query_life_metrics') {
    return ('查看近 ${input["days"] ?? 7} 天的生活指标');
  } else {
    final limit =
        input['limit'] ??
        const {'search_album_photos': 6, 'search_music_notes': 8}[tool];
    return ('$label${query.isEmpty ? "" : "「$query」"}${limit == null ? "" : "，最多 $limit 条"}');
  }
}

final class TaskReadPreview {
  TaskReadPreview._(
    this._database,
    this.confirmation,
    this.labels,
    this._versions,
  );
  final Database _database;
  final AgentToolConfirmation confirmation;
  final List<String> labels;
  final List<MemorySource> _versions;

  static Future<TaskReadPreview?> load(
    Database db,
    AgentToolConfirmation item,
  ) async {
    if (item.taskTitle == null || item.status != 'pending') return null;
    final args = item.parsedArguments;
    final steps = args['steps'];
    if (steps is! List ||
        steps.isEmpty ||
        steps.any((s) => s is! String || s.trim().isEmpty)) {
      return null;
    }
    try {
      final inputs =
          AgentToolRegistry.stepInputs(args, steps.length) ??
          [AgentToolRegistry.singleTaskInput(args)];
      final versions = <MemorySource>[];
      final labels = [
        for (final input in inputs) await describeTaskRead(db, input, versions),
      ];
      return TaskReadPreview._(db, item, List.unmodifiable(labels), versions);
    } on AgentToolFailure {
      return null;
    } on RecordConflict {
      return null;
    }
  }

  Future<void> recheck(Database db, Transaction txn) async {
    const changed = RecordConflict('资料已变化，请重新核对。');
    if (!identical(db, _database)) throw changed;
    for (final v in _versions) {
      final current = await CompanionMemoryStore.sourceOn(txn, v.id);
      if (current.revision != v.revision ||
          current.parentRevision != v.parentRevision) {
        throw changed;
      }
    }
  }
}
