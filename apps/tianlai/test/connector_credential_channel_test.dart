import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.yanzhen.tianlai/connector_credentials');
  const store = DeviceConnectorCredentialStore();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'uses the native read/write/delete contract and preserves empty values',
    () async {
      final calls = <MethodCall>[];
      Map<Object?, Object?>? stored;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'read':
            return stored;
          case 'write':
            stored = call.arguments['secrets'] as Map;
          case 'delete':
            stored = null;
          default:
            fail('Unexpected method');
        }
        return null;
      });
      const id = 'fixture';
      const secrets = {'field': '', 'second': '测试'};
      expect(await store.read(id), isNull);
      await store.write(id, secrets);
      expect(await store.read(id), secrets);
      await store.write(id, {});
      expect(await store.read(id), isEmpty);
      await store.delete(id);
      expect(await store.read(id), isNull);
      expect(calls.map((c) => [c.method, c.arguments]), [
        [
          'read',
          {'connectorId': id},
        ],
        [
          'write',
          {'connectorId': id, 'secrets': secrets},
        ],
        [
          'read',
          {'connectorId': id},
        ],
        [
          'write',
          {'connectorId': id, 'secrets': {}},
        ],
        [
          'read',
          {'connectorId': id},
        ],
        [
          'delete',
          {'connectorId': id},
        ],
        [
          'read',
          {'connectorId': id},
        ],
      ]);
    },
  );

  for (final missing in [true, false]) {
    test(
      'all operations fail closed on ${missing ? 'missing channel' : 'native error'}',
      () async {
        if (!missing) {
          messenger.setMockMethodCallHandler(channel, (_) async {
            throw PlatformException(
              code: 'failure',
              message: 'echoed-sentinel',
              details: {'input': 'echoed-sentinel'},
            );
          });
        }
        final failure = throwsA(
          isA<ConnectorFailure>().having(
            (e) => e.message,
            'public message',
            isNot(contains('echoed-sentinel')),
          ),
        );
        await expectLater(
          store.write('fixture', {'key': 'echoed-sentinel'}),
          failure,
        );
        await expectLater(store.read('fixture'), failure);
        await expectLater(store.delete('fixture'), failure);
      },
    );
  }

  test(
    'rejects malformed native responses without returning partial secrets',
    () async {
      for (final response in <Object>[
        'text',
        {1: 'value'},
        {'key': null},
        {'valid': 'value', 'invalid': 17},
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => response);
        await expectLater(
          store.read('fixture'),
          throwsA(isA<ConnectorFailure>()),
        );
      }
    },
  );
}
