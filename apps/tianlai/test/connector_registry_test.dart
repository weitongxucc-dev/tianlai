import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';
import 'package:tianlai/connectors/connector_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  const token = 'mock-workspace-access-38ea92';
  const secret = 'mock-app-secret-7e102f';
  late Database db;
  late InMemoryConnectorCredentialStore credentials;
  late ConnectorRegistry registry;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('PRAGMA foreign_keys = ON');
    await db.transaction(ConnectorRegistry.createSchema);
    credentials = InMemoryConnectorCredentialStore();
    registry = ConnectorRegistry(db, credentials);
  });
  tearDown(() => db.close());

  test(
    'migration is idempotent; metadata and audit schema enforce constraints',
    () async {
      final account = await registry.register(
        kind: ConnectorKind.feishu,
        displayName: '  飞书资料  ',
        configJson: '{"chatIds":["oc_selected"]}',
        secrets: {'userAccessToken': token},
      );
      await db.transaction(ConnectorRegistry.createSchema);
      final reloaded = await ConnectorRegistry(
        db,
        credentials,
      ).account(account.id);
      final uuid = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      expect(account.id, matches(uuid));
      expect(account.operationId, matches(uuid));
      expect(account.operationId, isNot(account.id));
      expect(reloaded!.displayName, '飞书资料');
      expect(reloaded.configJson, '{"chatIds":["oc_selected"]}');
      expect(reloaded.permission, ConnectorPermission.readOnly);
      expect(reloaded.status, ConnectorStatus.active);
      expect(reloaded.createdAt, account.createdAt);
      expect(await credentials.read(account.id), {'userAccessToken': token});

      final row = (await db.query('agent_connectors')).single;
      expect(row['permission'], 'read_only');
      await expectLater(
        db.insert('agent_connectors', {...row, 'id': 'other'}),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('agent_connectors', {'permission': 'write'}),
        throwsA(isA<DatabaseException>()),
      );
      await registry.recordAudit(
        connectorId: account.id,
        action: ConnectorAuditAction.search,
        query: '笔记',
      );
      await db.delete(
        'agent_connectors',
        where: 'id = ?',
        whereArgs: [account.id],
      );
      expect(await registry.audits(account.id), isEmpty);
    },
  );

  test(
    'rejects nested secret keys, credential URLs and misplaced secret values',
    () async {
      for (final config in [
        '{"settings":[{"app-SECRET":"$secret"}]}',
        '{"settings":[{"REFRESH_TOKEN":"$token"}]}',
        '{"origin":"https://example.test/?access%5Ftoken=other"}',
        '{"origin":"https://user:password@example.test/"}',
        '{"label":"prefix $token suffix"}',
        '{"origin":"https://example.test/?value=%6d${token.substring(1)}"}',
        '[]',
        '{',
      ]) {
        await expectLater(
          registry.register(
            kind: ConnectorKind.feishu,
            displayName: 'Feishu',
            configJson: config,
            secrets: {'userAccessToken': token},
          ),
          throwsA(
            isA<ConnectorFailure>().having(
              (e) => e.message,
              'message',
              isNot(contains(token)),
            ),
          ),
        );
      }
      await expectLater(
        registry.register(
          kind: ConnectorKind.feishu,
          displayName: 'name $secret',
          secrets: {'appSecret': secret},
        ),
        throwsA(isA<ConnectorFailure>()),
      );
      expect(await db.query('agent_connectors'), isEmpty);
    },
  );

  test(
    'audit retains only bounded metadata, including after credential removal',
    () async {
      final account = await registry.register(
        kind: ConnectorKind.feishu,
        displayName: '飞书资料',
        permission: ConnectorPermission.confirmWrite,
        secrets: {'userAccessToken': token, 'appSecret': secret},
      );
      expect(
        (await registry.account(account.id))!.permission,
        ConnectorPermission.confirmWrite,
      );
      await registry.revoke(account.id);
      await registry.recordAudit(
        connectorId: account.id,
        action: ConnectorAuditAction.search,
        query: '$token ${'文' * 200} $secret',
        failure: const ConnectorFailure('upstream echoed: $token $secret'),
        durationMs: 19,
      );
      final audit = (await registry.audits(account.id)).single;
      expect(audit.querySummary, '[已脱敏，80+ 字符]');
      expect(audit.status, 'failed');
      expect(audit.error, 'connector_failure');
      expect(audit.durationMs, 19);
      expect(await credentials.read(account.id), isNull);
      expect(
        jsonEncode(await db.query('agent_connectors')),
        isNot(contains(token)),
      );
      final rows = jsonEncode(await db.query('agent_connector_audits'));
      expect(rows, isNot(contains(token)));
      expect(rows, isNot(contains(secret)));
    },
  );

  test(
    'paused reads are blocked, resume restores access, revoke is terminal',
    () async {
      final account = await registry.register(
        kind: ConnectorKind.feishu,
        displayName: 'Feishu',
        secrets: {'userAccessToken': token},
      );
      var calls = 0;
      Future<int> read() => registry.runRead(
        connectorId: account.id,
        action: ConnectorAuditAction.search,
        query: token,
        read: (_) async => ++calls,
      );
      await registry.pause(account.id);
      await expectLater(read(), throwsA(isA<ConnectorFailure>()));
      expect(calls, 0);
      expect(await credentials.read(account.id), isNotNull);
      await registry.resume(account.id);
      expect(await read(), 1);
      await registry.revoke(account.id);
      await registry.revoke(account.id);
      await expectLater(read(), throwsA(isA<ConnectorRevoked>()));
      await expectLater(
        registry.readCredentials(account.id),
        throwsA(isA<ConnectorRevoked>()),
      );
      await expectLater(
        registry.resume(account.id),
        throwsA(isA<ConnectorRevoked>()),
      );
      await expectLater(
        registry.pause(account.id),
        throwsA(isA<ConnectorRevoked>()),
      );
      expect(calls, 1);
      expect(await credentials.read(account.id), isNull);
      expect((await registry.audits(account.id)).map((audit) => audit.error), [
        'revoked',
        null,
        'connector_failure',
      ]);
    },
  );

  test(
    'unavailable device store fails closed and registration rolls back',
    () async {
      const channel = MethodChannel('test/connector_credentials');
      const deviceStore = DeviceConnectorCredentialStore(channel: channel);
      await expectLater(
        deviceStore.read('missing'),
        throwsA(isA<ConnectorFailure>()),
      );
      await expectLater(
        deviceStore.delete('missing'),
        throwsA(isA<ConnectorFailure>()),
      );
      final deviceRegistry = ConnectorRegistry(db, deviceStore);
      await expectLater(
        deviceRegistry.register(
          kind: ConnectorKind.feishu,
          displayName: 'Feishu',
          secrets: {'appSecret': secret},
        ),
        throwsA(isA<ConnectorFailure>()),
      );
      expect(await db.query('agent_connectors'), isEmpty);
    },
  );

  test(
    'failed device deletion is surfaced; revocation still blocks and can retry',
    () async {
      const channel = MethodChannel('test/device_revoke');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Map<String, String>? stored;
      String? credentialId;
      var failDelete = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final arguments = call.arguments as Map;
        final id = arguments['connectorId'] as String;
        switch (call.method) {
          case 'write':
            credentialId = id;
            stored = Map<String, String>.from(arguments['secrets'] as Map);
          case 'read':
            return id == credentialId ? stored : null;
          case 'delete':
            expect(id, credentialId);
            if (failDelete) {
              throw PlatformException(code: 'busy', message: secret);
            }
            stored = null;
          default:
            fail('unexpected native call');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const store = DeviceConnectorCredentialStore(channel: channel);
      final deviceRegistry = ConnectorRegistry(db, store);
      final account = await deviceRegistry.register(
        kind: ConnectorKind.feishu,
        displayName: 'Feishu',
        secrets: {'appSecret': secret},
      );
      expect(await deviceRegistry.readCredentials(account.id), {
        'appSecret': secret,
      });
      await expectLater(
        deviceRegistry.revoke(account.id),
        throwsA(
          isA<ConnectorFailure>().having(
            (e) => e.message,
            'safe error',
            isNot(contains(secret)),
          ),
        ),
      );
      expect(
        (await deviceRegistry.account(account.id))!.status,
        ConnectorStatus.revoked,
      );
      await expectLater(
        deviceRegistry.readCredentials(account.id),
        throwsA(isA<ConnectorRevoked>()),
      );
      failDelete = false;
      await deviceRegistry.revoke(account.id);
      expect(await store.read(account.id), isNull);
    },
  );
}
