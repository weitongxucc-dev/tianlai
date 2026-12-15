import 'dart:convert';

import '../companion/companion_memory.dart';
import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_runtime.dart';

/// A choice is valid only for the search attempt that displayed it.
typedef TaskRecordChoice = ({AgentTaskStep step, AgentRecordResult record});

class TaskRecordLink {
  const TaskRecordLink(this.runtime);
  final AgentRuntime runtime;

  static Map<String, Object?> pointer(AgentRecordResult r) => {
    'id': r.id,
    'revision': r.revision,
    'parentRevision': r.parentRevision,
    'occurredAt': r.occurredAt,
  };

  static Map<String, Object?> receipt(AgentRecordResult r) => {
    'tool': 'search_records',
    'selectedRecord': pointer(r),
  };

  static bool _matches(Object? p, AgentRecordResult r) =>
      p is Map &&
      p['id'] == r.id &&
      p['revision'] == r.revision &&
      p['parentRevision'] == r.parentRevision &&
      p['occurredAt'] == r.occurredAt;

  Future<AgentRecordResult?> _live(Object? pointer) async {
    if (pointer is! Map || pointer['id'] is! String) return null;
    final value = await runtime.getRecord(pointer['id'] as String);
    return value != null && _matches(pointer, value) ? value : null;
  }

  Future<AgentRecordResult> selected(AgentTaskStep step) async {
    final data = jsonDecode(step.resultJson ?? '{}');
    if (step.status == AgentTaskStepStatus.succeeded &&
        data is Map &&
        data['tool'] == 'search_records') {
      final current = await _live(data['selectedRecord']);
      if (current != null) return current;
    }
    throw const FormatException('所选手札已经变化，请重新核对。');
  }

  Future<AgentRecordResult> resolve(AgentTaskStep step, int from) async {
    if (from < 1 || from > step.position) {
      throw const FormatException('请重新核对手札来源。');
    }
    final earlier = (await runtime.taskSteps(
      step.taskId,
    )).where((s) => s.position == from - 1).firstOrNull;
    if (earlier == null ||
        jsonDecode(earlier.inputJson ?? '{}')['tool'] != 'search_records') {
      throw const FormatException('找不到之前的查找步骤。');
    }
    return selected(earlier);
  }

  Future<bool> referenced(AgentTaskStep step) async {
    final steps = await runtime.taskSteps(step.taskId);
    return steps.any(
      (s) =>
          s.position > step.position &&
          s.inputJson != null &&
          jsonDecode(s.inputJson!)['fromStep'] == step.position + 1,
    );
  }

  Future<List<TaskRecordChoice>> choices(String taskId, String threadId) async {
    final task = await runtime.task(taskId);
    if (task.threadId != threadId ||
        task.status != AgentTaskStatus.waitingForUser) {
      return [];
    }
    await AgentRuntime.checkTaskScope(runtime.database, threadId);
    final step = (await runtime.taskSteps(
      task.id,
    )).where((s) => s.position == task.currentStep).firstOrNull;
    if (step == null || step.status != AgentTaskStepStatus.pending) return [];
    final candidates = jsonDecode(step.resultJson ?? '{}')['candidates'];
    if (candidates is! List) return [];
    return [
      for (final p in candidates)
        if (await _live(p) case final record?) (step: step, record: record),
    ];
  }

  // Commit the exact record picked by the user, never the current top hit.
  Future<void> choose(String threadId, TaskRecordChoice choice) async {
    final step = choice.step;
    final r = choice.record;
    const stale = RecordConflict('手札或计划已变化，请重新选择。');
    final candidates = jsonDecode(step.resultJson ?? '{}')['candidates'];
    if (candidates is! List || !candidates.any((p) => _matches(p, r))) {
      throw stale;
    }
    await runtime.database.transaction((txn) async {
      await AgentRuntime.checkTaskScope(txn, threadId);
      final source = await CompanionMemoryStore.sourceOn(txn, r.id);
      if (source.revision != r.revision ||
          source.parentRevision != r.parentRevision) {
        throw stale;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final changed = await txn.update(
        'agent_task_steps',
        {
          'status': AgentTaskStepStatus.succeeded.name,
          'result_json': jsonEncode(receipt(r)),
          'updated_at': now,
        },
        where:
            'id = ? AND task_id = ? AND position = ? AND status = ? AND updated_at = ? AND result_json = ?',
        whereArgs: [
          step.id,
          step.taskId,
          step.position,
          AgentTaskStepStatus.pending.name,
          step.updatedAt.millisecondsSinceEpoch,
          step.resultJson!,
        ],
      );
      if (changed != 1) throw stale;
      final moved = await txn.update(
        'agent_tasks',
        {
          'status': AgentTaskStatus.pending.storageName,
          'current_step': step.position + 1,
          'updated_at': now,
        },
        where: 'id = ? AND thread_id = ? AND status = ? AND current_step = ?',
        whereArgs: [
          step.taskId,
          threadId,
          AgentTaskStatus.waitingForUser.storageName,
          step.position,
        ],
      );
      if (moved != 1) throw stale;
    });
    runtime.repository.notifyChanged();
  }
}
