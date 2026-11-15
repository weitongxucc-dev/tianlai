import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/sync_queue.dart';

class _FakeTransport implements SyncTransport {
  _FakeTransport({this.fail = false});
  bool fail;
  final sent = <String>[];

  @override
  Future<void> send(SyncOperation operation) async {
    if (fail) throw const FormatException('模拟网络失败');
    sent.add(operation.operationId);
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-queue-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<SyncOperation> operation(String id) => repository.sync.register(
    operationId: id,
    entityType: 'entry',
    entityId: id,
    kind: 'create',
    payload: jsonEncode({'id': id}),
    localRevision: 1,
  );

  test('queue sends due operations and marks them succeeded', () async {
    await operation('queue-success');
    final transport = _FakeTransport();
    final result = await LocalSyncQueue(
      repository.sync,
    ).runOnce(transport: transport, now: DateTime(2026, 11, 15, 10));

    expect(result.sent, 1);
    expect(result.failed, 0);
    expect(transport.sent, ['queue-success']);
    expect(
      (await repository.sync.get('queue-success'))?.status,
      SyncOperationStatus.succeeded,
    );
  });

  test('failure uses exponential backoff and retries after due time', () async {
    await operation('queue-retry');
    final transport = _FakeTransport(fail: true);
    final firstTime = DateTime(2026, 11, 15, 10);
    final first = await LocalSyncQueue(
      repository.sync,
    ).runOnce(transport: transport, now: firstTime);
    expect(first.failed, 1);
    final failed = await repository.sync.get('queue-retry');
    expect(failed?.status, SyncOperationStatus.failed);
    expect(failed?.nextAttemptAt, isNotNull);
    expect(failed!.nextAttemptAt!.isAfter(firstTime), isTrue);

    final skipped = await LocalSyncQueue(repository.sync).runOnce(
      transport: transport,
      now: firstTime.add(const Duration(seconds: 1)),
    );
    expect(skipped.sent, 0);
    expect(skipped.failed, 0);

    transport.fail = false;
    final retried = await LocalSyncQueue(repository.sync).runOnce(
      transport: transport,
      now: failed.nextAttemptAt!.add(const Duration(milliseconds: 1)),
    );
    expect(retried.sent, 1);
    expect(transport.sent, ['queue-retry']);
  });

  test('interrupted sending state is recovered on the next run', () async {
    await operation('queue-interrupted');
    final now = DateTime(2026, 11, 15, 11);
    expect(
      await repository.sync.claim('queue-interrupted', now: now),
      isNotNull,
    );
    expect(
      (await repository.sync.get('queue-interrupted'))?.status,
      SyncOperationStatus.sending,
    );
    final transport = _FakeTransport();
    final result = await LocalSyncQueue(
      repository.sync,
    ).runOnce(transport: transport, now: now);
    expect(result.sent, 1);
    expect(transport.sent, ['queue-interrupted']);
  });

  test(
    'Supabase REST transport sends publishable auth and operation payload',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      late HttpRequest received;
      server.listen((request) async {
        received = request;
        await request.drain();
        request.response
          ..statusCode = 201
          ..close();
      });
      try {
        final created = await operation('supabase-send');
        await SupabaseSyncTransport(
          SupabaseSyncConfig(
            projectUrl: 'http://${server.address.host}:${server.port}',
            publishableKey: 'publishable-test-key',
            ownerId: 'owner-test',
            accessToken: 'access-test-token',
          ),
        ).send(created);
        expect(received.uri.path, '/rest/v1/sync_operations');
        expect(received.headers.value('apikey'), 'publishable-test-key');
        expect(
          received.headers.value(HttpHeaders.authorizationHeader),
          'Bearer access-test-token',
        );
      } finally {
        await server.close(force: true);
      }
    },
  );

  test(
    'transport refuses an unauthenticated publishable-only configuration',
    () async {
      final created = await operation('supabase-auth-required');
      expect(
        () => SupabaseSyncTransport(
          const SupabaseSyncConfig(
            projectUrl: 'https://example.supabase.co',
            publishableKey: 'publishable-test-key',
            ownerId: '00000000-0000-0000-0000-000000000000',
          ),
        ).send(created),
        throwsA(isA<SupabaseAuthRequired>()),
      );
    },
  );

  test(
    'repository keeps local-only mode when no Supabase defines exist',
    () async {
      expect(await repository.syncOnce(), isNull);
    },
  );
}
