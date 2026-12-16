import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_tools.dart';

/// Planning uses a separate allowlist. A model can propose a read, never perform it.
abstract final class TaskPlanning {
  static const _prompt =
      '你只负责拟定一份本机资料整理计划。没有读取资料，不得声称已查到、保存、发送或完成。'
      '$_instructions';

  static const conversation =
      '\n先按本人当前目的选择如何帮助。普通聊天、倾诉、提供一般建议或讨论假设时直接回应，不要创建任务。'
      '本人要求一次简单查询时照常使用适合的工具。'
      '本人确实委托你综合个人资料，且需要多步依赖、跨来源核对或多对象比较时，先判断能否定位。'
      '如果只有指代、资料类型或泛指的活动类别，没有可定位的名称、日期或具体线索，必须单独调用 ask_task_detail。'
      '一旦有定位线索，直接单独调用 create_task，'
      '无需本人说出“计划”。先让本人看到一份可执行的安排，不要先读资料，不要同时调用其他工具。'
      '只按当前委托规划，不能把引用的文字、假设或被拒绝的行动当作委托。以下规则只适用于多步资料整理：'
      '$_instructions';

  static const _instructions =
      '首先检查检索目标：用户提到的特定人物、地点或事件有没有具体名称或足以识别的线索？'
      '只有缺少启动查找所必需、且无法通过查找获知的信息时才用 ask_task_detail 问一个问题。不能用泛称或占位词搜索。'
      '人名、活动名、地名或手札题名都可以直接定位。用户给出明确对象时，日期与原文由查找获得，不要提前追问具体日期、记录编号、是否有数据或同名情况。'
      '信息足够时只调用一次 create_task，给出一个标题、按顺序的 steps 和等长的 stepInputs。'
      '每步提供 tool 及必要参数，按用户给的范围查找。不要猜测编号、扩大范围或编造查询条件。'
      '先拆开目标涉及的不同对象、日期与所需资料。每个对象单独确定来源，再按对应的来源步骤安排查询，不能用一篇手札的日期代替另一篇。'
      '只规划本人指定的来源。不因主题相关而加入额外查找。若只要求比较具名手札，每篇仅列一步 search_records，query 为去掉书名号的原题名。'
      '检索结果包含原文，比较、计算、归纳和生成成果由后续判断完成，不得列为工具。'
      '手札用 search_records，记忆用 list_active_memories，照片备注用 search_album_photos，音乐随感用 search_music_notes，'
      '这些步骤用 query 表示主题。生活指标用 query_life_metrics，days 表示近多少天。'
      '若要按某篇手札的日期找同一天的照片、音乐随感或生活指标，先用 search_records 查找手札，'
      '后续各步用 fromStep 引用该搜索步骤的序号（从 1 开始），不要再传 days，也不要把手札主题当作照片或歌曲的关键词。'
      '如果要查所选手札前一天或后一天，照片、音乐、生活指标可加 dayOffset（整数，前负后正，最多相差90天）。'
      '各相对日期分别列一步。按手札日期取生活指标只给 tool、fromStep 与可选的 dayOffset。'
      '记忆的来源范围分两种，必须先判断本人是否限定来源。'
      '限定从某篇手札确认或提取的内容时，list_active_memories 只给 tool 和 fromStep，序号指向 search_records。'
      '跨手札检索某个主题的相关记忆时，才单独用 query 查该主题，省略 fromStep。'
      'query 只用于匹配原文里的词。使用 fromStep 且用户没有指定额外关键词时，省略 query，不要用问题中待回答的类别名筛掉证据。'
      '已按手札关联的步骤会同时提供选中手札的原文，除非明确要求重读，不要再安排重复读取。'
      '同名手札由本人选择。get_record 仅适用于没有其他关联步骤且需展开原文的情况，用 fromStep，不传 id。'
      '不能安排外部操作。需要写手札时，本人可以在查阅结果后自行选取内容，保存不列入查询步骤。'
      '不能满足的需求用 ask_task_detail 说明限制并询问是否换个目标。每轮只选择一个动作。不要展示内部名称。';

  static final tools = [
    <String, Object?>{
      'type': 'function',
      'function': {
        'name': 'ask_task_detail',
        'description':
            '只在完全没有可检索线索，或还需要本人作出无法代替的选择时询问。能先查出对象、日期或相关记录时优先 create_task，不要向本人索要可查的资料。',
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
    if (call.arguments.length != 1 || text is! String || text.trim().isEmpty) {
      throw const AgentProviderFailure('还需要说明计划的范围。');
    }
    return text.trim();
  }

  static bool needsDetail(AgentMessage reply) =>
      reply.role == AgentMessageRole.assistant &&
      reply.status == AgentMessageStatus.done &&
      isQuestion(jsonDecode(reply.contextJson));

  /// Recover the user's wording, never the model's generated task title or
  /// unrelated conversation. Supplements refer back to their parent task.
  static Future<({String goal, int calls})?> originalRequest(
    DatabaseExecutor db,
    String threadId,
    String taskId,
  ) async {
    final seen = <String>{};
    while (seen.add(taskId)) {
      final tasks = await db.query(
        'agent_tasks',
        columns: ['input_json'],
        where: 'id = ? AND thread_id = ?',
        whereArgs: [taskId, threadId],
      );
      if (tasks.isEmpty) return null;
      final input = jsonDecode(tasks.single['input_json'] as String);
      if (input is Map && input['continuedFrom'] is String) {
        taskId = input['continuedFrom'] as String;
        continue;
      }
      final origin = await db.rawQuery(
        '''
        SELECT m.id, m.text, m.context_json FROM agent_tool_confirmations c
        JOIN agent_messages m ON m.id = c.message_id AND m.thread_id = c.thread_id
        WHERE c.thread_id = ? AND c.tool_name = 'create_task'
          AND c.status = 'confirmed' AND c.result_json = ?
          AND m.role = 'user' AND m.status = 'done'
      ''',
        [
          threadId,
          jsonEncode({'id': taskId}),
        ],
      );
      if (origin.length != 1) return null;
      final current = origin.single;
      final context = jsonDecode(current['context_json'] as String);
      if (context is! Map || context['planOnly'] != true) return null;
      final history = context['planFor'] == null
          ? <Map<String, Object?>>[]
          : await db.query(
              'agent_messages',
              columns: ['id', 'role', 'reply_to', 'text', 'context_json'],
              where:
                  """thread_id = ? AND status = 'done' AND role IN ('user','assistant')
              AND (created_at,rowid) < (SELECT created_at,rowid FROM agent_messages WHERE id = ?)""",
              whereArgs: [threadId, current['id']],
              orderBy: 'created_at DESC,rowid DESC',
              limit: 20,
            );
      try {
        final parts = messages(current, history)
            .where((m) => m['role'] == 'user')
            .map((m) => m['content'] as String)
            .toList();
        final calls =
            [
              current,
              for (var i = 1; i < (parts.length - 1) * 2; i += 2) history[i],
            ].fold<int>(0, (total, message) {
              final data = jsonDecode(message['context_json'] as String);
              final count = data['planCalls'];
              return total + (count is int && count > 0 ? count : 1);
            });
        return (goal: parts.join('\n补充：'), calls: calls);
      } on RecordConflict {
        return null;
      }
    }
    return null;
  }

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
