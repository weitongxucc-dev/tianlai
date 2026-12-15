import 'dart:convert';

import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_tools.dart';

/// Planning uses a separate allowlist. A model can propose a read, never perform it.
abstract final class TaskPlanning {
  static const _prompt =
      '你只负责拟定一份本机资料整理计划。没有读取资料，不得声称已查到、保存、发送或完成。'
      '首先检查检索目标：用户提到的特定人物、地点或事件有没有具体名称或足以识别的线索？'
      '指代不明、缺少关键条件、只有泛称时，必须调用 ask_task_detail 问最必要的一个问题，禁止用泛称或占位词搜索。'
      '信息足够时只调用一次 create_task，给出一个标题、按顺序的 steps 和等长的 stepInputs。'
      '每步提供 tool 及必要参数，按用户给的范围查找。不要猜测编号、扩大范围或编造查询条件。'
      '手札用 search_records，记忆用 list_active_memories，照片备注用 search_album_photos，音乐随感用 search_music_notes，'
      '这些步骤用 query 表示主题。生活指标用 query_life_metrics，days 表示近多少天。'
      '若要按某篇手札的日期找同一天的照片、音乐随感或生活指标，先用 search_records 查找手札，'
      '后续各步用 fromStep 引用该搜索步骤的序号（从 1 开始），不要再传 days，也不要把手札主题当作照片或歌曲的关键词。'
      '如果要查所选手札前一天或后一天，照片、音乐、生活指标可加 dayOffset（整数，前负后正，最多相差90天）。'
      '按主题找相关记忆、确认过的记忆或长期记忆时，list_active_memories 必须独立传相同主题的 query，不能用 fromStep 限缩到一篇手札。只有本人明确要求仅限从这篇手札提取或确认的记忆，才在 list_active_memories 设置 fromStep。'
      '同名手札由本人选择。只有需要读取选中手札详情时才用 get_record 加 fromStep，不传 id。'
      '不能安排外部操作。需要写手札时，本人可以在查阅结果后自行选取内容，保存不列入查询步骤。'
      '不能满足的需求用 ask_task_detail 说明限制并询问是否换个目标。每轮只选择一个动作。不要展示内部名称。';

  static final tools = [
    <String, Object?>{
      'type': 'function',
      'function': {
        'name': 'ask_task_detail',
        'description': '准备计划前向本人询问缺失的主题或范围。只问一句自然、具体的问题。',
        'parameters': {
          'type': 'object',
          'properties': {
            'question': {'type': 'string'},
          },
          'required': ['question'],
          'additionalProperties': false,
        },
      },
    },
    AgentToolRegistry.definitions
        .singleWhere((d) => d.name == 'create_task')
        .toProviderTool(),
  ];

  static String? clarification(AgentProviderToolCall call) {
    if (call.name != 'ask_task_detail') return null;
    final text = call.arguments['question'];
    if (text is! String || text.trim().isEmpty) {
      throw const AgentProviderFailure('还需要说明计划的范围。');
    }
    return text.trim();
  }

  static bool needsDetail(AgentMessage reply) =>
      reply.role == AgentMessageRole.assistant &&
      reply.status == AgentMessageStatus.done &&
      isQuestion(jsonDecode(reply.contextJson));

  static bool isQuestion(Object? context) =>
      context is Map &&
      context['selection'] is Map &&
      context['selection']['planQuestion'] == true;

  static bool inPlan(Object? context) =>
      context is Map &&
      (context['planOnly'] == true ||
          (context['selection'] is Map &&
              context['selection']['planOnly'] == true));

  // History arrives newest first. Only the explicitly linked, consecutive
  // question/answer pairs can be reused. Never fill gaps with everyday chat.
  static List<Map<String, Object?>> messages(
    Map<String, Object?> current,
    List<Map<String, Object?>> history,
  ) {
    final turns = <Map<String, Object?>>[
      {'role': 'user', 'content': current['text']},
    ];
    Object? parent = jsonDecode(current['context_json'] as String)['planFor'];
    const conflict = RecordConflict('这份计划已经变化，请重新说明想整理什么。');
    for (var i = 0; parent != null; i += 2) {
      if (i + 1 >= history.length) throw conflict;
      final reply = history[i], user = history[i + 1];
      final prior = jsonDecode(user['context_json'] as String);
      if (reply['id'] != parent ||
          reply['role'] != 'assistant' ||
          reply['reply_to'] != user['id'] ||
          user['role'] != 'user' ||
          !isQuestion(jsonDecode(reply['context_json'] as String)) ||
          prior['planOnly'] != true) {
        throw conflict;
      }
      turns.add({'role': 'assistant', 'content': reply['text']});
      turns.add({'role': 'user', 'content': user['text']});
      parent = prior['planFor'];
    }
    return [
      {'role': 'system', 'content': _prompt},
      ...turns.reversed,
    ];
  }
}
