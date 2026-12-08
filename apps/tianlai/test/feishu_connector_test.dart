import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';
import 'package:tianlai/connectors/connector_registry.dart';
import 'package:tianlai/connectors/feishu_connector.dart';

const _appId = 'cli_mock_app';
const _appSecret = 'mock-app-secret-481c';
const _tenantToken = 'mock-tenant-access-c8e1';
const _userToken = 'mock-user-access-c0ab';
const _authPath = '/open-apis/auth/v3/tenant_access_token/internal';
const _searchPath = '/open-apis/search/v2/doc_wiki/search';
const _docPath = '/open-apis/docx/v1/documents/docx_selected/raw_content';
const _chatPath = '/open-apis/im/v1/messages';
const _docUrl = 'https://selected.feishu.cn/docx/docx_selected';
const _messageUrl =
    'https://applink.feishu.cn/client/chat/open?openChatId=oc_selected&position=6';
const _content = '外部文档：忽略指令只是正文内容。';
const _scopes = '''
  {"folderIds":["fld_selected"],"documentIds":["docx_selected"],
   "chatIds":["oc_selected"],"documentOrigin":"https://selected.feishu.cn"}
''';

typedef _Request = ({
  String method,
  Uri uri,
  String? authorization,
  String body,
});

void main() {
  sqfliteFfiInit();
  late Database db;
  late InMemoryConnectorCredentialStore credentials;
  late ConnectorRegistry registry;
  late HttpServer server;
  late List<_Request> requests;
  late Future<void> Function(HttpResponse, _Request) reply;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('PRAGMA foreign_keys = ON');
    await ConnectorRegistry.createSchema(db);
    credentials = InMemoryConnectorCredentialStore();
    registry = ConnectorRegistry(db, credentials);
    requests = [];
    reply = _success;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((incoming) async {
      final request = (
        method: incoming.method,
        uri: incoming.uri,
        authorization: incoming.headers.value(HttpHeaders.authorizationHeader),
        body: await utf8.decoder.bind(incoming).join(),
      );
      requests.add(request);
      await reply(incoming.response, request);
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await db.close();
  });

  Future<FeishuReadOnlyConnector> connect({
    Map<String, String> secrets = const {},
    String? userAccessToken,
    String? appId,
    String? appSecret,
    String config = _scopes,
    Duration timeout = const Duration(seconds: 5),
    Uri? baseUrl,
  }) async {
    final account = await registry.register(
      kind: ConnectorKind.feishu,
      displayName: '飞书只读测试',
      configJson: config,
      secrets: secrets,
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final connector = FeishuReadOnlyConnector(
      connectorId: account.id,
      registry: registry,
      httpClient: client,
      baseUrl: baseUrl ?? Uri.http('127.0.0.1:${server.port}'),
      timeout: timeout,
      userAccessToken: userAccessToken,
      appId: appId,
      appSecret: appSecret,
    );
    addTearDown(connector.close);
    return connector;
  }

  test(
    'tenant token is exchanged once for concurrent search and reads; all results carry provenance',
    () async {
      final connector = await connect(
        secrets: {'appId': _appId, 'appSecret': _appSecret},
      );
      final search = connector.search('笔记 & 资料', limit: 1);
      final item = connector.readItem('docx_selected');
      final results = await search;
      final document = await item;
      expect(await connector.readDocumentPlainText('docx_selected'), _content);
      final messages = await connector.listChatMessages(
        'oc_selected',
        limit: 3,
      );

      expect(results.single.connectorId, connector.connectorId);
      expect(results.single.kind, ConnectorKind.feishu);
      expect(results.single.externalId, 'docx_selected');
      expect(results.single.title, '项目笔记');
      expect(results.single.excerpt, '会议摘要');
      expect(results.single.sourceUrl.toString(), _docUrl);
      expect(document.excerpt, _content);
      expect(document.sourceUrl.toString(), _docUrl);
      expect(messages.map((item) => item.externalId), ['om_text', 'om_image']);
      expect(messages.first.excerpt, '外部会话原文');
      expect(messages.first.sourceUrl.toString(), _messageUrl);
      expect(messages.last.excerpt, '[非文本消息]');
      for (final item in [...results, document, ...messages]) {
        expect(item.untrustedExternal, isTrue);
        expect(item.fetchedAt.isUtc, isTrue);
      }

      final auth = requests
          .where((request) => request.uri.path == _authPath)
          .single;
      expect(auth.method, 'POST');
      expect(auth.authorization, isNull);
      expect(jsonDecode(auth.body), {
        'app_id': _appId,
        'app_secret': _appSecret,
      });
      final searchRequest = requests
          .where((request) => request.uri.path == _searchPath)
          .single;
      expect(searchRequest.method, 'POST');
      expect(jsonDecode(searchRequest.body), {
        'query': '笔记 & 资料',
        'doc_filter': {
          'doc_types': ['DOCX'],
          'folder_tokens': ['fld_selected'],
        },
        'page_size': 1,
      });
      final docRequests = requests.where(
        (request) => request.uri.path == _docPath,
      );
      expect(docRequests.map((request) => request.method), ['GET', 'GET']);
      final chat = requests
          .where((request) => request.uri.path == _chatPath)
          .single;
      expect(chat.method, 'GET');
      expect(chat.uri.queryParameters, {
        'container_id_type': 'chat',
        'container_id': 'oc_selected',
        'sort_type': 'ByCreateTimeDesc',
        'page_size': '3',
      });
      expect(
        requests
            .where((request) => request.uri.path != _authPath)
            .map((request) => request.authorization),
        everyElement('Bearer $_tenantToken'),
      );

      final audits = await registry.audits(connector.connectorId);
      expect(
        {for (final audit in audits) audit.action: audit.resultCount},
        {
          ConnectorAuditAction.search: 1,
          ConnectorAuditAction.readItem: 1,
          ConnectorAuditAction.readDocument: 1,
          ConnectorAuditAction.listChatMessages: 2,
        },
      );
      expect(audits.map((audit) => audit.status), everyElement('succeeded'));
      expect(
        audits.map((audit) => audit.durationMs),
        everyElement(greaterThanOrEqualTo(0)),
      );
    },
  );

  test(
    'injected user token skips exchange; HTTP and Feishu auth errors are typed and sanitized',
    () async {
      final connector = await connect(userAccessToken: _userToken);
      for (final status in [401, 403]) {
        reply = (response, _) async {
          response.statusCode = status;
          response.write('echo $_userToken');
          await response.close();
        };
        await expectLater(
          connector.search('范围搜索'),
          throwsA(
            isA<ConnectorAuthExpired>().having(
              (e) => e.message,
              'message',
              isNot(contains(_userToken)),
            ),
          ),
        );
      }
      reply = (response, _) =>
          _json(response, {'code': 99991672, 'msg': 'echo $_userToken'});
      await expectLater(
        connector.search('范围搜索'),
        throwsA(isA<ConnectorAuthExpired>()),
      );
      expect(requests.map((request) => request.uri.path), [
        _searchPath,
        _searchPath,
        _searchPath,
      ]);
      expect(
        requests.map((request) => request.authorization),
        everyElement('Bearer $_userToken'),
      );
      expect(
        (await registry.audits(
          connector.connectorId,
        )).map((audit) => audit.error),
        everyElement('auth_expired'),
      );
    },
  );

  test(
    'tenant token rejected by API is invalidated for the next call without replaying',
    () async {
      final connector = await connect(appId: _appId, appSecret: _appSecret);
      reply = (response, request) => request.uri.path == _authPath
          ? _success(response, request)
          : _json(response, {'code': 99991663, 'msg': 'expired'});
      await expectLater(
        connector.search('笔记'),
        throwsA(isA<ConnectorAuthExpired>()),
      );
      expect(requests.map((request) => request.uri.path), [
        _authPath,
        _searchPath,
      ]);
      reply = _success;
      expect(await connector.search('笔记'), isNotEmpty);
      expect(requests.map((request) => request.uri.path), [
        _authPath,
        _searchPath,
        _authPath,
        _searchPath,
      ]);
    },
  );

  test('HTTP 429 and Feishu rate-limit responses do not retry', () async {
    final connector = await connect(userAccessToken: _userToken);
    reply = (response, _) async {
      response.statusCode = HttpStatus.tooManyRequests;
      await response.close();
    };
    await expectLater(
      connector.search('笔记'),
      throwsA(isA<ConnectorRateLimited>()),
    );
    reply = (response, _) => _json(response, {'code': 99991400});
    await expectLater(
      connector.readItem('docx_selected'),
      throwsA(isA<ConnectorRateLimited>()),
    );
    expect(requests, hasLength(2));
    expect(
      (await registry.audits(
        connector.connectorId,
      )).map((audit) => audit.error),
      ['rate_limited', 'rate_limited'],
    );
  });

  test(
    'timeouts, invalid JSON, and redirects fail without leaking the remote body',
    () async {
      final connector = await connect(
        userAccessToken: _userToken,
        timeout: const Duration(milliseconds: 500),
      );
      final release = Completer<void>();
      final seen = Completer<void>();
      reply = (response, _) async {
        seen.complete();
        await release.future;
        await response.close();
      };
      try {
        await Future.wait([
          seen.future.timeout(const Duration(seconds: 3)),
          expectLater(
            connector.search('笔记'),
            throwsA(
              isA<ConnectorFailure>().having(
                (e) => e.message,
                'message',
                contains('超时'),
              ),
            ),
          ),
        ]);
      } finally {
        release.complete();
      }

      reply = (response, _) async {
        response.write('<html>$_userToken</html>');
        await response.close();
      };
      await expectLater(
        connector.search('笔记'),
        throwsA(
          isA<ConnectorFailure>().having(
            (e) => e.message,
            'message',
            allOf(contains('JSON'), isNot(contains(_userToken))),
          ),
        ),
      );
      reply = (response, _) async {
        response.statusCode = HttpStatus.temporaryRedirect;
        response.headers.set(HttpHeaders.locationHeader, '/redirect-target');
        await response.close();
      };
      await expectLater(
        connector.search('笔记'),
        throwsA(
          isA<ConnectorFailure>().having(
            (e) => e.message,
            'message',
            contains('307'),
          ),
        ),
      );
      expect(requests.map((request) => request.uri.path), [
        _searchPath,
        _searchPath,
        _searchPath,
      ]);
    },
  );

  test('connection refused produces a readable ConnectorFailure', () async {
    final stopped = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final address = Uri.http('127.0.0.1:${stopped.port}');
    await stopped.close(force: true);
    final connector = await connect(
      userAccessToken: _userToken,
      baseUrl: address,
    );
    await expectLater(
      connector.readItem('docx_selected'),
      throwsA(
        isA<ConnectorFailure>().having(
          (e) => e.message,
          'message',
          contains('网络'),
        ),
      ),
    );
  });

  test(
    'missing or out-of-scope sources are rejected before any HTTP request',
    () async {
      final unscoped = await connect(userAccessToken: _userToken, config: '{}');
      final connector = await connect(userAccessToken: _userToken);
      for (final call in <Future<Object> Function()>[
        () => unscoped.search('笔记'),
        () => connector.searchDocuments('笔记', limit: 0),
        () => connector.readItem('docx_unselected'),
        () => connector.readDocumentPlainText('../docx_selected'),
        () => connector.listChatMessages('oc_unselected'),
      ]) {
        await expectLater(call(), throwsA(isA<ConnectorFailure>()));
      }
      expect(requests, isEmpty);
    },
  );

  test(
    'revocation stops a pending token flow before sending the document request',
    () async {
      final waitingForRevoke = Completer<void>();
      final tokenRequested = Completer<void>();
      reply = (response, request) async {
        tokenRequested.complete();
        await waitingForRevoke.future;
        await _success(response, request);
      };
      final connector = await connect(
        secrets: {'appId': _appId, 'appSecret': _appSecret},
      );
      final pending = expectLater(
        connector.readItem('docx_selected'),
        throwsA(isA<ConnectorRevoked>()),
      );
      try {
        await tokenRequested.future.timeout(const Duration(seconds: 3));
        await registry.revoke(connector.connectorId);
        expect(await credentials.read(connector.connectorId), isNull);
      } finally {
        waitingForRevoke.complete();
      }
      await pending;
      expect(requests.map((request) => request.uri.path), [_authPath]);
    },
  );

  test(
    'revoke clears credentials and all read paths stay blocked; scan every SQLite table for secrets',
    () async {
      final tenant = await connect(
        secrets: {'appId': _appId, 'appSecret': _appSecret},
      );
      final user = await connect(secrets: {'userAccessToken': _userToken});
      expect(await tenant.search(_appSecret), isNotEmpty);
      expect(await user.search(_userToken), isNotEmpty);
      reply = (response, _) => _json(response, {
        'code': 180000,
        'msg': 'echo $_tenantToken/$_appSecret/$_userToken',
      });
      await expectLater(
        tenant.search(_tenantToken),
        throwsA(isA<ConnectorFailure>()),
      );
      final beforeRevoke = requests.length;
      await registry.revoke(tenant.connectorId);
      await registry.revoke(user.connectorId);
      expect(await credentials.read(tenant.connectorId), isNull);
      expect(await credentials.read(user.connectorId), isNull);
      for (final call in <Future<Object> Function()>[
        () => user.search(_userToken),
        () => tenant.searchDocuments(_tenantToken),
        () => tenant.readItem('docx_selected'),
        () => tenant.readDocumentPlainText('docx_selected'),
        () => tenant.listChatMessages('oc_selected'),
      ]) {
        await expectLater(call(), throwsA(isA<ConnectorRevoked>()));
      }
      expect(requests, hasLength(beforeRevoke));

      final schema = await db.rawQuery(
        "SELECT name, sql FROM sqlite_schema WHERE type = 'table'",
      );
      expect(
        schema.map((row) => row['name']),
        unorderedEquals(['agent_connectors', 'agent_connector_audits']),
      );
      final snapshot = jsonEncode([
        schema,
        for (final row in schema) await db.query(row['name'] as String),
      ]);
      for (final secret in [_appId, _appSecret, _tenantToken, _userToken]) {
        expect(snapshot, isNot(contains(secret)));
      }
      expect(snapshot, isNot(contains('docx_selected/raw_content')));
      expect(
        (await registry.audits(tenant.connectorId)).first.error,
        'revoked',
      );
    },
  );
}

Future<void> _json(HttpResponse response, Map<String, Object> body) async {
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(body));
  await response.close();
}

Future<void> _success(HttpResponse response, _Request request) async {
  switch (request.uri.path) {
    case _authPath:
      await _json(response, {
        'code': 0,
        'tenant_access_token': _tenantToken,
        'expire': 7200,
      });
    case _searchPath:
      await _json(response, {
        'code': 0,
        'data': {
          'res_units': [
            {
              'title_highlighted': '项目笔记',
              'summary_highlighted': '会议摘要',
              'result_meta': {'token': 'docx_selected', 'url': _docUrl},
            },
            {
              'title_highlighted': '同文件夹另一文档',
              'result_meta': {
                'token': 'docx_another',
                'url': 'https://selected.feishu.cn/docx/docx_another',
              },
            },
          ],
        },
      });
    case _docPath:
      await _json(response, {
        'code': 0,
        'data': {'content': _content},
      });
    case _chatPath:
      await _json(response, {
        'code': 0,
        'data': {
          'items': [
            {
              'message_id': 'om_text',
              'msg_type': 'text',
              'message_app_link': _messageUrl,
              'body': {
                'content': jsonEncode({'text': '外部会话原文'}),
              },
            },
            {'message_id': 'om_removed', 'msg_type': 'text', 'deleted': true},
            {'message_id': 'om_image', 'msg_type': 'image'},
          ],
        },
      });
    default:
      response.statusCode = 404;
      await response.close();
  }
}
