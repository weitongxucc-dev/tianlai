import 'dart:convert';

import 'agent_contract.dart';
import 'agent_runtime.dart';

class AgentToolFailure implements Exception {
  const AgentToolFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef AgentToolResult = ({
  String text,
  List<AgentRecordResult> sources,
  String? confirmationId,
});

class AgentToolDefinition {
  const AgentToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, Object?> parameters;

  Map<String, Object?> toProviderTool() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

class AgentToolRegistry {
  AgentToolRegistry(this.runtime);

  final AgentRuntime runtime;

  static const definitions = [
    AgentToolDefinition(
      name: 'search_records',
      description: '搜索本人允许 Agent 参考的本地记录。',
      parameters: {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
        },
        'required': ['query'],
        'additionalProperties': false,
      },
    ),
    AgentToolDefinition(
      name: 'get_record',
      description: '读取一条本人允许 Agent 参考的本地记录。',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
        },
        'required': ['id'],
        'additionalProperties': false,
      },
    ),
    AgentToolDefinition(
      name: 'propose_memory',
      description: '提出一条来源明确的记忆候选，确认后才进入长期记忆。',
      parameters: {
        'type': 'object',
        'properties': {
          'sourceId': {'type': 'string'},
          'text': {'type': 'string'},
          'type': {'type': 'string'},
        },
        'required': ['sourceId', 'text'],
        'additionalProperties': false,
      },
    ),
    AgentToolDefinition(
      name: 'create_task',
      description: '提出一个应用内任务。执行前需要本人确认。',
      parameters: {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'steps': {
            'type': 'array',
            'items': {'type': 'string'},
          },
        },
        'required': ['title', 'steps'],
        'additionalProperties': false,
      },
    ),
  ];

  List<Map<String, Object?>> get providerTools => [
    for (final definition in definitions) definition.toProviderTool(),
  ];

  Future<AgentToolResult> execute({
    required String name,
    required Map<String, Object?> arguments,
    required String threadId,
    String? messageId,
    required String operationId,
  }) async {
    final definition = definitions
        .where((item) => item.name == name)
        .firstOrNull;
    if (definition == null) throw AgentToolFailure('未知 Agent 工具：$name');
    switch (name) {
      case 'search_records':
        final query = _requiredString(arguments, 'query');
        final results = await runtime.searchRecords(query);
        return (
          text: jsonEncode([
            for (final result in results)
              {
                'id': result.id,
                'title': result.title,
                'body': result.body,
                'occurredAt': result.occurredAt,
              },
          ]),
          sources: results,
          confirmationId: null,
        );
      case 'get_record':
        final id = _requiredString(arguments, 'id');
        final result = await runtime.getRecord(id);
        if (result == null) throw const AgentToolFailure('记录不存在或未允许 Agent 参考。');
        return (
          text: jsonEncode({
            'id': result.id,
            'title': result.title,
            'body': result.body,
            'occurredAt': result.occurredAt,
          }),
          sources: [result],
          confirmationId: null,
        );
      case 'propose_memory':
        final sourceId = _requiredString(arguments, 'sourceId');
        final text = _requiredString(arguments, 'text');
        final confirmationId = await runtime.createToolConfirmation(
          threadId: threadId,
          messageId: messageId,
          toolName: name,
          arguments: arguments,
          operationId: operationId,
        );
        return (
          text: jsonEncode({
            'status': 'waiting_for_user',
            'confirmationId': confirmationId,
            'sourceId': sourceId,
            'text': text,
          }),
          sources: <AgentRecordResult>[],
          confirmationId: confirmationId,
        );
      case 'create_task':
        final title = _requiredString(arguments, 'title');
        final rawSteps = arguments['steps'];
        if (rawSteps is! List || rawSteps.any((item) => item is! String)) {
          throw const AgentToolFailure('create_task.steps 必须是字符串数组。');
        }
        if (rawSteps.isEmpty) throw const AgentToolFailure('任务至少需要一个步骤。');
        final confirmationId = await runtime.createToolConfirmation(
          threadId: threadId,
          messageId: messageId,
          toolName: name,
          arguments: arguments,
          operationId: operationId,
        );
        return (
          text: jsonEncode({
            'status': 'waiting_for_user',
            'confirmationId': confirmationId,
            'title': title,
            'steps': rawSteps,
          }),
          sources: <AgentRecordResult>[],
          confirmationId: confirmationId,
        );
    }
    throw AgentToolFailure('工具未实现：$name');
  }

  static String _requiredString(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value is! String || value.trim().isEmpty) {
      throw AgentToolFailure('工具参数 $key 必须是非空字符串。');
    }
    return value.trim();
  }
}
