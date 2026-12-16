import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../ai/ai_services.dart';

typedef AgentProviderToolCall = ({
  String id,
  String name,
  Map<String, Object?> arguments,
});

typedef AgentProviderResponse = ({
  String? content,
  List<AgentProviderToolCall> toolCalls,
});

typedef AgentProviderStreamEvent = ({
  String? delta,
  AgentProviderResponse? response,
});

class AgentCancellationToken {
  bool cancelled = false;
}

class AgentProviderCancelled extends AgentProviderFailure {
  const AgentProviderCancelled() : super('Agent 请求已取消。');
}

abstract interface class AgentProvider {
  String get name;
  bool get configured;
  int get inputCharacterLimit => 24000;
  int get outputTokenLimit => 1024;
  int get toolResultCharacterLimit => 8000;

  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  });

  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    yield (
      delta: null,
      response: await complete(
        messages: messages,
        tools: tools,
        cancellation: cancellation,
        onRetry: onRetry,
      ),
    );
  }
}

class AgentProviderFailure implements Exception {
  const AgentProviderFailure(this.message, {this.cause, this.statusCode});

  final int? statusCode;

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

class FakeAgentProvider implements AgentProvider {
  FakeAgentProvider(this._responses, {this.name = 'fake-agent'});

  final List<AgentProviderResponse> _responses;
  @override
  final String name;
  var _index = 0;

  @override
  bool get configured => true;

  @override
  int get inputCharacterLimit => 24000;

  @override
  int get outputTokenLimit => 1024;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    if (cancellation?.cancelled == true) throw const AgentProviderCancelled();
    if (_index >= _responses.length) {
      throw const AgentProviderFailure('Fake Agent Provider 没有更多响应。');
    }
    return _responses[_index++];
  }

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    final response = await complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
    if (response.content case final content?) {
      for (final character in content.split('')) {
        if (cancellation?.cancelled == true) {
          throw const AgentProviderCancelled();
        }
        yield (delta: character, response: null);
      }
    }
    yield (delta: null, response: response);
  }
}

/// OpenAI 兼容协议的统一 Agent Provider，供 MiniMax（主用）与 DeepSeek（备用）共用。
///
/// 关键严谨性保障：
/// - 正确派生 `/v1/chat/completions` 端点并支持完整地址覆盖；
/// - 裁剪上下文时永远保留首条 `system` 提示与最后一条 `user` 消息，
///   并将 `assistant(tool_calls)` 与对应 `tool` 结果作为原子组整体保留或丢弃；
/// - 流式与非流式工具参数解析均做严格异常收口，防止断流或空参数抛出裸异常。
class OpenAiCompatibleAgentProvider implements AgentProvider {
  OpenAiCompatibleAgentProvider({
    required this.name,
    required this.apiKey,
    required this.model,
    required this.baseUrl,
    this.endpointOverride,
    this.isCurrent,
    HttpClient? client,
    this.timeout = const Duration(seconds: 30),
    this.maxInputCharacters = 24000,
    this.maxOutputTokens = 1024,
    this.maxRetries = 1,
    this.extraPayload = const {},
  }) : _client = client;

  @override
  final String name;
  final String? apiKey;
  final String model;
  final String baseUrl;
  final String? endpointOverride;
  final bool Function()? isCurrent;

  void _checkActive(
    AgentCancellationToken? cancellation, [
    HttpClientRequest? request,
  ]) {
    if (cancellation?.cancelled == true || isCurrent?.call() == false) {
      request?.abort();
      throw const AgentProviderCancelled();
    }
  }

  final HttpClient? _client;
  final Duration timeout;
  final int maxInputCharacters;
  final int maxOutputTokens;
  final int maxRetries;
  final Map<String, Object?> extraPayload;

  @override
  int get inputCharacterLimit => maxInputCharacters;

  @override
  int get outputTokenLimit => maxOutputTokens;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  bool get configured => apiKey?.trim().isNotEmpty ?? false;

  String get endpoint {
    final explicit = endpointOverride?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final trimmed = baseUrl.trim();
    final base = trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    if (base.endsWith('/chat/completions')) return base;
    return base.endsWith('/v1')
        ? '$base/chat/completions'
        : '$base/v1/chat/completions';
  }

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      _checkActive(cancellation);
      try {
        return await _completeOnce(
          messages: messages,
          tools: tools,
          cancellation: cancellation,
        );
      } on AgentProviderCancelled {
        rethrow;
      } on AgentProviderFailure catch (failure) {
        _checkActive(cancellation);
        if (attempt == maxRetries ||
            const {401, 402, 403}.contains(failure.statusCode)) {
          rethrow;
        }
        onRetry?.call();
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    throw AgentProviderFailure('$name 未返回结果。');
  }

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    final key = apiKey?.trim();
    if (key == null || key.isEmpty) {
      throw AgentProviderFailure('$name 尚未配置。');
    }
    final ownClient = _client == null;
    final client = _client ?? HttpClient();
    try {
      _checkActive(cancellation);
      final request = await client
          .postUrl(Uri.parse(endpoint))
          .timeout(timeout);
      _checkActive(cancellation, request);
      request.followRedirects = false;
      request.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $key');
      request.write(
        jsonEncode({
          'model': model,
          'messages': limitProviderMessages(messages, maxInputCharacters),
          if (tools.isNotEmpty) 'tools': tools,
          'tool_choice': tools.isEmpty ? 'none' : 'auto',
          ...extraPayload,
          'max_tokens': maxOutputTokens,
          'stream': true,
        }),
      );
      final response = await request.close().timeout(timeout);
      _checkActive(cancellation);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AgentProviderFailure(
          '$name 请求失败（${response.statusCode}）。',
          statusCode: response.statusCode,
        );
      }
      final content = StringBuffer();
      final calls = <int, ({String id, String name, String arguments})>{};
      var done = false;
      await for (final line
          in response
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .timeout(timeout)) {
        _checkActive(cancellation);
        if (line.startsWith('event:') && line.substring(6).trim() == 'error') {
          throw AgentProviderFailure('$name 流式请求失败。');
        }
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload == '[DONE]') {
          done = true;
          break;
        }
        if (payload.isEmpty) continue;
        final Object? decoded;
        try {
          decoded = jsonDecode(payload);
        } on FormatException catch (error) {
          throw AgentProviderFailure('$name 流式响应无法解析。', cause: error);
        }
        final choice = _firstChoice(decoded, streaming: true);
        final delta = choice?['delta'];
        if (delta is! Map) continue;
        final text = delta['content'];
        if (text is String && text.isNotEmpty) {
          content.write(text);
          yield (delta: text, response: null);
        }
        final rawCalls = delta['tool_calls'];
        if (rawCalls is List) {
          for (final raw in rawCalls) {
            if (raw is! Map) continue;
            final index = raw['index'] as int? ?? calls.length;
            final old = calls[index] ?? (id: '', name: '', arguments: '');
            final function = raw['function'];
            calls[index] = (
              id: old.id + (raw['id'] as String? ?? ''),
              name:
                  old.name +
                  (function is Map ? function['name'] as String? ?? '' : ''),
              arguments:
                  old.arguments +
                  (function is Map
                      ? function['arguments'] as String? ?? ''
                      : ''),
            );
          }
        }
      }
      _checkActive(cancellation);
      // 可解析的参数也可能只是中途断开的前缀，收到结束标志后才能交给运行时。
      if (!done) throw AgentProviderFailure('$name 流式响应提前结束。');
      final orderedIndexes = calls.keys.toList()..sort();
      final parsedCalls = <AgentProviderToolCall>[];
      for (final index in orderedIndexes) {
        final call = calls[index]!;
        if (call.name.trim().isEmpty) continue;
        parsedCalls.add((
          id: call.id.isEmpty ? 'stream-call-$index' : call.id,
          name: call.name,
          arguments: _decodeToolArguments(call.arguments),
        ));
      }
      yield (
        delta: null,
        response: (
          content: content.isEmpty ? null : cleanModelText(content.toString()),
          toolCalls: parsedCalls,
        ),
      );
    } on AgentProviderCancelled {
      rethrow;
    } on AgentProviderFailure {
      rethrow;
    } on TimeoutException catch (error) {
      throw AgentProviderFailure('$name 请求超时。', cause: error);
    } on SocketException catch (error) {
      throw AgentProviderFailure('$name 网络不可用。', cause: error);
    } on HttpException catch (error) {
      throw AgentProviderFailure('$name 连接异常中断。', cause: error);
    } on FormatException catch (error) {
      throw AgentProviderFailure('$name 返回内容无法解析。', cause: error);
    } finally {
      if (ownClient) client.close(force: true);
    }
  }

  Future<AgentProviderResponse> _completeOnce({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
  }) async {
    final key = apiKey?.trim();
    if (key == null || key.isEmpty) {
      throw AgentProviderFailure('$name 尚未配置。');
    }
    final ownClient = _client == null;
    final client = _client ?? HttpClient();
    try {
      _checkActive(cancellation);
      final boundedMessages = limitProviderMessages(
        messages,
        maxInputCharacters,
      );
      final request = await client
          .postUrl(Uri.parse(endpoint))
          .timeout(timeout);
      _checkActive(cancellation, request);
      request.followRedirects = false;
      request.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $key');
      request.write(
        jsonEncode({
          'model': model,
          'messages': boundedMessages,
          if (tools.isNotEmpty) 'tools': tools,
          'tool_choice': tools.isEmpty ? 'none' : 'auto',
          ...extraPayload,
          'max_tokens': maxOutputTokens,
          'temperature': 0.2,
        }),
      );
      final response = await request.close().timeout(timeout);
      _checkActive(cancellation);
      final raw = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      _checkActive(cancellation);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AgentProviderFailure(
          '$name 请求失败（${response.statusCode}）。',
          statusCode: response.statusCode,
        );
      }
      final choice = _firstChoice(jsonDecode(raw), streaming: false);
      final message = choice?['message'];
      if (message is! Map) {
        throw AgentProviderFailure('$name 响应缺少 message。');
      }
      final calls = <AgentProviderToolCall>[];
      final rawCalls = message['tool_calls'];
      if (rawCalls is List) {
        for (final item in rawCalls) {
          if (item is! Map || item['function'] is! Map) continue;
          final function = item['function'] as Map;
          final toolName = function['name'];
          final arguments = function['arguments'];
          if (toolName is! String || toolName.trim().isEmpty) continue;
          final parsedArgs = arguments is Map
              ? Map<String, Object?>.from(arguments)
              : _decodeToolArguments(arguments is String ? arguments : '');
          calls.add((
            id: item['id'] as String? ?? 'call-${calls.length}',
            name: toolName,
            arguments: parsedArgs,
          ));
        }
      }
      final content = message['content'];
      return (
        content: content is String && content.trim().isNotEmpty
            ? cleanModelText(content)
            : null,
        toolCalls: calls,
      );
    } on AgentProviderCancelled {
      rethrow;
    } on AgentProviderFailure {
      rethrow;
    } on TimeoutException catch (error) {
      throw AgentProviderFailure('$name 请求超时。', cause: error);
    } on SocketException catch (error) {
      throw AgentProviderFailure('$name 网络不可用。', cause: error);
    } on HttpException catch (error) {
      throw AgentProviderFailure('$name 连接异常中断。', cause: error);
    } on FormatException catch (error) {
      throw AgentProviderFailure('$name 返回内容无法解析。', cause: error);
    } finally {
      if (ownClient) client.close(force: true);
    }
  }

  Map<String, Object?>? _firstChoice(
    Object? decoded, {
    required bool streaming,
  }) {
    if (decoded is! Map || decoded['error'] != null) {
      throw AgentProviderFailure('$name 未能完成请求。');
    }
    final choices = decoded['choices'];
    if (choices is! List) {
      throw AgentProviderFailure('$name 响应格式无效。');
    }
    // 部分兼容服务会单独发送用量统计帧。
    if (streaming && choices.isEmpty && decoded['usage'] is Map) return null;
    final choice = choices.isEmpty ? null : choices.first;
    if (choice is! Map<String, Object?>) {
      throw AgentProviderFailure('$name 没有返回候选结果。');
    }
    // 错误帧可能没有 delta。不要将服务端错误正文写入审计或回退提示。
    switch (choice['finish_reason']) {
      case null:
      case 'stop':
      case 'tool_calls':
        return choice;
      case 'length':
        throw AgentProviderFailure('$name 输出达到长度上限，结果不完整。');
      case 'content_filter':
        throw AgentProviderFailure('$name 输出被过滤。');
      default:
        throw AgentProviderFailure('$name 未正常完成回复。');
    }
  }

  Map<String, Object?> _decodeToolArguments(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return <String, Object?>{};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) {
        throw AgentProviderFailure('$name 工具参数不是 JSON 对象。');
      }
      return Map<String, Object?>.from(decoded);
    } on FormatException catch (error) {
      throw AgentProviderFailure('$name 工具参数无法解析。', cause: error);
    }
  }
}

/// MiniMax 主用对话与工具调用 Provider（兼容 OpenAI Chat Completions 协议）。
class MiniMaxAgentProvider extends OpenAiCompatibleAgentProvider {
  MiniMaxAgentProvider({
    required super.apiKey,
    super.model = defaultMinimaxPolishModel,
    super.baseUrl = defaultMinimaxBaseUrl,
    super.endpointOverride,
    super.isCurrent,
    super.client,
    super.timeout,
    super.maxInputCharacters,
    super.maxOutputTokens,
    super.maxRetries,
  }) : super(name: 'MiniMax');
}

/// DeepSeek 备用对话与工具调用 Provider。
class DeepSeekAgentProvider extends OpenAiCompatibleAgentProvider {
  DeepSeekAgentProvider({
    required super.apiKey,
    required super.model,
    super.baseUrl = defaultDeepseekBaseUrl,
    super.endpointOverride,
    super.isCurrent,
    super.client,
    super.timeout,
    super.maxInputCharacters,
    super.maxOutputTokens,
    super.maxRetries,
  }) : super(
         name: 'DeepSeek',
         extraPayload: const {
           'thinking': {'type': 'disabled'},
         },
       );
}

/// Only a newly reviewed request can go to the secondary service.
class FallbackAgentProvider implements AgentProvider {
  FallbackAgentProvider({
    required this.primary,
    required this.secondary,
    this.approveFallback,
  });

  final Future<bool> Function(List<Map<String, Object?>> messages)?
  approveFallback;

  Future<void> _review(
    List<Map<String, Object?>> messages,
    AgentCancellationToken? cancellation,
    Object? failure,
  ) async {
    void checkActive() {
      if (cancellation?.cancelled == true) throw const AgentProviderCancelled();
      for (final service in [primary, secondary]) {
        if (service is OpenAiCompatibleAgentProvider) {
          service._checkActive(cancellation);
        }
      }
    }

    checkActive();
    if (!secondary.configured ||
        approveFallback == null ||
        messages.any(
          (m) => m['role'] == 'tool' || m.containsKey('tool_calls'),
        )) {
      throw const AgentProviderFailure('未授权将本轮内容发送到备用服务。');
    }
    final approved = await approveFallback!(messages);
    checkActive();
    if (!approved) throw const AgentProviderFailure('已选择在本机处理。');
    final reason =
        failure is AgentProviderFailure && failure.message.contains('提前结束')
        ? '响应提前结束'
        : '不可用';
    lastFallbackReason = '${primary.name} $reason，经本次确认切换至 ${secondary.name}';
    lastActiveProviderName = secondary.name;
  }

  void _checkReply(AgentProviderResponse? reply) {
    if (reply != null && reply.toolCalls.isNotEmpty) {
      throw const AgentProviderFailure('本次仅授权备用服务回复文字。');
    }
  }

  final AgentProvider primary;
  final AgentProvider secondary;

  String? lastFallbackReason;
  String? lastActiveProviderName;

  @override
  String get name => lastActiveProviderName ?? primary.name;

  @override
  bool get configured => primary.configured || secondary.configured;

  @override
  int get inputCharacterLimit => primary.configured
      ? primary.inputCharacterLimit
      : secondary.inputCharacterLimit;

  @override
  int get outputTokenLimit => primary.configured
      ? primary.outputTokenLimit
      : secondary.outputTokenLimit;

  @override
  int get toolResultCharacterLimit => primary.configured
      ? primary.toolResultCharacterLimit
      : secondary.toolResultCharacterLimit;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    lastFallbackReason = null;
    lastActiveProviderName = null;
    Object? failure;
    if (primary.configured) {
      try {
        lastActiveProviderName = primary.name;
        return await primary.complete(
          messages: messages,
          tools: tools,
          cancellation: cancellation,
          onRetry: onRetry,
        );
      } on AgentProviderCancelled {
        rethrow;
      } catch (error) {
        if (!secondary.configured) rethrow;
        failure = error;
      }
    }
    await _review(messages, cancellation, failure);
    final reply = await secondary.complete(
      messages: messages,
      tools: const [],
      cancellation: cancellation,
      onRetry: onRetry,
    );
    _checkReply(reply);
    return reply;
  }

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    lastFallbackReason = null;
    lastActiveProviderName = null;
    Object? failure;
    if (primary.configured) {
      var emittedDelta = false;
      try {
        lastActiveProviderName = primary.name;
        await for (final event in primary.stream(
          messages: messages,
          tools: tools,
          cancellation: cancellation,
          onRetry: onRetry,
        )) {
          if (event.delta != null || event.response != null) {
            emittedDelta = true;
          }
          yield event;
        }
        return;
      } on AgentProviderCancelled {
        rethrow;
      } catch (error) {
        // 已经开始输出正文增量后不静默拼接第二个模型的内容，防止混杂回复。
        if (emittedDelta || !secondary.configured) rethrow;
        failure = error;
      }
    }
    await _review(messages, cancellation, failure);
    await for (final event in secondary.stream(
      messages: messages,
      tools: const [],
      cancellation: cancellation,
      onRetry: onRetry,
    )) {
      _checkReply(event.response);
      yield event;
    }
  }
}

/// 严谨的上下文预算裁剪：
/// 1. 永远保留前导 `system` 提示消息；
/// 2. 将 `assistant(tool_calls)` 与紧随其后的 `tool` 结果打包为原子组，避免拆散配对触发 400；
/// 3. 永远保留最后一条消息（当前用户输入或最新工具结果），必要时仅截断其超长正文。
List<Map<String, Object?>> limitProviderMessages(
  List<Map<String, Object?>> messages,
  int maxInputCharacters,
) {
  if (messages.isEmpty || maxInputCharacters <= 0) return const [];

  final systemPrefix = <Map<String, Object?>>[];
  var index = 0;
  while (index < messages.length && messages[index]['role'] == 'system') {
    systemPrefix.add(messages[index]);
    index++;
  }

  final groups = <List<Map<String, Object?>>>[];
  while (index < messages.length) {
    final current = messages[index];
    final hasToolCalls =
        current['role'] == 'assistant' &&
        current['tool_calls'] is List &&
        (current['tool_calls'] as List).isNotEmpty;
    if (hasToolCalls) {
      final group = <Map<String, Object?>>[current];
      index++;
      while (index < messages.length && messages[index]['role'] == 'tool') {
        group.add(messages[index]);
        index++;
      }
      groups.add(group);
    } else if (current['role'] == 'tool') {
      // 孤立 tool 消息直接丢弃，避免触发模型协议校验失败。
      index++;
    } else {
      groups.add([current]);
      index++;
    }
  }

  int charsOf(Map<String, Object?> msg) {
    final content = msg['content'];
    var total = content is String ? content.length : 0;
    final toolCalls = msg['tool_calls'];
    if (toolCalls != null) total += jsonEncode(toolCalls).length;
    return total;
  }

  int groupChars(List<Map<String, Object?>> group) =>
      group.fold(0, (sum, item) => sum + charsOf(item));

  var remaining = maxInputCharacters;
  final keptSystem = <Map<String, Object?>>[];
  for (final sys in systemPrefix) {
    final len = charsOf(sys);
    if (len <= remaining) {
      keptSystem.add(sys);
      remaining -= len;
    } else if (remaining > 0 && sys['content'] is String) {
      final text = sys['content'] as String;
      keptSystem.add({...sys, 'content': text.substring(0, remaining)});
      remaining = 0;
    }
  }

  // Reserve the active request before older tool groups consume the window.
  final goal = groups.lastIndexWhere((g) => g.first['role'] == 'user');
  final pinGoal =
      goal >= 0 &&
      groups.last.last['role'] == 'tool' &&
      groupChars(groups[goal]) < remaining;
  if (pinGoal) remaining -= groupChars(groups[goal]);
  final keptGroups = <List<Map<String, Object?>>>[];
  var goalIncluded = false;
  for (var i = groups.length - 1; i >= 0; i--) {
    final group = groups[i];
    if (pinGoal && i == goal) {
      keptGroups.add(group);
      goalIncluded = true;
      continue;
    }
    final len = groupChars(group);
    if (len <= remaining) {
      keptGroups.add(group);
      remaining -= len;
      continue;
    }
    // 永远确保至少保留最后一组（当前轮输入/工具结果）。
    if (keptGroups.isEmpty && remaining > 0) {
      final clippedGroup = <Map<String, Object?>>[];
      var localBudget = remaining;
      for (final msg in group) {
        final content = msg['content'];
        if (content is String && content.length > localBudget) {
          final start = content.length - localBudget;
          clippedGroup.add({...msg, 'content': content.substring(start)});
          localBudget = 0;
        } else {
          clippedGroup.add(msg);
          localBudget = (localBudget - charsOf(msg)).clamp(0, remaining);
        }
      }
      keptGroups.add(clippedGroup);
      remaining = 0;
    }
    break;
  }

  return [
    ...keptSystem,
    if (pinGoal && !goalIncluded) ...groups[goal],
    for (final group in keptGroups.reversed) ...group,
  ];
}
