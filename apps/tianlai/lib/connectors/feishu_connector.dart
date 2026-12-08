import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'connector_contract.dart';
import 'connector_registry.dart';

typedef _TenantToken = ({String value, DateTime expiresAt});

class FeishuReadOnlyConnector implements ReadOnlyConnector {
  /// Prefer registering secrets in [ConnectorRegistry] using the keys
  /// `userAccessToken`, or `appId` and `appSecret`. Direct injection is in
  /// memory only. Always call [close] when discarding this adapter.
  FeishuReadOnlyConnector({
    required this.connectorId,
    required ConnectorRegistry registry,
    HttpClient? httpClient,
    Uri? baseUrl,
    this.timeout = const Duration(seconds: 15),
    String? userAccessToken,
    String? appId,
    String? appSecret,
  }) : _registry = registry,
       _baseUrl = baseUrl ?? Uri.https('open.feishu.cn'),
       _ownsClient = httpClient == null {
    _checkBaseUrl(_baseUrl);
    if (timeout <= Duration.zero) {
      throw ArgumentError('飞书请求超时必须大于零。');
    }
    if (userAccessToken != null || appId != null || appSecret != null) {
      _injectedCredentials = {
        'userAccessToken': ?userAccessToken,
        'appId': ?appId,
        'appSecret': ?appSecret,
      };
    }
    _client = httpClient ?? HttpClient();
    _revocations = registry.revocations.listen((id) {
      if (id == connectorId) {
        _revoked = true;
        _clearAuthorization();
      }
    });
  }

  final String connectorId;
  final Duration timeout;
  final ConnectorRegistry _registry;
  final Uri _baseUrl;
  final bool _ownsClient;
  late final HttpClient _client;
  late final StreamSubscription<String> _revocations;
  Map<String, String>? _injectedCredentials;
  _TenantToken? _tenantToken;
  Future<_TenantToken>? _tokenRequest;
  bool _closed = false;
  bool _revoked = false;

  void close() {
    _closed = true;
    _clearAuthorization();
    unawaited(_revocations.cancel());
    if (_ownsClient) _client.close(force: true);
  }

  void _clearAuthorization() {
    _injectedCredentials = null;
    _tenantToken = null;
    _tokenRequest = null;
  }

  @override
  Future<List<ConnectorItem>> search(String query, {int limit = 20}) =>
      searchDocuments(query, limit: limit);

  /// configJson.folderIds selects the folders to search. An empty/missing
  /// list is not permission to search the whole workspace.
  Future<List<ConnectorItem>> searchDocuments(String query, {int limit = 20}) =>
      _read(ConnectorAuditAction.search, query, (account) async {
        final folders = _scope(account, 'folderIds');
        if (folders.isEmpty) {
          throw const ConnectorFailure('请先选择允许搜索的飞书文件夹。');
        }
        final keyword = query.trim();
        if (keyword.isEmpty || keyword.runes.length > 50) {
          throw const ConnectorFailure('飞书搜索关键词须为 1 至 50 个字符。');
        }
        final size = _pageSize(limit, 20);
        final data = await _data(
          'POST',
          const ['open-apis', 'search', 'v2', 'doc_wiki', 'search'],
          body: {
            'query': keyword,
            'doc_filter': {
              'doc_types': ['DOCX'],
              'folder_tokens': folders,
            },
            'page_size': size,
          },
        );
        final fetchedAt = DateTime.now().toUtc();
        return [
          for (final entry in _rows(data, 'res_units').take(size))
            _searchItem(entry, fetchedAt),
        ];
      }, resultCount: (items) => items.length);

  ConnectorItem _searchItem(Object? entry, DateTime fetchedAt) {
    final row = _object(entry);
    final meta = _object(row['result_meta']);
    final id = meta['token'];
    final url = _sourceUrl(meta['url']);
    if (id is! String || !_validId(id) || url == null) throw _badData;
    return ConnectorItem(
      connectorId: connectorId,
      kind: ConnectorKind.feishu,
      externalId: id,
      title: _text(row['title_highlighted']) ?? '飞书文档',
      excerpt: _text(row['summary_highlighted']) ?? '',
      sourceUrl: url,
      fetchedAt: fetchedAt,
    );
  }

  @override
  Future<ConnectorItem> readItem(String externalId) =>
      _read(ConnectorAuditAction.readItem, externalId, (account) async {
        final origin = _sourceUrl(_config(account)['documentOrigin']);
        if (origin == null || !_isOrigin(origin)) {
          throw const ConnectorFailure('请配置飞书工作区的文档域名。');
        }
        final content = await _readDocument(account, externalId);
        return ConnectorItem(
          connectorId: connectorId,
          kind: ConnectorKind.feishu,
          externalId: externalId,
          title: '飞书文档',
          excerpt: String.fromCharCodes(content.runes.take(500)),
          sourceUrl: origin.replace(pathSegments: ['docx', externalId]),
          fetchedAt: DateTime.now().toUtc(),
        );
      });

  /// Raw content is available only for explicitly selected configJson.documentIds.
  Future<String> readDocumentPlainText(String documentId) => _read(
    ConnectorAuditAction.readDocument,
    documentId,
    (account) => _readDocument(account, documentId),
  );

  Future<String> _readDocument(
    ConnectorAccount account,
    String documentId,
  ) async {
    _checkScope(account, 'documentIds', documentId);
    final data = await _data('GET', [
      'open-apis',
      'docx',
      'v1',
      'documents',
      documentId,
      'raw_content',
    ]);
    final content = data['content'];
    if (content is! String) throw _badData;
    return content;
  }

  /// Reads the most recent page from an explicitly selected configJson.chatIds.
  Future<List<ConnectorItem>> listChatMessages(
    String chatId, {
    int limit = 20,
  }) => _read(
    ConnectorAuditAction.listChatMessages,
    chatId,
    (account) async {
      _checkScope(account, 'chatIds', chatId);
      final size = _pageSize(limit, 50);
      final data = await _data(
        'GET',
        const ['open-apis', 'im', 'v1', 'messages'],
        query: {
          'container_id_type': 'chat',
          'container_id': chatId,
          'sort_type': 'ByCreateTimeDesc',
          'page_size': '$size',
        },
      );
      final fetchedAt = DateTime.now().toUtc();
      return [
        for (final entry in _rows(data, 'items').take(size))
          if (_object(entry)['deleted'] != true)
            _messageItem(_object(entry), chatId, fetchedAt),
      ];
    },
    resultCount: (items) => items.length,
  );

  ConnectorItem _messageItem(
    Map<String, dynamic> row,
    String chatId,
    DateTime fetchedAt,
  ) {
    final id = row['message_id'];
    if (id is! String || !_validId(id)) throw _badData;
    var text = '[非文本消息]';
    if (row['msg_type'] == 'text') {
      final content = _object(row['body'])['content'];
      if (content is! String) throw _badData;
      final value = _decodeObject(content)['text'];
      if (value is! String) throw _badData;
      text = value;
    }
    return ConnectorItem(
      connectorId: connectorId,
      kind: ConnectorKind.feishu,
      externalId: id,
      title: '飞书会话消息',
      excerpt: String.fromCharCodes(text.runes.take(500)),
      sourceUrl:
          _sourceUrl(row['message_app_link']) ??
          Uri.https('applink.feishu.cn', '/client/chat/open', {
            'openChatId': chatId,
            'position': ?_text(row['message_position']),
          }),
      fetchedAt: fetchedAt,
    );
  }

  Future<T> _read<T>(
    ConnectorAuditAction action,
    String query,
    Future<T> Function(ConnectorAccount) read, {
    int Function(T)? resultCount,
  }) async {
    try {
      return await _registry.runRead(
        connectorId: connectorId,
        action: action,
        query: query,
        resultCount: resultCount,
        read: (account) {
          _checkAvailable();
          if (account.kind != ConnectorKind.feishu) {
            throw const ConnectorFailure('连接器不是飞书账户。');
          }
          return read(account);
        },
      );
    } on ConnectorRevoked {
      _revoked = true;
      _clearAuthorization();
      rethrow;
    }
  }

  void _checkAvailable() {
    if (_revoked) throw const ConnectorRevoked();
    if (_closed) throw const ConnectorFailure('飞书连接器已关闭。');
  }

  Future<Map<String, dynamic>> _data(
    String method,
    List<String> path, {
    Map<String, String>? query,
    Map<String, Object>? body,
  }) async {
    final token = await _accessToken();
    try {
      final response = await _request(
        method,
        path,
        query: query,
        body: body,
        token: token,
      );
      return _object(response['data']);
    } on ConnectorAuthExpired {
      if (_tenantToken?.value == token) _tenantToken = null;
      rethrow;
    }
  }

  Future<String> _accessToken() async {
    final secrets =
        _injectedCredentials ?? await _registry.readCredentials(connectorId);
    final userToken = _text(secrets?['userAccessToken']);
    if (userToken != null) return userToken;
    final appId = _text(secrets?['appId']);
    final secret = _text(secrets?['appSecret']);
    if (appId == null || secret == null) throw const ConnectorAuthExpired();

    final cached = _tenantToken;
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.value;
    }
    final pending = _tokenRequest;
    if (pending != null) return (await pending).value;
    final exchange = _exchangeToken(appId, secret);
    _tokenRequest = exchange;
    try {
      final token = await exchange;
      _checkAvailable();
      _tenantToken = token;
      return token.value;
    } finally {
      _tokenRequest = null;
    }
  }

  Future<_TenantToken> _exchangeToken(String appId, String secret) async {
    final response = await _request(
      'POST',
      const ['open-apis', 'auth', 'v3', 'tenant_access_token', 'internal'],
      body: {'app_id': appId, 'app_secret': secret},
    );
    final value = _text(response['tenant_access_token']);
    final expire = response['expire'];
    if (value == null || expire is! int || expire <= 0) throw _badData;
    return (
      value: value,
      // Leave up to 60 seconds of headroom, even for unusually short tokens.
      expiresAt: DateTime.now().add(
        Duration(seconds: expire - (expire ~/ 10).clamp(0, 60)),
      ),
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    List<String> path, {
    Map<String, String>? query,
    Map<String, Object>? body,
    String? token,
  }) async {
    final uri = _baseUrl.replace(pathSegments: path, queryParameters: query);
    HttpClientRequest? request;
    StreamIterator<List<int>>? chunks;
    var timedOut = false;

    Future<Map<String, dynamic>> exchange() async {
      await _registry.requireActive(connectorId);
      _checkAvailable();
      if (timedOut) throw _timeoutFailure;
      final outgoing = request = await _client.openUrl(method, uri);
      if (timedOut) {
        outgoing.abort();
        throw _timeoutFailure;
      }
      outgoing.followRedirects = false;
      try {
        // Do not send a new request if revocation happened during connection
        // setup or during a previous request (such as token acquisition).
        await _registry.requireActive(connectorId);
        _checkAvailable();
        if (timedOut) throw _timeoutFailure;
        outgoing.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) {
          outgoing.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $token',
          );
        }
        if (body != null) {
          outgoing.headers.contentType = ContentType.json;
          outgoing.write(jsonEncode(body));
        }
        final response = await outgoing.close();
        if (timedOut ||
            response.statusCode < 200 ||
            response.statusCode >= 300) {
          await response.listen((_) {}).cancel();
          if (timedOut) throw _timeoutFailure;
          throw switch (response.statusCode) {
            401 || 403 => const ConnectorAuthExpired(),
            429 => const ConnectorRateLimited(),
            final code => ConnectorFailure('飞书请求失败（HTTP $code）。'),
          };
        }
        final stream = chunks = StreamIterator(response);
        final bytes = BytesBuilder(copy: false);
        try {
          while (await stream.moveNext()) {
            final chunk = stream.current;
            if (bytes.length + chunk.length > 4 * 1024 * 1024) {
              throw const ConnectorFailure('飞书响应超出读取大小限制。');
            }
            bytes.add(chunk);
          }
        } finally {
          await stream.cancel();
        }
        final value = _decodeObject(utf8.decode(bytes.takeBytes()));
        final code = value['code'];
        if (code is! int) throw _badData;
        if (code == 0) return value;
        if (_authErrorCodes.contains(code)) throw const ConnectorAuthExpired();
        if (code == 99991400) throw const ConnectorRateLimited();
        // Do not expose upstream messages or payloads; they can echo secrets.
        throw ConnectorFailure('飞书 API 请求失败（错误码 $code）。');
      } catch (_) {
        outgoing.abort();
        rethrow;
      }
    }

    try {
      return await exchange().timeout(
        timeout,
        onTimeout: () {
          timedOut = true;
          request?.abort();
          final stream = chunks;
          if (stream != null) unawaited(stream.cancel());
          throw _timeoutFailure;
        },
      );
    } on SocketException {
      throw const ConnectorFailure('无法连接飞书，请检查网络后重试。');
    } on TlsException {
      throw const ConnectorFailure('无法建立飞书安全连接。');
    } on HttpException {
      throw const ConnectorFailure('飞书连接中断，请检查网络后重试。');
    } on FormatException {
      throw const ConnectorFailure('飞书响应不是有效的 JSON。');
    }
  }

  static const _badData = ConnectorFailure('飞书返回的数据格式不完整。');
  static const _timeoutFailure = ConnectorFailure('飞书请求超时，请稍后重试。');
  static const _authErrorCodes = {
    10003, // Invalid app ID or secret on tenant token exchange.
    99991661, 99991662, 99991663, 99991664,
    99991668, 99991671, 99991672, 99991677, 99991679,
  };

  static Map<String, dynamic> _decodeObject(String text) {
    try {
      return _object(jsonDecode(text));
    } on FormatException {
      throw const ConnectorFailure('飞书响应不是有效的 JSON。');
    }
  }

  static Map<String, dynamic> _object(Object? value) {
    if (value is Map<String, dynamic>) return value;
    throw _badData;
  }

  static List<dynamic> _rows(Map<String, dynamic> data, String key) {
    final value = data[key];
    // Feishu may omit an empty result array (the official SDK marks it optional).
    if (value == null && (data['has_more'] == false || data['total'] == 0)) {
      return const [];
    }
    if (value is List) return value;
    throw _badData;
  }

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static Uri? _sourceUrl(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  static bool _isOrigin(Uri uri) =>
      !uri.hasQuery &&
      !uri.hasFragment &&
      (uri.path.isEmpty || uri.path == '/');

  static void _checkBaseUrl(Uri url) {
    final local = const {'localhost', '127.0.0.1', '::1'}.contains(url.host);
    if (url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        !_isOrigin(url) ||
        !(url.scheme == 'https' || (url.scheme == 'http' && local))) {
      throw ArgumentError('飞书 API 地址必须使用 HTTPS，只有本机测试可用 HTTP。');
    }
  }

  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,200}$');
  static bool _validId(String id) => _idPattern.hasMatch(id);

  static int _pageSize(int limit, int maximum) {
    if (limit <= 0) throw const ConnectorFailure('飞书请求条数必须大于零。');
    return limit.clamp(1, maximum);
  }

  static Map<String, dynamic> _config(ConnectorAccount account) =>
      _decodeObject(account.configJson);

  static List<String> _scope(ConnectorAccount account, String key) {
    final value = _config(account)[key];
    if (value == null) return const [];
    if (value is! List ||
        value.any((id) => id is! String || !_validId(id)) ||
        (key == 'folderIds' && value.length > 50)) {
      throw const ConnectorFailure('飞书连接器的授权范围配置无效。');
    }
    return value.cast<String>();
  }

  static void _checkScope(ConnectorAccount account, String key, String id) {
    if (!_scope(account, key).contains(id)) {
      throw const ConnectorFailure('该飞书来源不在已授权范围内。');
    }
  }
}
