import 'dart:convert';

import 'agent_contract.dart';
import 'agent_runtime.dart';

/// 应用内生命周期任务执行器。
///
/// 第一版只执行本地只读的 search_records 和 get_record 步骤。每一步先
/// 领取再落结果，失败保留在任务上，重启后可从下一次领取继续。
class AgentTaskRunner {
  const AgentTaskRunner(this.runtime);

  final AgentRuntime runtime;

  Future<AgentTask> run(String taskId) async {
    while (true) {
      final step = await runtime.claimNextStep(taskId);
      if (step == null) return runtime.task(taskId);
      try {
        final result = await _execute(taskId, step);
        await runtime.completeStep(taskId, step.id, resultJson: result);
      } catch (error) {
        final failure = jsonEncode({'error': '$error'});
        await runtime.completeStep(
          taskId,
          step.id,
          resultJson: failure,
          success: false,
        );
        return runtime.task(taskId);
      }
    }
  }

  Future<String> _execute(String taskId, AgentTaskStep step) async {
    final task = await runtime.task(taskId);
    final input = jsonDecode(task.inputJson);
    if (input is! Map) throw const FormatException('任务输入快照无效。');
    final tool = input['tool'];
    if (tool == 'search_records') {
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
    }
    if (tool == 'get_record') {
      final id = input['id'];
      if (id is! String || id.trim().isEmpty) {
        throw const FormatException('get_record 缺少 id。');
      }
      final record = await runtime.getRecord(id);
      if (record == null) throw const FormatException('记录不存在或已撤回权限。');
      return jsonEncode({
        'tool': tool,
        'step': step.title,
        'record': {'id': record.id, 'title': record.title, 'body': record.body},
      });
    }
    throw const FormatException('当前任务只允许本地只读工具。');
  }
}
