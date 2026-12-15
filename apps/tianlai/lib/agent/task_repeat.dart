import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../companion/companion_memory.dart';
import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_runtime.dart';
import 'agent_tools.dart';
import 'task_read_preview.dart';

final class TaskRepeatPlan {
  TaskRepeatPlan._(
    this._db,
    this._thread,
    this._original,
    this._successor,
    this.title,
    this._steps,
    this._inputs,
    List<String> labels,
    this._snapshot,
    this.existingId,
  ) : labels = List.unmodifiable(labels);

  final String title;
  final List<String> labels;
  final String? existingId;
  final Database _db;
  final String _thread, _original, _successor, _snapshot;
  final List<String> _steps;
  final List<Map<String, Object?>> _inputs;
}

/// A completed task has one successor. The successor itself can be repeated
/// after it finishes, without copying results or completing any steps early.
class TaskRepeat {
  const TaskRepeat(this.runtime);
  final AgentRuntime runtime;

  Future<TaskRepeatPlan?> preview(String threadId, String taskId) =>
      runtime.database.transaction((txn) => _load(txn, threadId, taskId));

  Future<TaskRepeatPlan?> _load(
    DatabaseExecutor db,
    String threadId,
    String taskId,
  ) async {
    try {
      await AgentRuntime.checkTaskScope(db, threadId);
      final tasks = await db.query(
        'agent_tasks',
        columns: ['title'],
        where:
            'id = ? AND thread_id = ? AND status = ? AND result_json IS NOT NULL',
        whereArgs: [taskId, threadId, AgentTaskStatus.succeeded.storageName],
      );
      if (tasks.isEmpty) return null;
      final title = tasks.single['title'] as String;
      final rows = await db.query(
        'agent_task_steps',
        columns: ['title', 'position', 'input_json', 'status'],
        where: 'task_id = ?',
        whereArgs: [taskId],
        orderBy: 'position',
      );
      if (rows.length < 2) return null;
      final steps = <String>[];
      final inputs = <Map<String, Object?>>[];
      final labels = <String>[];
      final versions = <MemorySource>[];
      for (final (i, row) in rows.indexed) {
        final raw = row['input_json'];
        if (row['position'] != i ||
            row['status'] != AgentTaskStepStatus.succeeded.name ||
            raw is! String) {
          return null;
        }
        final input = jsonDecode(raw);
        if (input is! Map<String, Object?>) return null;
        labels.add(await describeTaskRead(db, input, versions));
        inputs.add(input);
        steps.add(row['title'] as String);
      }
      AgentToolRegistry.validatePlan(inputs);
      final id =
          'repeat:${sha256.convert(utf8.encode(jsonEncode([threadId, taskId])))}';
      final matches = await db.query(
        'agent_tasks',
        columns: ['id'],
        where: 'id = ? AND thread_id = ?',
        whereArgs: [id, threadId],
      );
      final snapshot = jsonEncode([
        title,
        steps,
        inputs,
        labels,
        for (final v in versions) [v.id, v.revision, v.parentRevision],
      ]);
      return TaskRepeatPlan._(
        runtime.database,
        threadId,
        taskId,
        id,
        title,
        steps,
        inputs,
        labels,
        snapshot,
        matches.isEmpty ? null : id,
      );
    } on RecordConflict {
      return null;
    } on FormatException {
      return null;
    } on AgentToolFailure {
      return null;
    }
  }

  Future<String> confirm(TaskRepeatPlan plan) async {
    const conflict = RecordConflict('资料或步骤已经变化，请重新核对。');
    if (!identical(plan._db, runtime.database)) throw conflict;
    try {
      final id = await runtime.createTask(
        title: plan.title,
        threadId: plan._thread,
        steps: plan._steps,
        stepInputs: plan._inputs,
        stableTaskId: plan._successor,
        beforeInsert: (txn) async {
          final latest = await _load(txn, plan._thread, plan._original);
          if (latest == null || latest._snapshot != plan._snapshot) {
            throw conflict;
          }
          if (latest.existingId != null) throw const _AlreadyRepeated();
        },
      );
      runtime.repository.notifyChanged();
      return id;
    } on _AlreadyRepeated {
      return plan._successor;
    }
  }
}

class _AlreadyRepeated implements Exception {
  const _AlreadyRepeated();
}
