import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';
import 'package:tianlai/connectors/connector_registry.dart';
import 'package:tianlai/connectors/github_issues.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;
  late ConnectorRegistry registry;
  late String id;
  const sample = 'synthetic_fixture_for_mcp_test';
  setUp(() async {
    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await db.transaction(ConnectorRegistry.createSchema);
    registry = ConnectorRegistry(db, InMemoryConnectorCredentialStore());
    id = (await registry.register(
      kind: ConnectorKind.githubIssues,
      displayName: '测试仓库',
      configJson: '{"repository":"team/demo"}',
      secrets: {'accessToken': sample},
    )).id;
  });
  tearDown(() => db.close());

  RpcReply reply(int status, String text, {bool sse = false}) => (
    status: status,
    session: 'abc',
    mime: sse ? 'text/event-stream' : 'application/json',
    bytes: Stream.value(utf8.encode(text)),
  );

  for (final sse in [true, false]) {
    test('限定官方服务和仓库，JSON / SSE，标题在本地过滤，审计脱敏 $sse', () async {
      final methods = <String>[];
      final connector = GitHubIssues(
        registry,
        id,
        post: (url, headers, payload) async {
          expect(
            url.toString(),
            'https://api.githubcopilot.com/mcp/x/issues/readonly',
          );
          expect(headers['Authorization'], 'Bearer $sample');
          expect(jsonEncode(payload), isNot(contains('私有词')));
          methods.add(payload['method']);
          if (payload['id'] == 1) {
            return reply(
              200,
              '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-06-18","capabilities":{"tools":{}}}}',
            );
          }
          expect(headers['Mcp-Session-Id'], 'abc');
          expect(headers['MCP-Protocol-Version'], '2025-06-18');
          if (payload['id'] == null) return reply(202, '');
          expect(payload['params']['name'], 'list_issues');
          final args = payload['params']['arguments'];
          expect(args['owner'], 'team');
          expect(args['repo'], 'demo');
          expect(args['state'], 'OPEN');
          expect(args['fields'], ['number', 'title', 'state']);
          const data = {
            'issues': [
              {
                'number': 3,
                'title': '私有词 处理事项',
                'state': 'OPEN',
                'body': '不要带出正文',
                'url': 'https://invalid.example',
              },
              {'number': 4, 'title': '无关内容', 'state': 'open'},
            ],
          };
          final body = jsonEncode({
            'id': 2,
            'jsonrpc': '2.0',
            'result': sse
                ? {
                    'content': [
                      {'type': 'text', 'text': jsonEncode(data)},
                    ],
                  }
                : {'structuredContent': data},
          });
          return reply(
            200,
            sse ? ': heartbeat\n\ndata: $body\n\n' : body,
            sse: sse,
          );
        },
      );
      final item = (await connector.read(query: '私有词')).single;
      expect(methods, [
        'initialize',
        'notifications/initialized',
        'tools/call',
      ]);
      expect(item.untrustedExternal, isTrue);
      expect(
        item.sourceUrl.toString(),
        'https://github.com/team/demo/issues/3',
      );
      expect(item.excerpt, isNot(contains('正文')));
      expect((await registry.audits(id)).toString(), isNot(contains('私有词')));
      expect((await connector.read(externalId: '4')).single.title, '#4 无关内容');
      await expectLater(
        connector.read(externalId: '../5'),
        throwsA(isA<ConnectorFailure>()),
      );
    });
  }
  test('简报核对明确的关闭状态，不把缺失项推断为关闭', () async {
    final connector = GitHubIssues(
      registry,
      id,
      post: (url, headers, payload) async {
        if (payload['id'] == 1) {
          return reply(
            200,
            '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-06-18","capabilities":{"tools":{}}}}',
          );
        }
        if (payload['id'] == null) return reply(202, '');
        final args = payload['params']['arguments'] as Map;
        expect(args.containsKey('state'), false);
        expect(args['perPage'], 20);
        return reply(
          200,
          '{"jsonrpc":"2.0","id":2,"result":{"structuredContent":{"issues":[{"number":3,"title":"已核对","state":"CLOSED"}]}}}',
        );
      },
    );
    final result = await connector.read(includeClosed: true);
    expect(result.single.completed, true);
    expect(
      (await registry.audits(id)).single.action,
      ConnectorAuditAction.refreshTasks,
    );
  });

  test('暂停、撤销和会话中途撤权均阻断后续调用', () async {
    var count = 0;
    final adapter = GitHubIssues(
      registry,
      id,
      post: (url, headers, payload) async {
        count++;
        await registry.revoke(id);
        return reply(
          200,
          '{"id":1,"jsonrpc":"2.0","result":{"protocolVersion":"2025-06-18","capabilities":{"tools":{}}}}',
        );
      },
    );
    await registry.pause(id);
    await expectLater(adapter.read(), throwsA(isA<ConnectorFailure>()));
    expect(count, 0);
    await registry.resume(id);
    await expectLater(adapter.read(), throwsA(isA<ConnectorRevoked>()));
    await expectLater(adapter.read(), throwsA(isA<ConnectorRevoked>()));
    expect(count, 1);
  });
  test('拒绝重定向、鉴权失败、错误编号和超长应答', () async {
    for (final response in [
      reply(302, ''),
      reply(401, ''),
      reply(429, ''),
      reply(200, '{"jsonrpc":"2.0","id":9}'),
      reply(200, 'x' * 270000),
    ]) {
      final adapter = GitHubIssues(
        registry,
        id,
        post: (_, _, _) async => response,
      );
      await expectLater(adapter.read(), throwsA(isA<ConnectorFailure>()));
    }
    expect((await registry.audits(id)).length, 5);
    expect(validGitHubRepo('https://github.com/team/demo'), false);
    expect(validGitHubRepo('a/..'), false);
  });
}
