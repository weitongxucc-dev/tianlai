import 'dart:convert';

import 'agent_contract.dart';
import 'agent_runtime.dart';
import 'agent_tools.dart';

/// 应用内生命周期任务执行器。
///
/// 仅执行本地只读工具步骤（`search_records`、`get_record`、`query_life_metrics`、
/// `search_album_photos`、`search_music_notes`、`list_active_memories`）。
/// 每一步先领取再落结果，失败保留在任务上，重启后可从下一次领取继续。
class AgentTaskRunner {
  const AgentTaskRunner(this.runtime);

  final AgentRuntime runtime;

  Future<AgentTask> run(String taskId, {bool retryFailed = false}) async {
    while (true) {
      final step = await runtime.claimNextStep(
        taskId,
        retryFailed: retryFailed,
      );
      retryFailed = false;
      if (step == null) return runtime.task(taskId);
      final String result;
      try {
        result = await _execute(taskId, step);
      } catch (error) {
        final failure = jsonEncode({'error': '$error'});
        await runtime.completeStep(step, resultJson: failure, success: false);
        return runtime.task(taskId);
      }
      if (!await runtime.completeStep(step, resultJson: result)) {
        return runtime.task(taskId);
      }
    }
  }

  Future<String> _execute(String taskId, AgentTaskStep step) async {
    var rawSnapshot = step.inputJson;
    if (rawSnapshot == null) {
      if ((await runtime.taskSteps(taskId)).length != 1) {
        throw const FormatException('请重新核对每一步要读取的资料，再创建任务。');
      }
      rawSnapshot = (await runtime.task(taskId)).inputJson;
    }
    final input = jsonDecode(rawSnapshot);
    if (input is! Map<String, Object?>) {
      throw const FormatException('任务输入快照无效。');
    }
    AgentToolRegistry.validateLocalInput(input);
    final tool = input['tool'];
    switch (tool) {
      case 'search_records':
        final query = input['query'];
        if (query is! String || query.trim().isEmpty) {
          throw const FormatException('search_records 缺少 query。');
        }
        final records = await runtime.searchRecords(query);
        return jsonEncode({
          'tool': tool,
          'step': step.title,
          'records': [
            for (final record in records)
              {'id': record.id, 'title': record.title, 'body': record.body},
          ],
        });
      case 'get_record':
        final id = input['id'];
        if (id is! String || id.trim().isEmpty) {
          throw const FormatException('get_record 缺少 id。');
        }
        final record = await runtime.getRecord(id);
        if (record == null) throw const FormatException('记录不存在或已撤回权限。');
        return jsonEncode({
          'tool': tool,
          'step': step.title,
          'record': {
            'id': record.id,
            'title': record.title,
            'body': record.body,
          },
        });
      case 'query_life_metrics':
        final days = _intParam(input['days'], fallback: 7, min: 1, max: 90);
        final payload = await runtime.queryLifeMetrics(days: days);
        return jsonEncode({
          'tool': tool,
          'step': step.title,
          'metrics': payload,
        });
      case 'search_album_photos':
        final query = input['query'] is String ? input['query'] as String : '';
        final limit = _intParam(input['limit'], fallback: 6, min: 1, max: 12);
        final result = await runtime.searchAlbumPhotos(
          query: query,
          limit: limit,
        );
        return jsonEncode({
          'tool': tool,
          'step': step.title,
          'photos': result.items,
        });
      case 'search_music_notes':
        final query = input['query'] is String ? input['query'] as String : '';
        final limit = _intParam(input['limit'], fallback: 8, min: 1, max: 12);
        final result = await runtime.searchMusicNotes(
          query: query,
          limit: limit,
        );
        return jsonEncode({
          'tool': tool,
          'step': step.title,
          'notes': result.items,
        });
      case 'list_active_memories':
        final query = input['query'] is String ? input['query'] as String : '';
        final memories = await runtime.listActiveMemories(query: query);
        return jsonEncode({
          'tool': tool,
          'step': step.title,
          'memories': memories,
        });
      default:
        throw const FormatException('当前任务只允许本地只读工具。');
    }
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
