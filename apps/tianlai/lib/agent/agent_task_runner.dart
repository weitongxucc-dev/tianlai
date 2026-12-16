import 'dart:convert';

import 'agent_contract.dart';
import 'agent_runtime.dart';
import 'agent_tools.dart';
import 'task_record_link.dart';

typedef CompletedLookup = ({String id, String title, DateTime finished});
typedef TaskProgress = ({
  List<
    ({
      String id,
      String title,
      AgentTaskStepStatus status,
      LookupSection? result,
    })
  >
  steps,
  ReviewedTaskStep? next,
});

typedef LookupSection = ({
  String title,
  Map<String, Object?>? data,
  List<AgentRecordResult> sources,
});

/// 应用内生命周期任务执行器。
///
/// 仅执行本地只读工具步骤（`search_records`、`get_record`、`query_life_metrics`、
/// `search_album_photos`、`search_music_notes`、`list_active_memories`）。
/// 每一步先领取再落结果，失败保留在任务上，重启后可从下一次领取继续。
class AgentTaskRunner {
  const AgentTaskRunner(this.runtime);

  final AgentRuntime runtime;

  Future<AgentTask> run(
    String taskId, {
    bool retryFailed = false,
    ReviewedTaskStep? onlyStep,
  }) async {
    var changed = false;
    try {
      // Claiming clears the pending step's result, including a saved choice.
      if (!retryFailed &&
          await TaskRecordLink(runtime).restoreChoice(taskId, onlyStep)) {
        changed = true;
        return runtime.task(taskId);
      }
      while (true) {
        final step = await runtime.claimNextStep(
          taskId,
          retryFailed: retryFailed,
          onlyStep: onlyStep,
        );
        retryFailed = false;
        if (step == null) return runtime.task(taskId);
        final String result;
        try {
          final data = await _read(await runtime.task(taskId), step);
          result = jsonEncode(data);
          if (data['candidates'] is List) {
            changed =
                await runtime.completeStep(
                  step,
                  resultJson: result,
                  waitingForChoice: true,
                ) ||
                changed;
            return runtime.task(taskId);
          }
        } catch (error) {
          final failure = jsonEncode({'error': '$error'});
          if (await runtime.completeStep(
            step,
            resultJson: failure,
            success: false,
          )) {
            changed = true;
          }
          return runtime.task(taskId);
        }
        if (!await runtime.completeStep(step, resultJson: result)) {
          return runtime.task(taskId);
        }
        changed = true;
        if (onlyStep != null) return runtime.task(taskId);
      }
    } finally {
      // The original screen can be gone by the time this run ends. Refresh
      // any new listeners once, without reloading all messages per step.
      if (changed && runtime.database.isOpen) {
        runtime.repository.notifyChanged();
      }
    }
  }

  // Only read the index here. A saved result may contain text the person
  // has since edited or withdrawn. Completed personal reminders have no result.
  Future<List<CompletedLookup>> completedLookups(String threadId) async {
    final rows = await runtime.database.query(
      'agent_tasks',
      columns: ['id', 'title', 'updated_at'],
      where: 'thread_id = ? AND status = ? AND result_json IS NOT NULL',
      whereArgs: [threadId, AgentTaskStatus.succeeded.storageName],
      orderBy: 'updated_at DESC, rowid DESC',
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          title: row['title'] as String,
          finished: DateTime.fromMillisecondsSinceEpoch(
            row['updated_at'] as int,
          ),
        ),
    ];
  }

  // Read the same local inputs under today's permissions. Never claim steps,
  // post messages or use a stored result as a fallback.
  Future<List<LookupSection>> review(String threadId, String taskId) async {
    final task = await runtime.task(taskId);
    if (task.threadId != threadId ||
        task.status != AgentTaskStatus.succeeded ||
        task.resultJson == null) {
      return [];
    }
    await AgentRuntime.checkTaskScope(runtime.database, threadId);
    final sections = <LookupSection>[];
    for (final step in await runtime.taskSteps(taskId)) {
      if (step.status != AgentTaskStepStatus.succeeded) continue;
      sections.add(await _reviewSection(task, step));
    }
    return sections;
  }

  // A partial review never executes pending work or replays persisted JSON.
  Future<TaskProgress?> progress(String threadId, String taskId) async {
    final task = await runtime.task(taskId);
    if (task.threadId != threadId || task.status == AgentTaskStatus.cancelled) {
      return null;
    }
    await AgentRuntime.checkTaskScope(runtime.database, threadId);
    final steps = await runtime.taskSteps(taskId);
    if (steps.length < 2) return null;
    final first = steps
        .where((s) => s.status != AgentTaskStepStatus.succeeded)
        .firstOrNull;
    final ready = switch (task.status) {
      AgentTaskStatus.pending ||
      AgentTaskStatus.paused => AgentTaskStepStatus.pending,
      AgentTaskStatus.failed => AgentTaskStepStatus.failed,
      _ => null,
    };
    return (
      steps: [
        for (final step in steps)
          (
            id: step.id,
            title: step.title,
            status: step.status,
            result: step.status == AgentTaskStepStatus.succeeded
                ? await _reviewSection(task, step)
                : null,
          ),
      ],
      next: first != null && first.status == ready && first.inputJson != null
          ? (
              id: first.id,
              version: first.updatedAt.millisecondsSinceEpoch,
              status: task.status,
            )
          : null,
    );
  }

  Future<LookupSection> _reviewSection(
    AgentTask task,
    AgentTaskStep step,
  ) async {
    final sources = <AgentRecordResult>[];
    Map<String, Object?>? data;
    try {
      data = await _read(task, step, sources: sources);
    } on FormatException {
      // A source is no longer available, or a legacy step has no input.
    } on AgentToolFailure {
      // A retired tool or argument is no longer eligible for a local read.
    }
    return (title: step.title, data: data, sources: sources);
  }

  Future<Map<String, Object?>> _read(
    AgentTask task,
    AgentTaskStep step, {
    List<AgentRecordResult>? sources,
  }) async {
    await AgentRuntime.checkTaskScope(runtime.database, task.threadId);
    var rawSnapshot = step.inputJson;
    if (rawSnapshot == null) {
      if ((await runtime.taskSteps(task.id)).length != 1) {
        throw const FormatException('请重新核对每一步要读取的资料，再创建任务。');
      }
      rawSnapshot = task.inputJson;
    }
    final input = jsonDecode(rawSnapshot);
    if (input is! Map<String, Object?>) {
      throw const FormatException('任务输入快照无效。');
    }
    AgentToolRegistry.validateLocalInput(input);
    final links = TaskRecordLink(runtime);
    final from = input['fromStep'];
    final selected = from is int ? await links.resolve(step, from) : null;
    final date = selected == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(selected.occurredAt);
    final day = date == null
        ? null
        : DateTime(
            date.year,
            date.month,
            date.day + ((input['dayOffset'] as int?) ?? 0),
          );
    final scope = <String, Object?>{
      'tool': input['tool'],
      'step': step.title,
      if (day != null) 'recordDay': day.toIso8601String().substring(0, 10),
    };
    final tool = input['tool'];
    switch (tool) {
      case 'search_records':
        final query = input['query'];
        if (query is! String || query.trim().isEmpty) {
          throw const FormatException('search_records 缺少 query。');
        }
        // Removing a dependent step must never reopen the rest of the search results.
        final linked =
            (step.status == AgentTaskStepStatus.succeeded &&
                _isSelection(step.resultJson)) ||
            await links.referenced(step);
        final records = linked && step.status == AgentTaskStepStatus.succeeded
            ? [await links.selected(step)]
            : await runtime.searchRecords(query);
        if (linked && sources == null) {
          if (records.isEmpty) {
            throw const FormatException('没有找到对应手札，后面的步骤还没开始。');
          }
          if (records.length > 1) {
            return TaskRecordLink.candidates(records);
          }
          return TaskRecordLink.receipt(records.single);
        }
        sources?.addAll(records);
        return {
          'tool': tool,
          'step': step.title,
          'records': [
            for (final record in records)
              {'id': record.id, 'title': record.title, 'body': record.body},
          ],
        };
      case 'get_record':
        final id = selected?.id ?? input['id'];
        if (id is! String || id.trim().isEmpty) {
          throw const FormatException('get_record 缺少 id。');
        }
        final record = selected ?? await runtime.getRecord(id);
        if (record == null) throw const FormatException('记录不存在或已撤回权限。');
        sources?.add(record);
        return {
          'tool': tool,
          'step': step.title,
          'record': {
            'id': record.id,
            'title': record.title,
            'body': record.body,
          },
        };
      case 'query_life_metrics':
        final days = _intParam(input['days'], fallback: 7, min: 1, max: 90);
        final payload = await runtime.queryLifeMetrics(
          days: day == null ? days : 1,
          endDay: day,
        );
        return {...scope, 'metrics': payload};
      case 'search_album_photos':
        final query = input['query'] is String ? input['query'] as String : '';
        final limit = _intParam(input['limit'], fallback: 6, min: 1, max: 12);
        final result = await runtime.searchAlbumPhotos(
          query: query,
          onDay: day,
          limit: limit,
        );
        return {...scope, 'photos': result.items};
      case 'search_music_notes':
        final query = input['query'] is String ? input['query'] as String : '';
        final limit = _intParam(input['limit'], fallback: 8, min: 1, max: 12);
        final result = await runtime.searchMusicNotes(
          query: query,
          onDay: day,
          limit: limit,
        );
        sources?.addAll(result.sources);
        return {...scope, 'notes': result.items};
      case 'list_active_memories':
        final query = input['query'] is String ? input['query'] as String : '';
        final memories = await runtime.listActiveMemories(
          query: query,
          sourceEntryId: selected?.id,
        );
        // Only the local task runner may suggest paraphrases. Model tool
        // calls keep their original scope and never receive these leads.
        if (memories.isEmpty && query.trim().isNotEmpty) {
          final hits = await runtime.memorySearch.find(
            query,
            entryId: selected?.id,
            chat: true,
            showCompeting: true,
          );
          if (hits.isNotEmpty) {
            return {
              'tool': tool,
              'step': step.title,
              'possibleMatches': true,
              'memories': <Map<String, Object?>>[
                for (final hit in hits)
                  {
                    'id': hit.memory.id,
                    'sourceId': hit.memory.source.id,
                    'revision': hit.memory.revision,
                    'text': hit.memory.text,
                  },
              ],
            };
          }
        }
        return {'tool': tool, 'step': step.title, 'memories': memories};
      default:
        throw const FormatException('当前任务只允许本地只读工具。');
    }
  }

  static bool _isSelection(String? raw) {
    if (raw == null) return false;
    final value = jsonDecode(raw);
    return value is Map && value['selectedRecord'] is Map;
  }

  static int _intParam(
    Object? raw, {
    required int fallback,
    required int min,
    required int max,
  }) {
    final parsed = switch (raw) {
      int value => value,
      num value => value.toInt(),
      String value => int.tryParse(value.trim()),
      _ => null,
    };
    return (parsed ?? fallback).clamp(min, max);
  }
}
