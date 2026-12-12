import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'connector_contract.dart';
import 'connector_registry.dart';

bool validGitHubRepo(String name) =>
    RegExp(
      r'^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}$',
    ).hasMatch(name) &&
    !const {'.', '..'}.contains(name.split('/').last);

typedef RpcReply = ({
  int status,
  String? session,
  String? mime,
  Stream<List<int>> bytes,
});
typedef RpcPost =
    Future<RpcReply> Function(
      Uri url,
      Map<String, String> headers,
      Map<String, dynamic> payload,
    );

/// A deliberately narrow MCP client. The host, tool and repository scope
/// cannot be chosen by a model or by data returned from a server.
class GitHubIssues {
  GitHubIssues(this.registry, this.id, {this.post});
  final ConnectorRegistry registry;
  final String id;
  final RpcPost? post;
  static final _endpoint = Uri.https(
    'api.githubcopilot.com',
    '/mcp/x/issues/readonly',
  );
  static const _invalid = ConnectorFailure('GitHub MCP 返回的资料无法核对。');

  Future<List<ConnectorItem>> read({
    String? query,
    String? externalId,
    int limit = 20,
    bool includeClosed = false,
  }) => registry.runRead<List<ConnectorItem>>(
    connectorId: id,
    action: includeClosed
        ? ConnectorAuditAction.refreshTasks
        : externalId == null
        ? ConnectorAuditAction.search
        : ConnectorAuditAction.readItem,
    query: query ?? externalId ?? 'open',
    resultCount: (rows) => rows.length,
    read: (account) async {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 6);
      final revoke = registry.revocations.where((value) => value == id).listen((
        _,
      ) {
        client.close(force: true);
      });
      Future<RpcReply> send(
        Uri url,
        Map<String, String> headers,
        Map<String, dynamic> payload,
      ) async {
        final request = await client.postUrl(url);
        request.followRedirects = false;
        headers.forEach(request.headers.set);
        request.add(utf8.encode(jsonEncode(payload)));
        final response = await request.close();
        return (
          status: response.statusCode,
          session: response.headers.value('mcp-session-id'),
          mime: response.headers.contentType?.mimeType,
          bytes: response,
        );
      }

      try {
        return await _list(
          account,
          post ?? send,
          query,
          externalId,
          limit,
          includeClosed,
        ).timeout(const Duration(seconds: 18));
      } on TimeoutException {
        throw const ConnectorFailure('GitHub MCP 连接超时，请稍后重试。');
      } on IOException {
        throw const ConnectorFailure('无法连接 GitHub MCP，请检查网络。');
      } on FormatException {
        throw _invalid;
      } on StateError {
        throw const ConnectorFailure('本次 GitHub 连接已中止。');
      } finally {
        await revoke.cancel();
        client.close(force: true);
      }
    },
  );

  Future<List<ConnectorItem>> _list(
    ConnectorAccount account,
    RpcPost post,
    String? query,
    String? externalId,
    int limit,
    bool includeClosed,
  ) async {
    final config = jsonDecode(account.configJson);
    if (account.kind != ConnectorKind.githubIssues ||
        account.permission != ConnectorPermission.readOnly ||
        config is! Map ||
        config['repository'] is! String ||
        !validGitHubRepo(config['repository'])) {
      throw const ConnectorFailure('请核对只读仓库范围。');
    }
    final repo = config['repository'] as String;
    final token = (await registry.readCredentials(id))?['accessToken'];
    if (token == null || !RegExp(r'^[A-Za-z0-9_]{20,255}$').hasMatch(token)) {
      throw const ConnectorAuthExpired();
    }
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
    };
    Future<Map> call(
      int? seq,
      String method,
      Map<String, dynamic> params,
    ) async {
      await registry.requireActive(id);
      final response = await post(_endpoint, Map.of(headers), {
        'jsonrpc': '2.0',
        'id': ?seq,
        'method': method,
        'params': params,
      });
      if (response.status == 401 || response.status == 403) {
        throw const ConnectorAuthExpired();
      }
      if (response.status == 429) throw const ConnectorRateLimited();
      if (response.status < 200 || response.status >= 300) {
        throw const ConnectorFailure('GitHub MCP 服务暂不可用。');
      }
      if (seq == null) {
        await _bounded(response.bytes).drain<void>();
        return {};
      }
      final session = response.session;
      if (session != null && seq == 1) {
        if (!RegExp(r'^[!-~]{1,512}$').hasMatch(session)) throw _invalid;
        headers['Mcp-Session-Id'] = session;
      }
      final rpc = await _response(response, seq);
      if (rpc['error'] != null ||
          rpc['result'] is! Map ||
          rpc['result']['isError'] == true) {
        throw const ConnectorFailure('只读查询未成功，请检查仓库、令牌权限和 MCP 服务。');
      }
      return rpc['result'] as Map;
    }

    final initialized = await call(1, 'initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': {},
      'clientInfo': {'name': 'tianlai', 'version': '1.0'},
    });
    final version = initialized['protocolVersion'];
    if (!const {'2025-06-18', '2025-11-25', '2025-03-26'}.contains(version) ||
        initialized['capabilities'] is! Map ||
        initialized['capabilities']['tools'] is! Map) {
      throw const ConnectorFailure('当前 MCP 协议或工具能力不兼容。');
    }
    headers['MCP-Protocol-Version'] = version as String;
    await call(null, 'notifications/initialized', {});
    final result = await call(2, 'tools/call', {
      'name': 'list_issues',
      'arguments': {
        'owner': repo.split('/').first,
        'repo': repo.split('/').last,
        if (!includeClosed) 'state': 'OPEN',
        'orderBy': 'UPDATED_AT',
        'direction': 'DESC',
        'perPage': 20,
        'fields': ['number', 'title', 'state'],
      },
    });
    dynamic payload = result['structuredContent'];
    if ((payload == null ? result['content'] : null) case [
      {'type': 'text', 'text': final String text},
    ]) {
      payload = jsonDecode(text);
    }
    if (payload is! Map || payload['issues'] is! List) throw _invalid;
    final items = <ConnectorItem>[];
    final term = query?.trim().toLowerCase() ?? '';
    final fetched = DateTime.now();
    for (final row in (payload['issues'] as List).take(20)) {
      if (row
          case {
            'number': final int number,
            'title': final String title,
            'state': final String state,
          }
          when number > 0 &&
              title.trim().isNotEmpty &&
              (state.toUpperCase() == 'OPEN' ||
                  includeClosed && state.toUpperCase() == 'CLOSED')) {
        if (title.contains(token) || title.length > 1024) throw _invalid;
        if (externalId != null && externalId != '$number') continue;
        if (term.isNotEmpty &&
            !('#$number $title'.toLowerCase().contains(term))) {
          continue;
        }
        items.add(
          ConnectorItem(
            connectorId: id,
            kind: account.kind,
            externalId: '$number',
            title: '#$number ${title.trim()}',
            completed: state.toUpperCase() == 'CLOSED',
            excerpt:
                '$repo · ${state.toUpperCase() == 'CLOSED' ? '已关闭' : '未关闭'}',
            sourceUrl: Uri.https('github.com', '/$repo/issues/$number'),
            fetchedAt: fetched,
          ),
        );
      } else {
        throw _invalid;
      }
    }
    if (externalId != null && items.isEmpty) {
      throw const ConnectorFailure('此事项已不在最近 20 条开放事项中。');
    }
    return items.take(limit.clamp(1, 20)).toList();
  }

  static Stream<List<int>> _bounded(Stream<List<int>> bytes) async* {
    var size = 0;
    await for (final chunk in bytes) {
      size += chunk.length;
      if (size > 256 * 1024) throw _invalid;
      yield chunk;
    }
  }

  static Future<Map> _response(RpcReply response, int seq) async {
    final body = _bounded(response.bytes).transform(utf8.decoder);
    Map? match(String text) {
      final value = jsonDecode(text);
      if (value is Map && value['jsonrpc'] == '2.0' && value['id'] == seq) {
        return value;
      }
      return null;
    }

    if (response.mime == 'application/json') {
      return match(await body.join()) ?? (throw _invalid);
    }
    if (response.mime == 'text/event-stream') {
      final data = <String>[];
      await for (final line in body.transform(const LineSplitter())) {
        if (line.startsWith('data:')) data.add(line.substring(5).trimLeft());
        if (line.isEmpty && data.isNotEmpty) {
          final reply = match(data.join('\n'));
          if (reply != null) return reply;
          data.clear();
        }
      }
    }
    throw _invalid;
  }
}
