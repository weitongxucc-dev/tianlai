import 'dart:convert';

enum AgentThreadKind {
  general,
  object,
  source,
  task;

  static AgentThreadKind parse(String value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () => throw FormatException('未知 Agent 会话类型：$value'),
  );
}

enum AgentMessageRole {
  user,
  assistant,
  system,
  tool;

  static AgentMessageRole parse(String value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () => throw FormatException('未知 Agent 消息角色：$value'),
  );
}

enum AgentInputType {
  text,
  voice,
  image,
  link,
  file;

  static AgentInputType parse(String value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () => throw FormatException('未知 Agent 输入类型：$value'),
  );
}

enum AgentMessageStatus {
  waiting,
  processing,
  done,
  failed,
  cancelled;

  static AgentMessageStatus parse(String value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () => throw FormatException('未知 Agent 消息状态：$value'),
  );
}

enum AgentCitationKind {
  localRecord,
  localMemory;

  String get storageName => switch (this) {
    AgentCitationKind.localRecord => 'local_record',
    AgentCitationKind.localMemory => 'local_memory',
  };

  static AgentCitationKind parse(String value) => switch (value) {
    'local_record' => AgentCitationKind.localRecord,
    'local_memory' => AgentCitationKind.localMemory,
    _ => throw FormatException('未知 Agent 来源类型：$value'),
  };
}

enum AgentMemoryProposalStatus {
  pending,
  confirmed,
  rejected,
  cancelled;

  static AgentMemoryProposalStatus parse(String value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () => throw FormatException('未知记忆提议状态：$value'),
  );
}

enum AgentTaskStatus {
  pending,
  running,
  waitingForUser,
  paused,
  succeeded,
  partiallyCompleted,
  failed,
  cancelled;

  static AgentTaskStatus parse(String value) => switch (value) {
    'waiting_for_user' => AgentTaskStatus.waitingForUser,
    'partially_completed' => AgentTaskStatus.partiallyCompleted,
    _ => values.firstWhere(
      (item) => item.name == value,
      orElse: () => throw FormatException('未知 Agent 任务状态：$value'),
    ),
  };

  String get storageName => switch (this) {
    AgentTaskStatus.waitingForUser => 'waiting_for_user',
    AgentTaskStatus.partiallyCompleted => 'partially_completed',
    _ => name,
  };
}

enum AgentTaskStepStatus {
  pending,
  running,
  succeeded,
  failed,
  cancelled;

  static AgentTaskStepStatus parse(String value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () => throw FormatException('未知 Agent 任务步骤状态：$value'),
  );
}

typedef AgentCitation = ({
  String id,
  AgentCitationKind kind,
  String sourceId,
  int sourceRevision,
  int? parentRevision,
  String title,
  String locator,
  String excerpt,
  bool valid,
});

typedef AgentThread = ({
  String id,
  AgentThreadKind kind,
  String? contextId,
  String? title,
  DateTime createdAt,
  DateTime updatedAt,
});

typedef AgentMessage = ({
  String id,
  String threadId,
  String? replyTo,
  AgentMessageRole role,
  AgentInputType inputType,
  String text,
  String contextJson,
  String? provider,
  String? error,
  AgentMessageStatus status,
  DateTime createdAt,
  List<AgentCitation> citations,
});

typedef AgentMemoryProposal = ({
  String id,
  String? threadId,
  String? messageId,
  String sourceId,
  int sourceRevision,
  int? parentRevision,
  String text,
  String type,
  AgentMemoryProposalStatus status,
  DateTime createdAt,
  DateTime updatedAt,
});

typedef AgentTask = ({
  String id,
  String? threadId,
  String title,
  String inputJson,
  AgentTaskStatus status,
  int currentStep,
  String? error,
  String? resultJson,
  DateTime createdAt,
  DateTime updatedAt,
});

/// The specific next step a person reviewed, never a request for whatever
/// step happens to be next by the time a button press arrives.
typedef ReviewedTaskStep = ({String id, int version, AgentTaskStatus status});

typedef AgentTaskStep = ({
  String id,
  String taskId,
  int position,
  String title,
  AgentTaskStepStatus status,
  String? inputJson,
  String? resultJson,
  String operationId,
  DateTime updatedAt,
});

typedef AgentRecordResult = ({
  String id,
  int revision,
  int? parentRevision,
  String title,
  String body,
  int occurredAt,
});

typedef AgentToolConfirmation = ({
  String id,
  String threadId,
  String? messageId,
  String toolName,
  String argumentsJson,
  String operationId,
  String status,
  String? resultJson,
  DateTime createdAt,
  DateTime updatedAt,
});

extension AgentMessageDetails on AgentMessage {
  List<Map<String, Object?>> get artifacts {
    try {
      final decoded = jsonDecode(contextJson);
      if (decoded is! Map) return const [];
      final raw = decoded['artifacts'];
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map) Map<String, Object?>.from(item),
      ];
    } on FormatException {
      return const [];
    }
  }
}

extension AgentToolConfirmationDetails on AgentToolConfirmation {
  Map<String, Object?> get parsedArguments {
    try {
      final decoded = jsonDecode(argumentsJson);
      if (decoded is Map) return Map<String, Object?>.from(decoded);
    } on FormatException {
      return const {};
    }
    return const {};
  }

  String? get taskTitle {
    if (toolName != 'create_task') return null;
    final title = parsedArguments['title'];
    if (title is String && title.trim().isNotEmpty) return title.trim();
    return null;
  }

  String? get draftTitle {
    if (toolName != 'draft_growth_fragment' &&
        toolName != 'propose_weekly_review') {
      return null;
    }
    final title = parsedArguments['title'];
    if (title is String && title.trim().isNotEmpty) return title.trim();
    return null;
  }

  String? get resultId {
    if (resultJson case final json?) {
      try {
        if (jsonDecode(json) case {'id': final String id}) return id;
      } on FormatException {
        return null;
      }
    }
    return null;
  }
}

typedef AgentRunAudit = ({
  String id,
  String scope,
  String? messageId,
  String? toolCallId,
  String operationId,
  String provider,
  String status,
  int inputChars,
  int outputChars,
  int inputBudget,
  int outputBudget,
  int toolResultChars,
  int toolResultBudget,
  int retryCount,
  int? durationMs,
  String? failureReason,
  String? fallbackReason,
  String? cancelReason,
  DateTime createdAt,
  DateTime updatedAt,
});
