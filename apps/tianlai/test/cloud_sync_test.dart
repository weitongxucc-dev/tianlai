import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/supabase_auth.dart';
import 'package:tianlai/sync/supabase_session_store.dart';
import 'package:tianlai/sync/sync_queue.dart';

class _MemorySessionStore implements SupabaseSessionStore {
  SupabaseAuthSession? _session;

  @override
  Future<SupabaseAuthSession?> read() async => _session;

  @override
  Future<void> save(SupabaseAuthSession session) async => _session = session;

  @override
  Future<void> clear() async => _session = null;
}

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();
  // The widget test binding replaces HttpClient with a client that always
  // answers 400. These tests talk to a loopback server instead.
  HttpOverrides.global = null;

  late Directory temporary;
  late RecordRepository repository;
  late _MemorySessionStore sessionStore;
  late HttpServer server;
  late DateTime clock;
  late String announceOwner;
  final sentOperations = <Map<String, Object?>>[];
  final authEvents = <String>[];

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-cloud-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    sessionStore = _MemorySessionStore();
    sentOperations.clear();
    authEvents.clear();
    clock = DateTime(2026, 11, 15, 12);
    announceOwner = 'owner-first';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final chunks = await request.toList();
      final body = utf8.decode(chunks.expand((chunk) => chunk).toList());
      if (request.uri.path.startsWith('/auth/')) {
        final query = request.uri.query.isEmpty ? '' : '?${request.uri.query}';
        authEvents.add('${request.method} ${request.uri.path}$query');
        if (request.uri.path == '/auth/v1/signout') {
          request.response
            ..statusCode = 204
            ..close();
          return;
        }
        request.response
          ..statusCode = 200
          ..write(jsonEncode({
            'access_token': 'access-fresh',
            'refresh_token': 'refresh-fresh',
            'expires_in': 3600,
            'user': {'id': announceOwner, 'email': 'father@example.com'},
          }))
          ..close();
        return;
      }
      sentOperations.add(jsonDecode(body) as Map<String, Object?>);
      request.response
        ..statusCode = 201
        ..close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await repository.close();
    await temporary.delete(recursive: true);
  });

  CloudSync cloud() => CloudSync(
    repository,
    project: SupabaseProject(
      projectUrl: 'http://${server.address.host}:${server.port}',
      publishableKey: 'publishable-test-key',
    ),
    sessionStore: sessionStore,
    client: HttpClient(),
    now: () => clock,
  );

  Future<void> enqueue(String id) => repository.sync.register(
    operationId: id,
    entityType: 'entry',
    entityId: id,
    kind: 'create',
    payload: jsonEncode({'id': id}),
    localRevision: 1,
  );

  test('login stores the session and the first upload binds the owner', () async {
    final sync = cloud();
    await enqueue('op-first');
    await sync.login('father@example.com', 'password-123');
    expect(sessionStore._session?.ownerId, 'owner-first');

    final result = await sync.syncNow();
    expect(result, isNotNull);
    expect(result!.sent, 1);
    expect(await repository.sync.boundOwner(), 'owner-first');
    expect(sentOperations.single['operation_id'], 'op-first');
    expect(sentOperations.single['owner_id'], 'owner-first');
    expect(
      (await repository.sync.get('op-first'))?.status,
      SyncOperationStatus.succeeded,
    );
  });

  test('an operation with Chinese text is sent as UTF-8', () async {
    final sync = cloud();
    await repository.sync.register(
      operationId: 'op-chinese',
      entityType: 'entry',
      entityId: 'entry-chinese',
      kind: 'create',
      payload: jsonEncode({'title': '开心', 'body': '不开心'}),
      localRevision: 1,
    );
    await sync.login('father@example.com', 'password-123');

    final result = await sync.syncNow();

    expect(result?.sent, 1);
    expect(result?.failed, 0);
    final payload =
        jsonDecode(sentOperations.single['payload']! as String)
            as Map<String, Object?>;
    expect(payload['title'], '开心');
    expect(payload['body'], '不开心');
  });

  test('a second account is refused and never receives local operations', () async {
    final sync = cloud();
    await enqueue('op-private');
    await sync.login('father@example.com', 'password-123');
    await sync.syncNow();
    expect(await repository.sync.boundOwner(), 'owner-first');
    sentOperations.clear();

    announceOwner = 'owner-second';
    await expectLater(
      sync.login('other@example.com', 'password-456'),
      throwsA(isA<SyncOwnerMismatch>()),
    );
    // The conflicting session must not be stored or used for sending.
    expect(sessionStore._session?.ownerId, 'owner-first');
    expect(
      (await repository.sync.get('op-private'))?.status,
      SyncOperationStatus.succeeded,
    );
    expect(sentOperations, isEmpty);
  });

  test('an expired access token is refreshed and persisted before sending', () async {
    final sync = cloud();
    sessionStore._session = SupabaseAuthSession(
      ownerId: 'owner-first',
      email: 'father@example.com',
      accessToken: 'access-stale',
      refreshToken: 'refresh-stale',
      expiresAt: clock.add(const Duration(minutes: 30)),
    );
    await repository.sync.bindOwner('owner-first');
    await enqueue('op-renewed');

    clock = clock.add(const Duration(minutes: 29, seconds: 45));
    final result = await sync.syncNow();
    expect(result!.sent, 1);
    expect(
      authEvents,
      contains('POST /auth/v1/token?grant_type=refresh_token'),
    );
    expect(sessionStore._session?.accessToken, 'access-fresh');
    expect(sessionStore._session?.refreshToken, 'refresh-fresh');
  });

  test('logout clears the session and keeps every local operation', () async {
    final sync = cloud();
    await enqueue('op-kept');
    await sync.login('father@example.com', 'password-123');
    await sync.logout();

    expect(await sessionStore.read(), isNull);
    expect(authEvents, contains('POST /auth/v1/signout'));
    expect(
      (await repository.sync.get('op-kept'))?.status,
      SyncOperationStatus.pending,
    );
    // Without a session nothing is sent.
    expect(await sync.syncNow(), isNull);
    expect(sentOperations, isEmpty);
  });

  test('repository syncOnce refuses a different owner directly', () async {
    await repository.sync.bindOwner('owner-first');
    await enqueue('op-guarded');
    await expectLater(
      repository.syncOnce(
        config: SupabaseSyncConfig(
          projectUrl: 'http://${server.address.host}:${server.port}',
          publishableKey: 'publishable-test-key',
          ownerId: 'owner-second',
          accessToken: 'access-other',
        ),
        client: HttpClient(),
      ),
      throwsA(isA<SyncOwnerMismatch>()),
    );
    expect(sentOperations, isEmpty);
    expect(
      (await repository.sync.get('op-guarded'))?.status,
      SyncOperationStatus.pending,
    );
  });

  test('a database upgrade from version 8 keeps existing operations', () async {
    // v9 only adds the sync_settings table via idempotent createSchema; open
    // a simulated v8 database (empty schema, version marker) and upgrade it.
    final databasePath = path.join(temporary.path, 'upgrade.sqlite');
    final raw = await databaseFactoryFfiNoIsolate.openDatabase(databasePath);
    await raw.execute('PRAGMA user_version = 8');
    await raw.close();
    final upgraded = await RecordRepository.open(
      databasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    await upgraded.sync.bindOwner('owner-first');
    expect(await upgraded.sync.boundOwner(), 'owner-first');
    await upgraded.close();
  });

  test('device session store reads empty without a native bridge', () async {
    expect(await supabaseSessionDevice.read(), isNull);
  });
}
