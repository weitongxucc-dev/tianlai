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
  const AgentProviderFailure(this.message, {this.cause});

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

class DeepSeekAgentProvider implements AgentProvider {
  DeepSeekAgentProvider({
    required this.apiKey,
    required this.model,
    this.baseUrl = 'https://api.deepseek.com',
    HttpClient? client,
    this.timeout = const Duration(seconds: 30),
    this.maxInputCharacters = 24000,
    this.maxOutputTokens = 1024,
    this.maxRetries = 1,
  }) : _client = client;

  final String? apiKey;
  final String model;
  final String baseUrl;
  final HttpClient? _client;
  final Duration timeout;
  final int maxInputCharacters;
  final int maxOutputTokens;
  final int maxRetries;

  @override
  String get name => 'DeepSeek';

  @override
  int get inputCharacterLimit => maxInputCharacters;

  @override
  int get outputTokenLimit => maxOutputTokens;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  bool get configured => apiKey?.trim().isNotEmpty ?? false;

  String get endpoint {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return base.endsWith('/v1')
        ? '$base/chat/completions'
        : '$base/chat/completions';
  }

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      if (cancellation?.cancelled == true) throw const AgentProviderCancelled();
      try {
        return await _completeOnce(
          messages: messages,
          tools: tools,
          cancellation: cancellation,
        );
      } on AgentProviderFailure {
        if (attempt == maxRetries) rethrow;
        onRetry?.call();
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    throw const AgentProviderFailure('Agent Provider 未返回结果。');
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
      throw const AgentProviderFailure('DeepSeek 尚未配置。');
    }
    final ownClient = _client == null;
    final client = _client ?? HttpClient();
    try {
      final request = await client
          .postUrl(Uri.parse(endpoint))
          .timeout(timeout);
      request.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $key');
      request.write(
        jsonEncode({
          'model': model,
          'messages': _limitMessages(messages),
          if (tools.isNotEmpty) 'tools': tools,
          'tool_choice': tools.isEmpty ? 'none' : 'auto',
          'thinking': {'type': 'disabled'},
          'max_tokens': maxOutputTokens,
          'stream': true,
        }),
      );
      final response = await request.close().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AgentProviderFailure('DeepSeek 请求失败（${response.statusCode}）。');
      }
      final content = StringBuffer();
      final calls = <int, ({String id, String name, String arguments})>{};
      await for (final line
          in response.transform(utf8.decoder).transform(const LineSplitter())) {
        if (cancellation?.cancelled == true) {
          throw const AgentProviderCancelled();
        }
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload == '[DONE]' || payload.isEmpty) continue;
        final decoded = jsonDecode(payload);
        if (decoded is! Map ||
            decoded['choices'] is! List ||
            (decoded['choices'] as List).isEmpty) {
          continue;
        }
        final choice = (decoded['choices'] as List).first;
        final delta = choice is Map ? choice['delta'] : null;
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
      yield (
        delta: null,
        response: (
          content: content.isEmpty ? null : cleanModelText(content.toString()),
          toolCalls: [
            for (final call in calls.values)
              if (call.name.isNotEmpty)
                (
                  id: call.id.isEmpty ? 'stream-call' : call.id,
                  name: call.name,
                  arguments: Map<String, Object?>.from(
                    jsonDecode(call.arguments) as Map,
                  ),
                ),
          ],
        ),
      );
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
      throw const AgentProviderFailure('DeepSeek 尚未配置。');
    }
    final ownClient = _client == null;
    final client = _client ?? HttpClient();
    try {
      if (cancellation?.cancelled == true) {
        throw const AgentProviderCancelled();
      }
      final boundedMessages = _limitMessages(messages);
      final request = await client
          .postUrl(Uri.parse(endpoint))
          .timeout(timeout);
      request.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $key');
      request.write(
        jsonEncode({
          'model': model,
          'messages': boundedMessages,
          if (tools.isNotEmpty) 'tools': tools,
          'tool_choice': tools.isEmpty ? 'none' : 'auto',
          'thinking': {'type': 'disabled'},
          'max_tokens': maxOutputTokens,
          'temperature': 0.2,
        }),
      );
      final response = await request.close().timeout(timeout);
      if (cancellation?.cancelled == true) {
        throw const AgentProviderCancelled();
      }
      final raw = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(raw);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AgentProviderFailure('DeepSeek 请求失败（${response.statusCode}）。');
      }
      if (decoded is! Map || decoded['choices'] is! List) {
        throw const AgentProviderFailure('DeepSeek 响应格式无效。');
      }
      final choices = decoded['choices'] as List;
      if (choices.isEmpty || choices.first is! Map) {
        throw const AgentProviderFailure('DeepSeek 没有返回候选结果。');
      }
      final message = (choices.first as Map)['message'];
      if (message is! Map) {
        throw const AgentProviderFailure('DeepSeek 响应缺少 message。');
      }
      final calls = <AgentProviderToolCall>[];
      final rawCalls = message['tool_calls'];
      if (rawCalls is List) {
        for (final item in rawCalls) {
          if (item is! Map || item['function'] is! Map) continue;
          final function = item['function'] as Map;
          final name = function['name'];
          final arguments = function['arguments'];
          if (name is! String || arguments is! String) continue;
          final decodedArguments = jsonDecode(arguments);
          if (decodedArguments is! Map) {
            throw const AgentProviderFailure('DeepSeek 工具参数不是 JSON 对象。');
          }
          calls.add((
            id: item['id'] as String? ?? 'call-${calls.length}',
            name: name,
            arguments: Map<String, Object?>.from(decodedArguments),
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
    } on TimeoutException catch (error) {
      throw AgentProviderFailure('DeepSeek 请求超时。', cause: error);
    } on SocketException catch (error) {
      throw AgentProviderFailure('DeepSeek 网络不可用。', cause: error);
    } on FormatException catch (error) {
      throw AgentProviderFailure('DeepSeek 返回内容无法解析。', cause: error);
    } finally {
      if (ownClient) client.close(force: true);
    }
  }

  List<Map<String, Object?>> _limitMessages(
    List<Map<String, Object?>> messages,
  ) {
    var remaining = maxInputCharacters;
    final result = <Map<String, Object?>>[];
    for (final message in messages.reversed) {
      final content = message['content'];
      final text = content is String ? content : '';
      if (remaining <= 0) break;
      final clipped = text.length <= remaining
          ? text
          : text.substring(text.length - remaining);
      result.add({...message, if (content is String) 'content': clipped});
      remaining -= clipped.length;
    }
    return result.reversed.toList();
  }
}
