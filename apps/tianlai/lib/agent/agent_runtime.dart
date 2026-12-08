import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../ai/ai_config_device.dart';
import '../ai/ai_services.dart'
    show defaultDeepseekBaseUrl, defaultDeepseekPolishModel;
import '../ai/ai_services.dart';
import '../companion/companion_memory.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_tools.dart';

/// 本地 Agent 的持久化运行时。
///
/// 模型和连接器通过较小的边界接入这里。会话、引用、记忆提议和任务
/// 先落库，再交给上层处理，应用重启不会丢失已完成的阶段。
class AgentRuntime {
  AgentRuntime(this.repository, {this.provider});

  final RecordRepository repository;
  final AgentProvider? provider;
  Database get database => repository.database;
  AgentToolRegistry get toolRegistry => AgentToolRegistry(this);

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE agent_threads (
      id TEXT PRIMARY KEY, kind TEXT NOT NULL, context_id TEXT,
      title TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
      archived INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE INDEX agent_threads_recent
      ON agent_threads(archived, updated_at DESC)''');
    await db.execute('''CREATE TABLE agent_messages (
      id TEXT PRIMARY KEY, thread_id TEXT NOT NULL REFERENCES agent_threads(id),
      reply_to TEXT UNIQUE REFERENCES agent_messages(id),
      role TEXT NOT NULL, input_type TEXT NOT NULL, text TEXT NOT NULL,
      context_json TEXT NOT NULL DEFAULT '{}', provider TEXT, error TEXT,
      status TEXT NOT NULL, created_at INTEGER NOT NULL)''');
    await db.execute('''CREATE INDEX agent_messages_thread
      ON agent_messages(thread_id, created_at, id)''');
    await db.execute('''CREATE TABLE agent_citations (
      id TEXT PRIMARY KEY, message_id TEXT NOT NULL REFERENCES agent_messages(id),
      kind TEXT NOT NULL, source_id TEXT NOT NULL, source_revision INTEGER NOT NULL,
      parent_revision INTEGER, title TEXT NOT NULL, locator TEXT NOT NULL,
      excerpt TEXT NOT NULL, created_at INTEGER NOT NULL)''');
    await db.execute('''CREATE INDEX agent_citations_message
      ON agent_citations(message_id)''');
    await db.execute('''CREATE TABLE agent_memory_proposals (
      id TEXT PRIMARY KEY, thread_id TEXT REFERENCES agent_threads(id),
      message_id TEXT REFERENCES agent_messages(id), source_id TEXT NOT NULL,
      source_revision INTEGER NOT NULL, parent_revision INTEGER, text TEXT NOT NULL,
      type TEXT NOT NULL, status TEXT NOT NULL, created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await db.execute('''CREATE INDEX agent_memory_proposals_status
      ON agent_memory_proposals(status, updated_at DESC)''');
    await db.execute('''CREATE TABLE agent_tasks (
      id TEXT PRIMARY KEY, thread_id TEXT REFERENCES agent_threads(id),
      title TEXT NOT NULL, input_json TEXT NOT NULL, status TEXT NOT NULL,
      current_step INTEGER NOT NULL DEFAULT 0, error TEXT, result_json TEXT,
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''');
    await db.execute('''CREATE INDEX agent_tasks_status
      ON agent_tasks(status, updated_at DESC)''');
    await db.execute('''CREATE TABLE agent_task_steps (
      id TEXT PRIMARY KEY, task_id TEXT NOT NULL REFERENCES agent_tasks(id),
      position INTEGER NOT NULL, title TEXT NOT NULL, status TEXT NOT NULL,
      input_json TEXT, result_json TEXT, operation_id TEXT NOT NULL UNIQUE,
      updated_at INTEGER NOT NULL, UNIQUE(task_id, position))''');
    await createToolSchema(db);
    await createAuditSchema(db);
  }

  static Future<void> createToolSchema(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS agent_tool_calls (
      id TEXT PRIMARY KEY, message_id TEXT REFERENCES agent_messages(id),
      tool_call_id TEXT NOT NULL, tool_name TEXT NOT NULL,
      arguments_json TEXT NOT NULL, result_json TEXT, status TEXT NOT NULL,
      operation_id TEXT NOT NULL UNIQUE, created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS agent_tool_confirmations (
      id TEXT PRIMARY KEY, thread_id TEXT NOT NULL REFERENCES agent_threads(id),
      message_id TEXT REFERENCES agent_messages(id), tool_name TEXT NOT NULL,
      arguments_json TEXT NOT NULL, operation_id TEXT NOT NULL UNIQUE,
      status TEXT NOT NULL, result_json TEXT, created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await db.execute(
      '''CREATE INDEX IF NOT EXISTS agent_tool_confirmations_pending
      ON agent_tool_confirmations(status, updated_at DESC)''',
    );
  }

  static Future<void> createAuditSchema(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS agent_run_audits (
      id TEXT PRIMARY KEY, scope TEXT NOT NULL,
      message_id TEXT REFERENCES agent_messages(id),
      tool_call_id TEXT REFERENCES agent_tool_calls(id),
      operation_id TEXT NOT NULL UNIQUE, provider TEXT NOT NULL,
      status TEXT NOT NULL, input_chars INTEGER NOT NULL DEFAULT 0,
      output_chars INTEGER NOT NULL DEFAULT 0,
      input_budget INTEGER NOT NULL DEFAULT 0,
      output_budget INTEGER NOT NULL DEFAULT 0,
      tool_result_chars INTEGER NOT NULL DEFAULT 0,
      tool_result_budget INTEGER NOT NULL DEFAULT 0,
      retry_count INTEGER NOT NULL DEFAULT 0,
      duration_ms INTEGER, failure_reason TEXT, fallback_reason TEXT,
      cancel_reason TEXT, created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await db.execute('''CREATE INDEX IF NOT EXISTS agent_run_audits_message
      ON agent_run_audits(message_id, created_at)''');
  }

  Future<AgentThread> generalThread() async {
    final rows = await database.query(
      'agent_threads',
      where: 'kind = ? AND context_id IS NULL AND archived = 0',
      whereArgs: [AgentThreadKind.general.name],
      orderBy: 'updated_at DESC, id',
      limit: 1,
    );
    if (rows.isNotEmpty) return _thread(rows.single);
    return createThread(kind: AgentThreadKind.general);
  }

  Future<AgentThread> createThread({
    required AgentThreadKind kind,
    String? contextId,
    String? title,
  }) async {
    if (kind == AgentThreadKind.general && contextId != null) {
      throw const RecordConflict('综合会话不能绑定对象。');
    }
    if (kind != AgentThreadKind.general && contextId == null) {
      throw const RecordConflict('对象会话需要绑定对象。');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final thread = {
      'id': const Uuid().v4(),
      'kind': kind.name,
      'context_id': contextId,
      'title': title?.trim().isEmpty == true ? null : title?.trim(),
      'created_at': now,
      'updated_at': now,
      'archived': 0,
    };
    await database.insert('agent_threads', thread);
    return _thread(thread);
  }

  /// 返回陪伴首页需要展示的运行状态，不读取或扩展任何资料范围。
  Future<({String name, bool configured})> availability() async {
    final selected = provider ?? await _configuredProvider();
    return (name: selected.name, configured: selected.configured);
  }

  Future<List<AgentThread>> threads({bool includeArchived = false}) async {
    final rows = await database.query(
      'agent_threads',
      where: includeArchived ? null : 'archived = 0',
      orderBy: 'updated_at DESC, id',
    );
    return rows.map(_thread).toList();
  }

  Future<void> archiveThread(String id) async {
    final count = await database.update(
      'agent_threads',
      {'archived': 1, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ? AND archived = 0',
      whereArgs: [id],
    );
    if (count != 1) throw const RecordConflict('会话不存在或已经归档。');
  }

  Future<String> send(
    String threadId,
    String text, {
    AgentInputType inputType = AgentInputType.text,
  }) async {
    final value = text.trim();
    if (value.isEmpty) throw const RecordConflict('请输入要发送的内容。');
    final thread = await _threadRow(threadId);
    final id = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.transaction((txn) async {
      await txn.insert('agent_messages', {
        'id': id,
        'thread_id': threadId,
        'role': AgentMessageRole.user.name,
        'input_type': inputType.name,
        'text': value,
        'context_json': jsonEncode({
          'kind': thread['kind'],
          'contextId': thread['context_id'],
          'inputType': inputType.name,
          if (inputType == AgentInputType.voice)
            'transcriptionSource': 'platform_dictation',
        }),
        'status': AgentMessageStatus.waiting.name,
        'created_at': now,
      });
      await txn.update(
        'agent_threads',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [threadId],
      );
    });
    return id;
  }

  /// 用本地授权记录完成一个可恢复的首轮回答。
  ///
  /// 该路径不调用网络模型。结果只保存引用和当时的摘录，读取时再次校验
  /// 记录版本与 AI 权限，因此改写或撤权后会显示来源失效。
  Future<String> answerLocally(
    String userMessageId, {
    String? notice,
    String? fallbackReason,
    String? auditOperationId,
  }) async {
    final user = await _messageRow(userMessageId);
    if (user['role'] != AgentMessageRole.user.name) {
      throw const RecordConflict('只能处理用户消息。');
    }
    if (user['status'] == AgentMessageStatus.done.name) {
      final rows = await database.query(
        'agent_messages',
        columns: ['id'],
        where: 'reply_to = ?',
        whereArgs: [userMessageId],
        limit: 1,
      );
      if (rows.isNotEmpty) return rows.single['id'] as String;
    }
    final thread = await _threadRow(user['thread_id'] as String);
    final contextId = thread['context_id'] as String?;
    final claimed = await database.update(
      'agent_messages',
      {'status': AgentMessageStatus.processing.name},
      where: 'id = ? AND status IN (?, ?, ?)',
      whereArgs: [
        userMessageId,
        AgentMessageStatus.waiting.name,
        AgentMessageStatus.failed.name,
        AgentMessageStatus.cancelled.name,
      ],
    );
    if (claimed == 0) {
      final reply = await database.query(
        'agent_messages',
        columns: ['id'],
        where: 'reply_to = ?',
        whereArgs: [userMessageId],
        limit: 1,
      );
      if (reply.isNotEmpty) return reply.single['id'] as String;
      throw const RecordConflict('这条消息正在处理中，请稍后重试。');
    }
    final auditId = await _startAudit(
      scope: 'request',
      operationId: auditOperationId ?? 'local:$userMessageId',
      messageId: userMessageId,
      provider: 'local-v1',
      inputChars: (user['text'] as String).length,
      inputBudget: 24000,
      outputBudget: 0,
      toolResultBudget: 0,
      fallbackReason: fallbackReason,
    );
    final stopwatch = Stopwatch()..start();
    final cancelledAssistant = await _cancelledAssistant(userMessageId);
    try {
      final matches = await _findLocalRecords(
        user['text'] as String,
        contextId: contextId,
      );
      final assistantId =
          cancelledAssistant?['id'] as String? ?? const Uuid().v4();
      final now = DateTime.now().millisecondsSinceEpoch;
      final answer = matches.isEmpty
          ? '我在当前允许参考的资料里没有找到可核对的内容。你可以换一个关键词，或告诉我想查看的记录。'
          : matches.map((match) => match.excerpt).join('\n\n');
      await database.transaction((txn) async {
        if (cancelledAssistant == null) {
          await txn.insert('agent_messages', {
            'id': assistantId,
            'thread_id': user['thread_id'],
            'reply_to': userMessageId,
            'role': AgentMessageRole.assistant.name,
            'input_type': AgentInputType.text.name,
            'text': answer,
            'context_json': jsonEncode({
              'kind': thread['kind'],
              'contextId': thread['context_id'],
            }),
            'provider': 'local-v1',
            'error': notice,
            'status': AgentMessageStatus.done.name,
            'created_at': now,
          });
        } else {
          await txn.delete(
            'agent_citations',
            where: 'message_id = ?',
            whereArgs: [assistantId],
          );
          await txn.update(
            'agent_messages',
            {
              'text': answer,
              'provider': 'local-v1',
              'error': notice,
              'status': AgentMessageStatus.done.name,
            },
            where: 'id = ?',
            whereArgs: [assistantId],
          );
        }
        for (final match in matches) {
          await txn.insert('agent_citations', {
            'id': const Uuid().v4(),
            'message_id': assistantId,
            'kind': AgentCitationKind.localRecord.storageName,
            'source_id': match.id,
            'source_revision': match.revision,
            'parent_revision': match.parentRevision,
            'title': match.title,
            'locator': 'entry:${match.id}',
            'excerpt': match.excerpt,
            'created_at': now,
          });
        }
        await txn.update(
          'agent_messages',
          {'status': AgentMessageStatus.done.name},
          where: 'id = ?',
          whereArgs: [userMessageId],
        );
        await txn.update(
          'agent_threads',
          {'updated_at': now},
          where: 'id = ?',
          whereArgs: [user['thread_id']],
        );
      });
      await _finishAudit(
        auditId,
        status: 'succeeded',
        outputChars: answer.length,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return assistantId;
    } catch (error) {
      await _finishAudit(
        auditId,
        status: 'failed',
        durationMs: stopwatch.elapsedMilliseconds,
        failureReason: '$error',
      );
      await database.update(
        'agent_messages',
        {'status': AgentMessageStatus.failed.name, 'error': '本地资料检索失败'},
        where: 'id = ? AND status = ?',
        whereArgs: [userMessageId, AgentMessageStatus.processing.name],
      );
      rethrow;
    }
  }

  Future<String> answer(
    String userMessageId, {
    AgentProvider? overrideProvider,
    AgentCancellationToken? cancellation,
    bool stream = false,
    void Function(String delta)? onDelta,
  }) async {
    final selected =
        overrideProvider ?? provider ?? await _configuredProvider();
    if (!selected.configured) {
      return answerLocally(
        userMessageId,
        fallbackReason: '${selected.name}: 未配置',
      );
    }
    final user = await _messageRow(userMessageId);
    if (user['role'] != AgentMessageRole.user.name) {
      throw const RecordConflict('只能处理用户消息。');
    }
    final claimed = await database.update(
      'agent_messages',
      {'status': AgentMessageStatus.processing.name, 'provider': selected.name},
      where: 'id = ? AND status IN (?, ?, ?)',
      whereArgs: [
        userMessageId,
        AgentMessageStatus.waiting.name,
        AgentMessageStatus.failed.name,
        AgentMessageStatus.cancelled.name,
      ],
    );
    if (claimed == 0) {
      final existing = await database.query(
        'agent_messages',
        columns: ['id'],
        where: 'reply_to = ?',
        whereArgs: [userMessageId],
        limit: 1,
      );
      if (existing.isNotEmpty) return existing.single['id'] as String;
      throw const RecordConflict('这条消息正在处理中，请稍后重试。');
    }
    String? streamingAssistantId;
    final cancelledAssistant = await _cancelledAssistant(userMessageId);
    final reusableAssistantId = cancelledAssistant?['id'] as String?;
    String? auditId;
    final stopwatch = Stopwatch()..start();
    var retryCount = 0;
    var toolResultChars = 0;
    try {
      final thread = await _threadRow(user['thread_id'] as String);
      final providerMessages = await _providerHistory(
        user['thread_id'] as String,
        userMessageId,
      );
      auditId = await _startAudit(
        scope: 'request',
        operationId: 'request:$userMessageId',
        messageId: userMessageId,
        provider: selected.name,
        inputChars: _messageCharacters(providerMessages),
        inputBudget: selected.inputCharacterLimit,
        outputBudget: selected.outputTokenLimit,
        toolResultBudget: selected.toolResultCharacterLimit,
      );
      final sources = <AgentRecordResult>[];
      if (cancellation?.cancelled == true) {
        throw const AgentProviderCancelled();
      }
      if (stream) {
        streamingAssistantId = await _beginStreamingAssistant(
          threadId: user['thread_id'] as String,
          provider: selected.name,
          replyTo: userMessageId,
          existingId: reusableAssistantId,
        );
      }
      var response = stream
          ? await _streamProviderResponse(
              selected,
              providerMessages,
              toolRegistry.providerTools,
              cancellation: cancellation,
              assistantId: streamingAssistantId!,
              onDelta: onDelta,
              onRetry: () => retryCount++,
            )
          : await selected.complete(
              messages: providerMessages,
              tools: toolRegistry.providerTools,
              cancellation: cancellation,
              onRetry: () => retryCount++,
            );
      for (var round = 0; round < 3 && response.toolCalls.isNotEmpty; round++) {
        providerMessages.add({
          'role': 'assistant',
          'content': response.content,
          'tool_calls': [
            for (final call in response.toolCalls)
              {
                'id': call.id,
                'type': 'function',
                'function': {
                  'name': call.name,
                  'arguments': jsonEncode(call.arguments),
                },
              },
          ],
        });
        for (final call in response.toolCalls) {
          final operationId = '$userMessageId:${call.id}';
          final previous = await _toolCall(operationId);
          String resultText;
          AgentToolResult? result;
          var status = 'succeeded';
          String? toolCallRowId;
          final toolStopwatch = Stopwatch()..start();
          if (previous != null) {
            resultText = previous['result_json'] as String? ?? '';
            toolCallRowId = previous['id'] as String;
            status = previous['status'] as String? ?? status;
          } else {
            try {
              result = await toolRegistry.execute(
                name: call.name,
                arguments: call.arguments,
                threadId: thread['id'] as String,
                messageId: userMessageId,
                operationId: operationId,
              );
              resultText = result.text;
              sources.addAll(result.sources);
            } catch (error) {
              status = 'failed';
              resultText = jsonEncode({'error': '$error'});
            }
            toolCallRowId = await _saveToolCall(
              messageId: userMessageId,
              call: call,
              operationId: operationId,
              result: resultText,
              status: status,
            );
          }
          toolResultChars += resultText.length;
          final toolAuditId = await _startAudit(
            scope: 'tool',
            operationId: operationId,
            messageId: userMessageId,
            toolCallId: toolCallRowId,
            provider: selected.name,
            inputChars: jsonEncode(call.arguments).length,
            inputBudget: selected.inputCharacterLimit,
            outputBudget: selected.outputTokenLimit,
            toolResultBudget: selected.toolResultCharacterLimit,
          );
          await _finishAudit(
            toolAuditId,
            status: result?.confirmationId == null
                ? status
                : 'waiting_for_confirmation',
            outputChars: resultText.length,
            toolResultChars: resultText.length,
            durationMs: toolStopwatch.elapsedMilliseconds,
          );
          if (resultText.length > selected.toolResultCharacterLimit) {
            resultText =
                '${resultText.substring(0, selected.toolResultCharacterLimit)}…';
          }
          providerMessages.add({
            'role': 'tool',
            'tool_call_id': call.id,
            'content': resultText,
          });
        }
        response = await selected.complete(
          messages: providerMessages,
          tools: toolRegistry.providerTools,
          cancellation: cancellation,
          onRetry: () => retryCount++,
        );
      }
      final answerText = response.content?.trim();
      if (answerText == null || answerText.isEmpty) {
        throw const AgentProviderFailure('模型没有返回可显示的文字。');
      }
      final savedId = await _saveProviderAnswer(
        userMessageId: userMessageId,
        threadId: user['thread_id'] as String,
        provider: selected.name,
        text: answerText,
        sources: sources,
        replyTo: userMessageId,
        assistantId: streamingAssistantId ?? reusableAssistantId,
      );
      await _finishAudit(
        auditId,
        status: 'succeeded',
        inputChars: _messageCharacters(providerMessages),
        outputChars: answerText.length,
        toolResultChars: toolResultChars,
        retryCount: retryCount,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return savedId;
    } catch (error) {
      if (error is AgentProviderCancelled) {
        await _finishAudit(
          auditId,
          status: 'cancelled',
          retryCount: retryCount,
          durationMs: stopwatch.elapsedMilliseconds,
          cancelReason: error.toString(),
        );
        await _markStreamingCancelled(streamingAssistantId, userMessageId);
        rethrow;
      }
      await _finishAudit(
        auditId,
        status: 'failed',
        retryCount: retryCount,
        durationMs: stopwatch.elapsedMilliseconds,
        failureReason: '$error',
      );
      await _discardStreamingAssistant(streamingAssistantId);
      await database.update(
        'agent_messages',
        {'status': AgentMessageStatus.failed.name, 'error': '$error'},
        where: 'id = ? AND status = ?',
        whereArgs: [userMessageId, AgentMessageStatus.processing.name],
      );
      return answerLocally(
        userMessageId,
        notice: '${selected.name} 暂时不可用，已改用本地资料。',
        fallbackReason: '${selected.name}: $error',
        auditOperationId: 'fallback:$userMessageId:${const Uuid().v4()}',
      );
    }
  }

  Future<AgentProvider> _configuredProvider() async {
    try {
      final config = await AiConfigDevice.read();
      return DeepSeekAgentProvider(
        apiKey: config.deepseekApiKey,
        model: config.deepseekPolishModel,
        baseUrl: config.deepseekBaseUrl,
      );
    } catch (_) {
      // Pure Dart tests and non-Flutter callers have no MethodChannel binding.
      // Treat that environment as offline and preserve the local path.
      return DeepSeekAgentProvider(
        apiKey: null,
        model: defaultDeepseekPolishModel,
        baseUrl: defaultDeepseekBaseUrl,
      );
    }
  }

  Future<List<Map<String, Object?>>> _providerHistory(
    String threadId,
    String currentMessageId,
  ) async {
    final rows = await database.query(
      'agent_messages',
      where: 'thread_id = ? AND id != ? AND role IN (?, ?)',
      whereArgs: [
        threadId,
        currentMessageId,
        AgentMessageRole.user.name,
        AgentMessageRole.assistant.name,
      ],
      orderBy: 'created_at, id',
      limit: 20,
    );
    return [
      {
        'role': 'system',
        'content': '你是天籁之声的个人 Agent。保持助手身份，不冒充亲人。需要资料时使用提供的本地工具，只根据工具返回的来源回答。',
      },
      for (final row in rows)
        {'role': row['role'] as String, 'content': row['text'] as String},
      {
        'role': 'user',
        'content': (await _messageRow(currentMessageId))['text'] as String,
      },
    ];
  }

  Future<Map<String, Object?>?> _toolCall(String operationId) async {
    final rows = await database.query(
      'agent_tool_calls',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<Map<String, Object?>?> _cancelledAssistant(
    String userMessageId,
  ) async {
    final rows = await database.query(
      'agent_messages',
      where: 'reply_to = ? AND role = ? AND status = ?',
      whereArgs: [
        userMessageId,
        AgentMessageRole.assistant.name,
        AgentMessageStatus.cancelled.name,
      ],
      orderBy: 'created_at DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<List<AgentRunAudit>> audits({String? messageId}) async {
    final rows = await database.query(
      'agent_run_audits',
      where: messageId == null ? null : 'message_id = ?',
      whereArgs: messageId == null ? null : [messageId],
      orderBy: 'created_at, id',
    );
    return rows.map(_audit).toList();
  }

  Future<String> _startAudit({
    required String scope,
    required String operationId,
    required String provider,
    required int inputChars,
    required int inputBudget,
    required int outputBudget,
    required int toolResultBudget,
    String? messageId,
    String? toolCallId,
    String? fallbackReason,
  }) async {
    final existing = await database.query(
      'agent_run_audits',
      columns: ['id', 'status'],
      where: 'operation_id = ?',
      whereArgs: [operationId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final row = existing.single;
      if (row['status'] == 'cancelled' || row['status'] == 'failed') {
        await database.update(
          'agent_run_audits',
          {
            'status': 'processing',
            'failure_reason': null,
            'fallback_reason': fallbackReason,
            'cancel_reason': null,
            'duration_ms': null,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
      return row['id'] as String;
    }
    final id = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.insert('agent_run_audits', {
      'id': id,
      'scope': scope,
      'message_id': messageId,
      'tool_call_id': toolCallId,
      'operation_id': operationId,
      'provider': provider,
      'status': 'processing',
      'input_chars': inputChars,
      'output_chars': 0,
      'input_budget': inputBudget,
      'output_budget': outputBudget,
      'tool_result_chars': 0,
      'tool_result_budget': toolResultBudget,
      'retry_count': 0,
      'duration_ms': null,
      'failure_reason': null,
      'fallback_reason': fallbackReason,
      'cancel_reason': null,
      'created_at': now,
      'updated_at': now,
    });
    return id;
  }

  Future<void> _finishAudit(
    String? id, {
    required String status,
    int? inputChars,
    int? outputChars,
    int? toolResultChars,
    int? retryCount,
    int? durationMs,
    String? failureReason,
    String? fallbackReason,
    String? cancelReason,
  }) async {
    if (id == null) return;
    await database.update(
      'agent_run_audits',
      {
        'status': status,
        if (inputChars case final value?) 'input_chars': value,
        if (outputChars case final value?) 'output_chars': value,
        if (toolResultChars case final value?) 'tool_result_chars': value,
        if (retryCount case final value?) 'retry_count': value,
        if (durationMs case final value?) 'duration_ms': value,
        if (failureReason case final value?) 'failure_reason': value,
        if (fallbackReason case final value?) 'fallback_reason': value,
        if (cancelReason case final value?) 'cancel_reason': value,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  int _messageCharacters(List<Map<String, Object?>> messages) => messages.fold(
    0,
    (total, message) =>
        total +
        (message['content'] is String
            ? (message['content'] as String).length
            : 0),
  );

  Future<String> _saveToolCall({
    required String messageId,
    required AgentProviderToolCall call,
    required String operationId,
    required String result,
    required String status,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = const Uuid().v4();
    await database.insert('agent_tool_calls', {
      'id': id,
      'message_id': messageId,
      'tool_call_id': call.id,
      'tool_name': call.name,
      'arguments_json': jsonEncode(call.arguments),
      'result_json': result,
      'status': status,
      'operation_id': operationId,
      'created_at': now,
      'updated_at': now,
    });
    return id;
  }

  Future<String> _saveProviderAnswer({
    required String userMessageId,
    required String threadId,
    required String provider,
    required String text,
    required List<AgentRecordResult> sources,
    String? replyTo,
    String? assistantId,
  }) async {
    final savedId = assistantId ?? const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.transaction((txn) async {
      if (assistantId == null) {
        await txn.insert('agent_messages', {
          'id': savedId,
          'thread_id': threadId,
          'reply_to': replyTo,
          'role': AgentMessageRole.assistant.name,
          'input_type': AgentInputType.text.name,
          'text': text,
          'context_json': jsonEncode({'kind': 'general'}),
          'provider': provider,
          'status': AgentMessageStatus.done.name,
          'created_at': now,
        });
      } else {
        await txn.update(
          'agent_messages',
          {
            'text': text,
            'reply_to': replyTo,
            'provider': provider,
            'status': AgentMessageStatus.done.name,
            'error': null,
          },
          where: 'id = ?',
          whereArgs: [assistantId],
        );
      }
      for (final source in sources.take(5)) {
        await txn.insert('agent_citations', {
          'id': const Uuid().v4(),
          'message_id': savedId,
          'kind': AgentCitationKind.localRecord.storageName,
          'source_id': source.id,
          'source_revision': source.revision,
          'parent_revision': source.parentRevision,
          'title': source.title,
          'locator': 'entry:${source.id}',
          'excerpt': '《${source.title}》\n${source.body}',
          'created_at': now,
        });
      }
      await txn.update(
        'agent_messages',
        {'status': AgentMessageStatus.done.name, 'error': null},
        where: 'id = ? AND status = ?',
        whereArgs: [userMessageId, AgentMessageStatus.processing.name],
      );
      await txn.update(
        'agent_threads',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [threadId],
      );
    });
    return savedId;
  }

  Future<String> _beginStreamingAssistant({
    required String threadId,
    required String provider,
    required String replyTo,
    String? existingId,
  }) async {
    final id = existingId ?? const Uuid().v4();
    if (existingId == null) {
      await database.insert('agent_messages', {
        'id': id,
        'thread_id': threadId,
        'reply_to': replyTo,
        'role': AgentMessageRole.assistant.name,
        'input_type': AgentInputType.text.name,
        'text': '',
        'context_json': jsonEncode({'kind': 'general', 'streaming': true}),
        'provider': provider,
        'status': AgentMessageStatus.processing.name,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    } else {
      await database.update(
        'agent_messages',
        {
          'text': '',
          'reply_to': replyTo,
          'provider': provider,
          'status': AgentMessageStatus.processing.name,
          'error': null,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [id, AgentMessageStatus.cancelled.name],
      );
    }
    return id;
  }

  Future<AgentProviderResponse> _streamProviderResponse(
    AgentProvider selected,
    List<Map<String, Object?>> messages,
    List<Map<String, Object?>> tools, {
    required AgentCancellationToken? cancellation,
    required String assistantId,
    void Function(String delta)? onDelta,
    void Function()? onRetry,
  }) async {
    final text = StringBuffer();
    AgentProviderResponse? response;
    await for (final event in selected.stream(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    )) {
      if (event.delta case final delta?) {
        text.write(delta);
        onDelta?.call(delta);
        await database.update(
          'agent_messages',
          {
            'text': text.toString(),
            'status': AgentMessageStatus.processing.name,
          },
          where: 'id = ? AND status = ?',
          whereArgs: [assistantId, AgentMessageStatus.processing.name],
        );
      }
      if (event.response case final completed?) response = completed;
    }
    if (response == null) {
      throw const AgentProviderFailure('流式 Provider 没有返回完整结果。');
    }
    return response;
  }

  Future<void> _discardStreamingAssistant(String? id) async {
    if (id == null) return;
    await database.delete('agent_messages', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> _markStreamingCancelled(String? id, String userMessageId) async {
    await database.update(
      'agent_messages',
      {'status': AgentMessageStatus.cancelled.name, 'error': '请求已取消'},
      where: 'id = ? AND status = ?',
      whereArgs: [id, AgentMessageStatus.processing.name],
    );
    await database.update(
      'agent_messages',
      {'status': AgentMessageStatus.cancelled.name, 'error': '请求已取消'},
      where: 'id = ? AND status = ?',
      whereArgs: [userMessageId, AgentMessageStatus.processing.name],
    );
  }

  Future<List<AgentMessage>> messages(String threadId) async {
    await _requireThread(threadId);
    final rows = await database.query(
      'agent_messages',
      where: 'thread_id = ?',
      whereArgs: [threadId],
      orderBy: 'created_at, id',
    );
    return [for (final row in rows) await _message(row)];
  }

  /// 应用重启后，未形成回复的处理中消息重新进入可执行状态。
  Future<void> recoverInterruptedMessages() async {
    await database.update(
      'agent_messages',
      {'status': AgentMessageStatus.waiting.name, 'error': null},
      where: 'status = ?',
      whereArgs: [AgentMessageStatus.processing.name],
    );
  }

  Future<List<AgentRecordResult>> searchRecords(String query) async => [
    for (final item in await _findLocalRecords(query))
      (
        id: item.id,
        revision: item.revision,
        parentRevision: item.parentRevision,
        title: item.title,
        body: item.body,
        occurredAt: item.occurredAt,
      ),
  ];

  Future<AgentRecordResult?> getRecord(String id) async {
    final source = await _sourceOnIfAllowed(id);
    if (source == null) return null;
    final rows = await database.query(
      'entries',
      columns: ['id', 'revision', 'parent_id', 'title', 'body', 'occurred_at'],
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (
      id: source.id,
      revision: source.revision,
      parentRevision: source.parentRevision,
      title: row['title'] as String,
      body: row['body'] as String,
      occurredAt: row['occurred_at'] as int,
    );
  }

  Future<String> createToolConfirmation({
    required String threadId,
    String? messageId,
    required String toolName,
    required Map<String, Object?> arguments,
    required String operationId,
  }) async {
    await _requireThread(threadId);
    final existing = await database.query(
      'agent_tool_confirmations',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    if (existing.isNotEmpty) return existing.single['id'] as String;
    final id = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.insert('agent_tool_confirmations', {
      'id': id,
      'thread_id': threadId,
      'message_id': messageId,
      'tool_name': toolName,
      'arguments_json': jsonEncode(arguments),
      'operation_id': operationId,
      'status': 'pending',
      'created_at': now,
      'updated_at': now,
    });
    return id;
  }

  Future<List<AgentToolConfirmation>> toolConfirmations({
    bool pendingOnly = false,
  }) async {
    final rows = await database.query(
      'agent_tool_confirmations',
      where: pendingOnly ? 'status = ?' : null,
      whereArgs: pendingOnly ? ['pending'] : null,
      orderBy: 'updated_at DESC, id',
    );
    return rows.map(_confirmation).toList();
  }

  Future<void> confirmTool(String id) async {
    final rows = await database.query(
      'agent_tool_confirmations',
      where: 'id = ? AND status = ?',
      whereArgs: [id, 'pending'],
    );
    if (rows.isEmpty) throw const RecordConflict('工具确认已处理或不存在。');
    final row = rows.single;
    final claimed = await database.update(
      'agent_tool_confirmations',
      {
        'status': 'running',
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ? AND status = ?',
      whereArgs: [id, 'pending'],
    );
    if (claimed != 1) throw const RecordConflict('工具确认已被其他操作领取。');
    final arguments = jsonDecode(row['arguments_json'] as String);
    try {
      if (arguments is! Map) throw const RecordConflict('工具确认参数已损坏。');
      final values = Map<String, Object?>.from(arguments);
      final result = switch (row['tool_name']) {
        'create_task' => await _confirmCreateTask(row, values),
        'propose_memory' => await _confirmProposeMemory(row, values),
        _ => throw const RecordConflict('不支持确认这个工具。'),
      };
      final resultJson = jsonEncode({'id': result});
      await database.update(
        'agent_tool_confirmations',
        {
          'status': 'confirmed',
          'result_json': resultJson,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [id, 'running'],
      );
      await _resumeAfterToolConfirmation(row, resultJson);
    } catch (error) {
      await database.update(
        'agent_tool_confirmations',
        {
          'status': 'failed',
          'result_json': jsonEncode({'error': '$error'}),
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [id, 'running'],
      );
      rethrow;
    }
  }

  Future<String> _confirmCreateTask(
    Map<String, Object?> row,
    Map<String, Object?> values,
  ) async {
    final title = values['title'];
    final steps = values['steps'];
    if (title is! String ||
        steps is! List ||
        steps.any((item) => item is! String)) {
      throw const RecordConflict('任务确认参数无效。');
    }
    return createTask(
      title: title,
      steps: [for (final step in steps) step as String],
      threadId: row['thread_id'] as String,
    );
  }

  Future<String> _confirmProposeMemory(
    Map<String, Object?> row,
    Map<String, Object?> values,
  ) async {
    final sourceId = values['sourceId'];
    final text = values['text'];
    if (sourceId is! String || text is! String) {
      throw const RecordConflict('记忆确认参数无效。');
    }
    return proposeMemory(
      sourceId: sourceId,
      text: text,
      type: values['type'] as String? ?? 'fact',
      threadId: row['thread_id'] as String,
      messageId: row['message_id'] as String?,
    );
  }

  Future<void> _resumeAfterToolConfirmation(
    Map<String, Object?> confirmation,
    String resultJson,
  ) async {
    final operationId = confirmation['operation_id'] as String;
    final toolCall = await _toolCall(operationId);
    final messageId = confirmation['message_id'] as String?;
    if (toolCall == null || messageId == null) return;
    await database.update(
      'agent_tool_calls',
      {
        'status': 'confirmed',
        'result_json': resultJson,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    final selected = provider ?? await _configuredProvider();
    if (!selected.configured) return;
    final history = await _providerHistory(
      confirmation['thread_id'] as String,
      messageId,
    );
    final arguments = jsonDecode(toolCall['arguments_json'] as String);
    if (arguments is! Map) return;
    history.add({
      'role': 'assistant',
      'content': null,
      'tool_calls': [
        {
          'id': toolCall['tool_call_id'],
          'type': 'function',
          'function': {
            'name': toolCall['tool_name'],
            'arguments': jsonEncode(arguments),
          },
        },
      ],
    });
    history.add({
      'role': 'tool',
      'tool_call_id': toolCall['tool_call_id'],
      'content': resultJson,
    });
    final response = await selected.complete(
      messages: history,
      tools: toolRegistry.providerTools,
    );
    final text = response.content?.trim();
    if (text == null || text.isEmpty) return;
    await _saveProviderAnswer(
      userMessageId: messageId,
      threadId: confirmation['thread_id'] as String,
      provider: selected.name,
      text: text,
      sources: const [],
      replyTo: null,
    );
  }

  Future<void> undoToolConfirmation(String id) async {
    await database.transaction((txn) async {
      final rows = await txn.query(
        'agent_tool_confirmations',
        where: 'id = ? AND status = ?',
        whereArgs: [id, 'confirmed'],
      );
      if (rows.isEmpty) throw const RecordConflict('这项操作已变更，请重新核对。');
      final confirmation = _confirmation(rows.single);
      final resultId = confirmation.resultId;
      if (resultId == null) throw const RecordConflict('找不到这项操作的结果。');
      final now = DateTime.now().millisecondsSinceEpoch;
      switch (confirmation.toolName) {
        case 'create_task':
          final count = await txn.rawUpdate(
            '''UPDATE agent_tasks
            SET status = ?, updated_at = ?
            WHERE id = ? AND status IN (?, ?) AND NOT EXISTS (
              SELECT 1 FROM agent_task_steps WHERE task_id = ? AND status <> ?
            )''',
            [
              AgentTaskStatus.cancelled.storageName,
              now,
              resultId,
              AgentTaskStatus.pending.storageName,
              AgentTaskStatus.paused.storageName,
              resultId,
              AgentTaskStepStatus.pending.name,
            ],
          );
          if (count != 1) throw const RecordConflict('任务已开始或已变更，请从任务中查看。');
        case 'propose_memory':
          final count = await txn.update(
            'agent_memory_proposals',
            {
              'status': AgentMemoryProposalStatus.cancelled.name,
              'updated_at': now,
            },
            where: 'id = ? AND status IN (?, ?)',
            whereArgs: [
              resultId,
              AgentMemoryProposalStatus.pending.name,
              AgentMemoryProposalStatus.rejected.name,
            ],
          );
          if (count != 1) throw const RecordConflict('提议已处理，请在记忆中查看。');
        default:
          throw const RecordConflict('这项操作无法撤销。');
      }
      await txn.update(
        'agent_tool_confirmations',
        {'status': 'reverted', 'updated_at': now},
        where: 'id = ?',
        whereArgs: [id],
      );
      await txn.update(
        'agent_tool_calls',
        {'status': 'reverted', 'updated_at': now},
        where: 'operation_id = ?',
        whereArgs: [confirmation.operationId],
      );
    });
    repository.notifyChanged();
  }

  Future<void> rejectTool(String id) async {
    final count = await database.update(
      'agent_tool_confirmations',
      {
        'status': 'rejected',
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ? AND status = ?',
      whereArgs: [id, 'pending'],
    );
    if (count != 1) throw const RecordConflict('工具确认已处理或不存在。');
  }

  Future<String> proposeMemory({
    required String sourceId,
    required String text,
    String type = 'fact',
    String? threadId,
    String? messageId,
  }) async {
    final value = text.trim();
    if (value.isEmpty) throw const RecordConflict('记忆提议不能为空。');
    final source = await _sourceOn(database, sourceId);
    if (threadId != null) await _requireThread(threadId);
    if (messageId != null) await _messageRow(messageId);
    final id = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.insert('agent_memory_proposals', {
      'id': id,
      'thread_id': threadId,
      'message_id': messageId,
      'source_id': source.id,
      'source_revision': source.revision,
      'parent_revision': source.parentRevision,
      'text': value,
      'type': type,
      'status': AgentMemoryProposalStatus.pending.name,
      'created_at': now,
      'updated_at': now,
    });
    repository.notifyChanged();
    return id;
  }

  Future<List<AgentMemoryProposal>> memoryProposals({
    AgentMemoryProposalStatus? status,
  }) async {
    final rows = await database.query(
      'agent_memory_proposals',
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status.name],
      orderBy: 'updated_at DESC, id',
    );
    return rows.map(_proposal).toList();
  }

  Future<AgentRecordResult?> memoryProposalSource(
    AgentMemoryProposal proposal,
  ) async {
    final source = await getRecord(proposal.sourceId);
    if (source?.revision != proposal.sourceRevision ||
        source?.parentRevision != proposal.parentRevision) {
      return null;
    }
    return source;
  }

  Future<void> confirmMemory(String proposalId, {String? editedText}) async {
    await database.transaction((txn) async {
      final rows = await txn.query(
        'agent_memory_proposals',
        where: 'id = ? AND status = ?',
        whereArgs: [proposalId, AgentMemoryProposalStatus.pending.name],
      );
      if (rows.isEmpty) throw const RecordConflict('记忆提议已处理或不存在。');
      final row = rows.single;
      final source = (
        id: row['source_id'] as String,
        revision: row['source_revision'] as int,
        parentRevision: row['parent_revision'] as int?,
      );
      await CompanionMemoryStore.confirmOn(
        database: txn,
        source: source,
        text: editedText ?? row['text'] as String,
        newId: proposalId,
      );
      final count = await txn.update(
        'agent_memory_proposals',
        {
          'status': AgentMemoryProposalStatus.confirmed.name,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [proposalId, AgentMemoryProposalStatus.pending.name],
      );
      if (count != 1) throw const RecordConflict('记忆提议已被其他操作处理。');
    });
    repository.notifyChanged();
  }

  Future<void> rejectMemory(String proposalId) async {
    await _moveMemoryProposal(
      database,
      proposalId,
      from: AgentMemoryProposalStatus.pending,
      to: AgentMemoryProposalStatus.rejected,
    );
    repository.notifyChanged();
  }

  Future<void> restoreMemoryProposal(String proposalId) async {
    await _moveMemoryProposal(
      database,
      proposalId,
      from: AgentMemoryProposalStatus.rejected,
      to: AgentMemoryProposalStatus.pending,
    );
    repository.notifyChanged();
  }

  Future<void> withdrawMemory(String proposalId) async {
    await database.transaction((txn) async {
      await _moveMemoryProposal(
        txn,
        proposalId,
        from: AgentMemoryProposalStatus.confirmed,
        to: AgentMemoryProposalStatus.cancelled,
      );
      await CompanionMemoryStore.stopByIdOn(txn, proposalId);
    });
    repository.notifyChanged();
  }

  Future<void> _moveMemoryProposal(
    DatabaseExecutor db,
    String id, {
    required AgentMemoryProposalStatus from,
    required AgentMemoryProposalStatus to,
  }) async {
    final count = await db.update(
      'agent_memory_proposals',
      {'status': to.name, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ? AND status = ?',
      whereArgs: [id, from.name],
    );
    if (count != 1) throw const RecordConflict('记忆提议已变更，请重新核对。');
  }

  Future<String> createTask({
    required String title,
    required List<String> steps,
    Map<String, Object?> input = const {},
    String? threadId,
  }) async {
    final cleanTitle = title.trim();
    final cleanSteps = [for (final step in steps) step.trim()]
      ..removeWhere((step) => step.isEmpty);
    if (cleanTitle.isEmpty || cleanSteps.isEmpty) {
      throw const RecordConflict('任务需要标题和至少一个步骤。');
    }
    if (threadId != null) await _requireThread(threadId);
    final taskId = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.transaction((txn) async {
      await txn.insert('agent_tasks', {
        'id': taskId,
        'thread_id': threadId,
        'title': cleanTitle,
        'input_json': jsonEncode(input),
        'status': AgentTaskStatus.pending.storageName,
        'current_step': 0,
        'created_at': now,
        'updated_at': now,
      });
      for (var index = 0; index < cleanSteps.length; index++) {
        await txn.insert('agent_task_steps', {
          'id': const Uuid().v4(),
          'task_id': taskId,
          'position': index,
          'title': cleanSteps[index],
          'status': AgentTaskStepStatus.pending.name,
          'operation_id': '$taskId:$index',
          'updated_at': now,
        });
      }
    });
    return taskId;
  }

  Future<List<AgentTask>> tasks({bool includeFinished = true}) async {
    final rows = await database.query(
      'agent_tasks',
      where: includeFinished ? null : 'status NOT IN (?, ?)',
      whereArgs: includeFinished
          ? null
          : [
              AgentTaskStatus.succeeded.storageName,
              AgentTaskStatus.cancelled.storageName,
            ],
      orderBy: 'updated_at DESC, id',
    );
    return rows.map(_task).toList();
  }

  Future<AgentTask> task(String id) async {
    final rows = await database.query(
      'agent_tasks',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw const RecordConflict('任务不存在。');
    return _task(rows.single);
  }

  Future<List<AgentTaskStep>> taskSteps(String taskId) async {
    final rows = await database.query(
      'agent_task_steps',
      where: 'task_id = ?',
      whereArgs: [taskId],
      orderBy: 'position, id',
    );
    return rows.map(_step).toList();
  }

  /// 领取一个步骤。步骤状态先落库，应用在处理期间退出后可以恢复为待执行。
  Future<AgentTaskStep?> claimNextStep(String taskId) async {
    return database.transaction((txn) async {
      final taskRows = await txn.query(
        'agent_tasks',
        where: 'id = ?',
        whereArgs: [taskId],
      );
      if (taskRows.isEmpty) throw const RecordConflict('任务不存在。');
      final task = taskRows.single;
      final status = AgentTaskStatus.parse(task['status'] as String);
      if ({
        AgentTaskStatus.cancelled,
        AgentTaskStatus.succeeded,
      }.contains(status)) {
        return null;
      }
      final rows = await txn.query(
        'agent_task_steps',
        where: 'task_id = ? AND status = ?',
        whereArgs: [taskId, AgentTaskStepStatus.pending.name],
        orderBy: 'position, id',
        limit: 1,
      );
      if (rows.isEmpty) {
        await txn.update(
          'agent_tasks',
          {
            'status': AgentTaskStatus.succeeded.storageName,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [taskId],
        );
        return null;
      }
      final row = rows.single;
      final now = DateTime.now().millisecondsSinceEpoch;
      await txn.update(
        'agent_task_steps',
        {'status': AgentTaskStepStatus.running.name, 'updated_at': now},
        where: 'id = ? AND status = ?',
        whereArgs: [row['id'], AgentTaskStepStatus.pending.name],
      );
      await txn.update(
        'agent_tasks',
        {
          'status': AgentTaskStatus.running.storageName,
          'current_step': row['position'],
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [taskId],
      );
      return _step({...row, 'status': AgentTaskStepStatus.running.name});
    });
  }

  Future<void> completeStep(
    String taskId,
    String stepId, {
    required String resultJson,
    bool success = true,
  }) async {
    await database.transaction((txn) async {
      final rows = await txn.query(
        'agent_task_steps',
        where: 'id = ? AND task_id = ?',
        whereArgs: [stepId, taskId],
      );
      if (rows.isEmpty) throw const RecordConflict('任务步骤不存在。');
      final step = rows.single;
      final old = AgentTaskStepStatus.parse(step['status'] as String);
      if (old == AgentTaskStepStatus.succeeded) return;
      if (old != AgentTaskStepStatus.running) {
        throw const RecordConflict('只能完成正在执行的任务步骤。');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final status = success
          ? AgentTaskStepStatus.succeeded
          : AgentTaskStepStatus.failed;
      await txn.update(
        'agent_task_steps',
        {'status': status.name, 'result_json': resultJson, 'updated_at': now},
        where: 'id = ? AND status = ?',
        whereArgs: [stepId, AgentTaskStepStatus.running.name],
      );
      final next = success
          ? await txn.query(
              'agent_task_steps',
              where: 'task_id = ? AND status = ?',
              whereArgs: [taskId, AgentTaskStepStatus.pending.name],
              orderBy: 'position, id',
              limit: 1,
            )
          : const <Map<String, Object?>>[];
      await txn.update(
        'agent_tasks',
        {
          'status': success
              ? (next.isEmpty
                    ? AgentTaskStatus.succeeded.storageName
                    : AgentTaskStatus.pending.storageName)
              : AgentTaskStatus.failed.storageName,
          'current_step': step['position'],
          'result_json': success && next.isEmpty ? resultJson : null,
          'error': success ? null : resultJson,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [taskId],
      );
    });
  }

  Future<void> pauseTask(String taskId) async {
    await database.transaction((txn) async {
      final rows = await txn.query(
        'agent_tasks',
        columns: ['status'],
        where: 'id = ?',
        whereArgs: [taskId],
      );
      if (rows.isEmpty) throw const RecordConflict('任务不存在。');
      final current = AgentTaskStatus.parse(rows.single['status'] as String);
      if (!{
        AgentTaskStatus.pending,
        AgentTaskStatus.running,
        AgentTaskStatus.waitingForUser,
      }.contains(current)) {
        throw const RecordConflict('任务当前状态不允许暂停。');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await txn.update(
        'agent_task_steps',
        {'status': AgentTaskStepStatus.pending.name, 'updated_at': now},
        where: 'task_id = ? AND status = ?',
        whereArgs: [taskId, AgentTaskStepStatus.running.name],
      );
      await txn.update(
        'agent_tasks',
        {'status': AgentTaskStatus.paused.storageName, 'updated_at': now},
        where: 'id = ? AND status = ?',
        whereArgs: [taskId, current.storageName],
      );
    });
  }

  Future<void> resumeTask(String taskId) => _setTaskStatus(
    taskId,
    AgentTaskStatus.pending,
    allowed: {AgentTaskStatus.paused},
  );

  Future<void> cancelTask(String taskId) => _setTaskStatus(
    taskId,
    AgentTaskStatus.cancelled,
    allowed: {
      AgentTaskStatus.pending,
      AgentTaskStatus.running,
      AgentTaskStatus.waitingForUser,
      AgentTaskStatus.paused,
      AgentTaskStatus.failed,
    },
  );

  /// 启动时把未完成的内存步骤重新放回待执行，已成功步骤保持不变。
  Future<void> recoverInterruptedTasks() async {
    await database.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await txn.update(
        'agent_task_steps',
        {'status': AgentTaskStepStatus.pending.name, 'updated_at': now},
        where: 'status = ?',
        whereArgs: [AgentTaskStepStatus.running.name],
      );
      await txn.update(
        'agent_tasks',
        {'status': AgentTaskStatus.pending.storageName, 'updated_at': now},
        where: 'status = ?',
        whereArgs: [AgentTaskStatus.running.storageName],
      );
    });
  }

  Future<void> _setTaskStatus(
    String taskId,
    AgentTaskStatus next, {
    required Set<AgentTaskStatus> allowed,
  }) async {
    final rows = await database.query(
      'agent_tasks',
      columns: ['status'],
      where: 'id = ?',
      whereArgs: [taskId],
    );
    if (rows.isEmpty) throw const RecordConflict('任务不存在。');
    final current = AgentTaskStatus.parse(rows.single['status'] as String);
    if (!allowed.contains(current)) {
      throw const RecordConflict('任务当前状态不允许这个操作。');
    }
    await database.update(
      'agent_tasks',
      {
        'status': next.storageName,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ? AND status = ?',
      whereArgs: [taskId, current.storageName],
    );
  }

  Future<List<_LocalMatch>> _findLocalRecords(
    String query, {
    String? contextId,
  }) async {
    if (contextId != null) {
      final source = await _sourceOn(database, contextId);
      final rows = await database.query(
        'entries',
        columns: [
          'id',
          'revision',
          'parent_id',
          'title',
          'body',
          'occurred_at',
        ],
        where: 'id = ?',
        whereArgs: [contextId],
      );
      return rows.isEmpty ? const [] : [_match(source, rows.single)];
    }
    final value = query.trim();
    final rows = await database.rawQuery(
      '''SELECT e.id, e.revision, e.parent_id, e.title, e.body, e.occurred_at,
        p.revision AS parent_revision
      FROM entries e LEFT JOIN entries p ON p.id = e.parent_id
      WHERE e.allow_ai = 1 AND (e.parent_id IS NULL OR p.allow_ai = 1)
        AND (instr(lower(e.title), lower(?)) > 0 OR instr(lower(e.body), lower(?)) > 0)
      ORDER BY e.occurred_at DESC, e.id LIMIT 5''',
      [value, value],
    );
    return [
      for (final row in rows)
        _match((
          id: row['id'] as String,
          revision: row['revision'] as int,
          parentRevision: row['parent_revision'] as int?,
        ), row),
    ];
  }

  Future<MemorySource> _sourceOn(DatabaseExecutor db, String id) =>
      CompanionMemoryStore.sourceOn(db, id);

  Future<MemorySource?> _sourceOnIfAllowed(String id) async {
    try {
      return await _sourceOn(database, id);
    } on RecordConflict {
      return null;
    }
  }

  _LocalMatch _match(MemorySource source, Map<String, Object?> row) {
    final title = row['title'] as String;
    final body = row['body'] as String;
    final label = title.trim().isEmpty ? '记录' : title.trim();
    return _LocalMatch(
      id: source.id,
      revision: source.revision,
      parentRevision: source.parentRevision,
      title: label,
      body: body,
      occurredAt: row['occurred_at'] as int,
      excerpt: '《$label》\n$body',
    );
  }

  Future<Map<String, Object?>> _requireThread(String id) => _threadRow(id);

  Future<Map<String, Object?>> _threadRow(String id) async {
    final rows = await database.query(
      'agent_threads',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw const RecordConflict('Agent 会话不存在。');
    return rows.single;
  }

  Future<Map<String, Object?>> _messageRow(String id) async {
    final rows = await database.query(
      'agent_messages',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw const RecordConflict('Agent 消息不存在。');
    return rows.single;
  }

  Future<AgentMessage> _message(Map<String, Object?> row) async {
    final citations = await database.query(
      'agent_citations',
      where: 'message_id = ?',
      whereArgs: [row['id']],
      orderBy: 'created_at, id',
    );
    return (
      id: row['id'] as String,
      threadId: row['thread_id'] as String,
      replyTo: row['reply_to'] as String?,
      role: AgentMessageRole.parse(row['role'] as String),
      inputType: AgentInputType.parse(row['input_type'] as String),
      text: row['text'] as String,
      contextJson: row['context_json'] as String? ?? '{}',
      provider: row['provider'] as String?,
      error: row['error'] as String?,
      status: AgentMessageStatus.parse(row['status'] as String),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      citations: [for (final citation in citations) await _citation(citation)],
    );
  }

  Future<AgentCitation> _citation(Map<String, Object?> row) async {
    var valid = false;
    try {
      final source = await _sourceOn(database, row['source_id'] as String);
      valid =
          source.revision == row['source_revision'] &&
          source.parentRevision == row['parent_revision'];
    } on RecordConflict {
      valid = false;
    }
    return (
      id: row['id'] as String,
      kind: AgentCitationKind.parse(row['kind'] as String),
      sourceId: row['source_id'] as String,
      sourceRevision: row['source_revision'] as int,
      parentRevision: row['parent_revision'] as int?,
      title: row['title'] as String,
      locator: row['locator'] as String,
      excerpt: row['excerpt'] as String,
      valid: valid,
    );
  }

  AgentThread _thread(Map<String, Object?> row) => (
    id: row['id'] as String,
    kind: AgentThreadKind.parse(row['kind'] as String),
    contextId: row['context_id'] as String?,
    title: row['title'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  AgentMemoryProposal _proposal(Map<String, Object?> row) => (
    id: row['id'] as String,
    threadId: row['thread_id'] as String?,
    messageId: row['message_id'] as String?,
    sourceId: row['source_id'] as String,
    sourceRevision: row['source_revision'] as int,
    parentRevision: row['parent_revision'] as int?,
    text: row['text'] as String,
    type: row['type'] as String,
    status: AgentMemoryProposalStatus.parse(row['status'] as String),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  AgentTask _task(Map<String, Object?> row) => (
    id: row['id'] as String,
    threadId: row['thread_id'] as String?,
    title: row['title'] as String,
    inputJson: row['input_json'] as String,
    status: AgentTaskStatus.parse(row['status'] as String),
    currentStep: row['current_step'] as int,
    error: row['error'] as String?,
    resultJson: row['result_json'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  AgentTaskStep _step(Map<String, Object?> row) => (
    id: row['id'] as String,
    taskId: row['task_id'] as String,
    position: row['position'] as int,
    title: row['title'] as String,
    status: AgentTaskStepStatus.parse(row['status'] as String),
    inputJson: row['input_json'] as String?,
    resultJson: row['result_json'] as String?,
    operationId: row['operation_id'] as String,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  AgentToolConfirmation _confirmation(Map<String, Object?> row) => (
    id: row['id'] as String,
    threadId: row['thread_id'] as String,
    messageId: row['message_id'] as String?,
    toolName: row['tool_name'] as String,
    argumentsJson: row['arguments_json'] as String,
    operationId: row['operation_id'] as String,
    status: row['status'] as String,
    resultJson: row['result_json'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  AgentRunAudit _audit(Map<String, Object?> row) => (
    id: row['id'] as String,
    scope: row['scope'] as String,
    messageId: row['message_id'] as String?,
    toolCallId: row['tool_call_id'] as String?,
    operationId: row['operation_id'] as String,
    provider: row['provider'] as String,
    status: row['status'] as String,
    inputChars: row['input_chars'] as int,
    outputChars: row['output_chars'] as int,
    inputBudget: row['input_budget'] as int,
    outputBudget: row['output_budget'] as int,
    toolResultChars: row['tool_result_chars'] as int,
    toolResultBudget: row['tool_result_budget'] as int,
    retryCount: row['retry_count'] as int,
    durationMs: row['duration_ms'] as int?,
    failureReason: row['failure_reason'] as String?,
    fallbackReason: row['fallback_reason'] as String?,
    cancelReason: row['cancel_reason'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );
}

class _LocalMatch {
  const _LocalMatch({
    required this.id,
    required this.revision,
    required this.parentRevision,
    required this.title,
    required this.body,
    required this.occurredAt,
    required this.excerpt,
  });

  final String id;
  final int revision;
  final int? parentRevision;
  final String title;
  final String body;
  final int occurredAt;
  final String excerpt;
}
