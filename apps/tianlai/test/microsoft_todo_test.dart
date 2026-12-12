import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_registry.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';
import 'package:tianlai/connectors/microsoft_todo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;
  late ConnectorRegistry registry;
  late String id;
  late InMemoryConnectorCredentialStore vault;
  const access = 'isolated-access';
  const refresh = 'isolated-refresh';
  setUp(() async {
    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await db.transaction(ConnectorRegistry.createSchema);
    vault = InMemoryConnectorCredentialStore();
    registry = ConnectorRegistry(db, vault);
    id = (await registry.register(
      kind: ConnectorKind.microsoftTodo,
      displayName: '清单',
      configJson: '{"listId":"demo","owner":"local"}',
      secrets: {
        'accessToken': access,
        'refreshToken': refresh,
        'expires': '9999999999999',
      },
    )).id;
  });
  tearDown(() => db.close());
  MicrosoftTodo todo(TodoRequest request) => MicrosoftTodo(
    registry,
    id,
    session: TodoSession(clientId: 'demo-client', request: request),
  );

  test('登录仅列清单，未选清单不查任务', () async {
    final api = TodoSession(
      clientId: 'demo-client',
      request: (uri, {bearer, form}) async {
        if (uri.path.endsWith('/devicecode')) {
          expect(form!['scope'], contains('Tasks.Read'));
          expect(form['scope'], isNot(contains('ReadWrite')));
          return (
            status: 200,
            body: {
              'expires_in': 120,
              'interval': 1,
              'user_code': 'TEST',
              'device_code': 'isolated',
            },
          );
        }
        if (uri.path.endsWith('/token')) {
          final payload = base64Url.encode(
            utf8.encode(
              '{"aud":"demo-client","preferred_username":"test@example.org"}',
            ),
          );
          return (
            status: 200,
            body: {
              'access_token': access,
              'refresh_token': refresh,
              'scope': 'Tasks.Read',
              'expires_in': 300,
              'id_token': 'header.$payload.signature',
            },
          );
        }
        expect(uri.path, '/v1.0/me/todo/lists');
        expect(bearer, access);
        return (
          status: 200,
          body: {
            'value': [
              {'id': 'demo', 'displayName': '工作'},
            ],
          },
        );
      },
    );
    addTearDown(api.close);
    final auth = await api.login((code) => expect(code, 'TEST'));
    expect(auth.account, 'test@example.org');
    expect(await api.lists(auth.credentials['accessToken']!), {'demo': '工作'});
  });

  test('只读同一清单分页，保留日期，精确时刻换算，完成状态可核对', () async {
    final rows = await todo((uri, {bearer, form}) async {
      expect(uri.path, '/v1.0/me/todo/lists/demo/tasks');
      expect(bearer, access);
      expect(form, null);
      final next = uri.replace(
        queryParameters: {...uri.queryParameters, r'$skiptoken': 'opaque'},
      );
      if (uri.queryParameters.containsKey(r'$skiptoken')) {
        return (
          status: 200,
          body: {
            'value': [
              {
                'id': '2',
                'title': '事项二',
                'status': 'completed',
                'dueDateTime': {
                  'dateTime': '2026-12-12T09:10:00.0000000',
                  'timeZone': 'China Standard Time',
                },
              },
              {
                'id': '3',
                'title': '事项三',
                'status': 'notStarted',
                'dueDateTime': null,
              },
            ],
          },
        );
      }
      return (
        status: 200,
        body: {
          '@odata.nextLink': next.toString(),
          'value': [
            {
              'id': '1',
              'title': '事项一',
              'status': 'notStarted',
              'dueDateTime': {
                'dateTime': '2026-12-12T00:00:00.0000000',
                'timeZone': 'UTC',
              },
            },
          ],
        },
      );
    }).tasks();
    expect(rows.first.dueDay, '2026-12-12');
    expect(rows.first.dueAt, isNull);
    expect(rows[1].dueAt!.toUtc(), DateTime.utc(2026, 12, 12, 1, 10));
    expect(rows[1].completed, true);
    expect(rows[2].dueAt, isNull);
    expect(rows[2].dueDay, isNull);
    expect((await registry.audits(id)).single.resultCount, 3);
  });

  test('拒绝跨域和跨清单续页，防止越权或泄露', () async {
    for (final url in [
      'https://example.org/me',
      'https://graph.microsoft.com/v1.0/me/todo/lists/other/tasks',
    ]) {
      var calls = 0;
      await expectLater(
        todo((uri, {bearer, form}) async {
          calls++;
          return (status: 200, body: {'value': [], '@odata.nextLink': url});
        }).tasks(),
        throwsA(isA<ConnectorFailure>()),
      );
      expect(calls, 1);
    }
  });

  test('暂停、恢复、空清单、限流、离线、过期续期失败和撤权', () async {
    Future<List<ConnectorItem>> empty() => todo(
      (uri, {bearer, form}) async => (status: 200, body: {'value': []}),
    ).tasks();
    await registry.pause(id);
    await expectLater(empty(), throwsA(isA<ConnectorFailure>()));
    await registry.resume(id);
    expect(await empty(), isEmpty);
    await expectLater(
      todo((uri, {bearer, form}) async => (status: 429, body: {})).tasks(),
      throwsA(isA<ConnectorRateLimited>()),
    );
    await expectLater(
      todo(
        (uri, {bearer, form}) async => throw const SocketException('synthetic'),
      ).tasks(),
      throwsA(isA<ConnectorFailure>()),
    );
    await vault.write(id, {'refreshToken': refresh, 'expires': '0'});
    await expectLater(
      todo((uri, {bearer, form}) async {
        expect(uri.host, 'login.microsoftonline.com');
        return (status: 400, body: {'error': 'invalid_grant'});
      }).tasks(),
      throwsA(isA<ConnectorAuthExpired>()),
    );
    await expectLater(
      todo((uri, {bearer, form}) async {
        await registry.revoke(id);
        return (
          status: 200,
          body: {
            'scope': 'Tasks.Read',
            'access_token': access,
            'expires_in': 300,
          },
        );
      }).tasks(),
      throwsA(isA<ConnectorRevoked>()),
    );
    expect(await vault.read(id), isNull);
    expect((await registry.audits(id)).toString(), isNot(contains(refresh)));
  });
}
