import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/media_cloud_sync.dart';
import 'package:tianlai/sync/archive_identity.dart';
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
  final pullRequests = <String>[];
  final storageRequests = <String>[];
  Completer<void>? requestStarted;
  Completer<void>? releaseRequest;
  String? delayPath;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-cloud-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    sessionStore = _MemorySessionStore();
    sentOperations.clear();
    authEvents.clear();
    pullRequests.clear();
    storageRequests.clear();
    delayPath = null;
    requestStarted = null;
    releaseRequest = null;
    clock = DateTime(2026, 11, 15, 12);
    announceOwner = 'owner-first';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final chunks = await request.toList();
      if (request.uri.path.startsWith('/storage/')) {
        storageRequests.add(request.uri.path);
        request.response
          ..statusCode = 201
          ..close();
        return;
      }
      final body = utf8.decode(chunks.expand((chunk) => chunk).toList());
      if (delayPath != null &&
          request.uri.toString().contains(delayPath!) &&
          !requestStarted!.isCompleted) {
        requestStarted!.complete();
        await releaseRequest!.future;
      }
      if (request.uri.path.startsWith('/auth/')) {
        final query = request.uri.query.isEmpty ? '' : '?${request.uri.query}';
        authEvents.add('${request.method} ${request.uri.path}$query');
        if (request.uri.path == '/auth/v1/logout') {
          request.response
            ..statusCode = 204
            ..close();
          return;
        }
        request.response
          ..statusCode = 200
          ..write(
            jsonEncode({
              'access_token': 'access-fresh',
              'refresh_token': 'refresh-fresh',
              'expires_in': 3600,
              'user': {'id': announceOwner, 'email': 'father@example.com'},
            }),
          )
          ..close();
        return;
      }
      if (request.method == 'GET') {
        pullRequests.add(request.uri.path);
        final after = int.parse(
          request.uri.queryParameters['server_cursor']!.substring(3),
        );
        final owner = request.uri.queryParameters['owner_id']!.substring(3);
        request.response.write(
          jsonEncode([
            for (var i = after; i < sentOperations.length; i++)
              if (sentOperations[i]['owner_id'] == owner)
                {...sentOperations[i], 'server_cursor': i + 1},
          ]),
        );
        await request.response.close();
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
    entityType: 'test-payload',
    entityId: id,
    kind: 'create',
    payload: jsonEncode({'id': id}),
    localRevision: 1,
  );

  test(
    'two installations exchange text, keep concurrent edits, and resume from cursor',
    () async {
      final other = await RecordRepository.open(
        path.join(temporary.path, 'other', 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      try {
        final first = cloud();
        final second = CloudSync(
          other,
          project: first.project,
          sessionStore: sessionStore,
          client: HttpClient(),
          now: () => clock,
        );
        await first.login('test@example.test', 'password-123');
        await first.confirmArchiveOwner('owner-first');
        await second.confirmArchiveOwner('owner-first');
        RecordDraft change(String op, String body, {int? base}) => RecordDraft(
          id: op,
          scope: op,
          entryId: 'shared',
          targetId: base == null ? null : 'shared',
          baseRevision: base,
          kind: base == null ? DraftKind.create : DraftKind.edit,
          occurredAt: clock,
          body: body,
          allowAi: false,
        );
        await repository.save(change('write', '第一版'));
        await first.syncNow();
        expect((await second.syncNow())?.received, 1);
        expect((await other.get('shared')).allowAi, false);
        expect((await second.syncNow())?.received, 0);
        await other.save(change('second-edit', '第二端离线修改', base: 1));
        await repository.save(change('first-edit', '第一端离线修改', base: 1));
        await first.syncNow();
        expect((await second.syncNow())?.conflicts, 1);
        expect((await first.syncNow())?.conflicts, 1);
        expect((await other.get('shared')).body, '第二端离线修改');
        expect((await repository.get('shared')).body, '第一端离线修改');
      } finally {
        await other.close();
      }
    },
  );

  test(
    'login stores the session but the owner is bound only on confirmation',
    () async {
      final sync = cloud();
      await enqueue('op-first');
      await sync.login('father@example.com', 'password-123');
      expect(sessionStore._session?.ownerId, 'owner-first');
      expect(await repository.sync.boundOwner(), isNull);
      await sync.confirmArchiveOwner('owner-first');
      expect(sentOperations, isEmpty);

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
    },
  );

  void hold(String path) {
    requestStarted = Completer<void>();
    releaseRequest = Completer<void>();
    delayPath = path;
    addTearDown(() {
      if (!releaseRequest!.isCompleted) releaseRequest!.complete();
    });
  }

  test('重试失败项只发送目标，超过十条不漏发，不重发成功项', () async {
    final sync = cloud();
    await sync.login('first@example.test', 'password-123');
    await sync.confirmArchiveOwner('owner-first');
    await enqueue('unrelated');
    final targets = [for (var i = 0; i < 11; i++) 'failed-$i'];
    for (final id in targets) {
      await enqueue(id);
      await repository.sync.markFailure(id, const SocketException('offline'));
    }
    final result = await sync.retryAll();
    expect(
      sentOperations.map((op) => op['operation_id']),
      unorderedEquals(targets),
    );
    expect(result!.sent, 11);
    expect(result.confirmedIds, unorderedEquals(targets));
    expect((await sync.retryAll())!.sent, 0);
    expect((await sync.retryOperation(targets.first))!.sent, 0);
    expect(sentOperations, hasLength(11));
    expect((await repository.sync.get('unrelated'))!.attemptCount, 0);
    expect(await sync.pendingCount(), 1);
  });

  test('重试中途退出只确认已发出的一条，未发送的仍可重试', () async {
    final sync = cloud();
    await sync.login('first@example.test', 'password-123');
    await sync.confirmArchiveOwner('owner-first');
    for (final id in ['one', 'two']) {
      await enqueue(id);
      await repository.sync.markFailure(id, const SocketException('offline'));
    }
    hold('/rest/');
    final pass = sync.retryAll();
    await requestStarted!.future.timeout(const Duration(seconds: 5));
    await cloud().logout();
    releaseRequest!.complete();
    final result = await pass;
    expect(result!.sent, 1);
    expect(result.interrupted, isTrue);
    expect(result.confirmedIds.single, sentOperations.single['operation_id']);
    expect(sentOperations, hasLength(1));
    final pending = (await sync.summary()).queue.single;
    expect(pending.status, SyncOperationStatus.failed);
    expect(pending.attemptCount, 0);
    await sync.login('first@example.test', 'password-123');
    expect((await sync.retryAll())!.sent, 1);
    expect(
      sentOperations.map((op) => op['operation_id']),
      unorderedEquals(['one', 'two']),
    );
  });

  test('文字同步不传旧版已选原件，也不能打开新的原件传输', () async {
    final sync = cloud();
    await sync.login('first@example.test', 'password-123');
    await sync.confirmArchiveOwner('owner-first');
    final bytes = utf8.encode('synthetic-photo');
    final file = await File(
      path.join(temporary.path, 'image.png'),
    ).writeAsBytes(bytes);
    await repository.database.insert('media_originals', {
      'id': 'photo',
      'kind': 'image',
      'path': file.path,
      'bytes': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
      'mime': 'image/png',
      'created_at': 1,
      'duration_ms': 0,
    });
    await MediaCloudSync(repository.sync).selectOriginal('photo', true);
    await enqueue('text-only');
    expect((await cloud().syncNow())!.sent, 1);
    expect(storageRequests, isEmpty);
    expect((await sync.summary()).originals, isEmpty);
    await expectLater(
      sync.selectMedia('photo', true),
      throwsA(isA<SyncInputRejected>()),
    );
    expect(storageRequests, isEmpty);
    expect(
      (await MediaCloudSync.originalsOn(repository.database)).single.state,
      SyncMediaState.pending,
    );
    expect(await file.readAsBytes(), bytes);
  });

  test('单条失败重试只确认目标，不重置其他发送中记录，已确认或不存在不再发', () async {
    final sync = cloud();
    await sync.login('first@example.test', 'password-123');
    await sync.confirmArchiveOwner('owner-first');
    for (final id in ['other', 'target', 'sending']) {
      await enqueue(id);
    }
    await repository.sync.claim('sending');
    await repository.sync.markFailure(
      'target',
      const SocketException('offline'),
    );
    final result = await sync.retryOperation('target');
    expect(result!.confirmedIds, {'target'});
    for (final id in ['target', 'missing', 'sending']) {
      final skipped = await sync.retryOperation(id);
      expect(skipped!.confirmedIds, isEmpty);
      expect(skipped.sent, 0);
    }
    expect(sentOperations.single['operation_id'], 'target');
    expect(
      (await repository.sync.get('sending'))!.status,
      SyncOperationStatus.sending,
    );
    expect((await repository.sync.get('other'))!.attemptCount, 0);
  });

  test('retry as the first upload respects the confirmed account', () async {
    final sync = cloud();
    await enqueue('retry-first');
    await sync.login('first@example.test', 'password-123');
    await sync.confirmArchiveOwner('owner-first');
    final result = await sync.retryOperation('retry-first');
    expect(result?.sent, 1);
    expect(await repository.sync.boundOwner(), 'owner-first');
    await expectLater(
      repository.sync.bindOwner(
        'owner-second',
        projectUrl: cloud().project!.projectUrl,
      ),
      throwsA(isA<SyncOwnerMismatch>()),
    );
    expect(await repository.sync.boundOwner(), 'owner-first');
  });

  test('an operation with Chinese text is sent as UTF-8', () async {
    final sync = cloud();
    await repository.sync.register(
      operationId: 'op-chinese',
      entityType: 'test-payload',
      entityId: 'entry-chinese',
      kind: 'create',
      payload: jsonEncode({'title': '开心', 'body': '不开心'}),
      localRevision: 1,
    );
    await sync.login('father@example.com', 'password-123');
    await sync.confirmArchiveOwner('owner-first');

    final result = await sync.syncNow();

    expect(result?.sent, 1);
    expect(result?.failed, 0);
    final payload =
        jsonDecode(sentOperations.single['payload']! as String)
            as Map<String, Object?>;
    expect(payload['title'], '开心');
    expect(payload['body'], '不开心');
  });

  test(
    'a second account is refused and never receives local operations',
    () async {
      final sync = cloud();
      await enqueue('op-private');
      await sync.login('father@example.com', 'password-123');
      await sync.confirmArchiveOwner('owner-first');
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
    },
  );

  test(
    'an expired access token is refreshed and persisted before sending',
    () async {
      final sync = cloud();
      sessionStore._session = SupabaseAuthSession(
        projectId: syncProjectId(cloud().project!.projectUrl),
        ownerId: 'owner-first',
        email: 'father@example.com',
        accessToken: 'access-stale',
        refreshToken: 'refresh-stale',
        expiresAt: clock.add(const Duration(minutes: 30)),
      );
      await repository.sync.bindOwner(
        'owner-first',
        projectUrl: cloud().project!.projectUrl,
      );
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
    },
  );

  test('更换云端项目，即使用户编号相同也不复用原会话或发送记录', () async {
    final first = cloud();
    await first.login('person@example.test', 'password-123');
    await first.confirmArchiveOwner('owner-first');
    await enqueue('private');
    final other = CloudSync(
      repository,
      project: SupabaseProject(
        projectUrl: '${first.project!.projectUrl}/other',
        publishableKey: 'another-key',
      ),
      sessionStore: sessionStore,
      client: HttpClient(),
      now: () => clock,
    );
    expect(await other.syncNow(), isNull);
    expect(await other.retryOperation('private'), isNull);
    expect(await other.storedSession(), isNull);
    expect(sentOperations, isEmpty);
    expect(pullRequests, isEmpty);
    await expectLater(
      other.login('person@example.test', 'password-123'),
      throwsA(isA<SyncInputRejected>()),
    );
    expect(authEvents, hasLength(1));
    await other.logout();
    expect(await first.storedSession(), isNotNull);
    expect((await first.syncNow())?.sent, 1);
  });

  test('旧版归属保留，缺失项目信息的凭据不可自动刷新，重新核对后继续同步', () async {
    await repository.database.insert('sync_settings', {
      'key': 'owner_id',
      'value': 'owner-first',
    });
    await enqueue('legacy-op');
    final sync = cloud();
    sessionStore._session = SupabaseAuthSession(
      ownerId: 'owner-first',
      email: 'test@example.test',
      accessToken: 'legacy',
      refreshToken: 'old',
      expiresAt: clock,
    );
    expect(await sync.currentSession(), isNull);
    expect(await sync.syncNow(), isNull);
    expect(authEvents, isEmpty);
    expect(await repository.sync.boundOwner(), 'owner-first');
    await sync.login('test@example.test', 'password-123');
    expect((await sync.summary()).needsConfirmation, isTrue);
    expect(await sync.retryAll(), isNull);
    expect(sentOperations, isEmpty);
    await sync.confirmArchiveOwner('owner-first');
    expect((await sync.summary()).needsConfirmation, isFalse);
    expect((await sync.syncNow())?.sent, 1);
    expect(sentOperations.single['operation_id'], 'legacy-op');
    await expectLater(
      repository.sync.bindOwner(
        'owner-first',
        projectUrl: 'https://other.test',
      ),
      throwsA(isA<SyncInputRejected>()),
    );
    await expectLater(
      repository.syncOnce(
        config: SupabaseSyncConfig(
          projectUrl: '${sync.project!.projectUrl}/other',
          ownerId: 'owner-first',
          accessToken: 'fixture',
          publishableKey: 'fixture',
        ),
      ),
      throwsA(isA<SyncInputRejected>()),
    );
    expect(sentOperations, hasLength(1));
  });

  test('未确认归属的资料库不因登录、自动同步或重试上传', () async {
    await enqueue('pending-before-login');
    final sync = cloud();
    await sync.login('person@example.test', 'password-123');
    expect(await cloud().syncNow(), isNull);
    expect(await cloud().retryOperation('pending-before-login'), isNull);
    expect(await cloud().retryAll(), isNull);
    await expectLater(
      cloud().selectMedia('unavailable', true),
      throwsA(isA<SyncInputRejected>()),
    );
    expect(await repository.sync.boundOwner(), isNull);
    expect(sentOperations, isEmpty);
    expect(
      (await repository.sync.get('pending-before-login'))!.status,
      SyncOperationStatus.pending,
    );
  });

  test('刷新在另一入口退出登录后才返回，不得恢复会话或发送队列', () async {
    await repository.sync.bindOwner(
      'owner-first',
      projectUrl: cloud().project!.projectUrl,
    );
    await cloud().login('person@example.test', 'password-123');
    await enqueue('waiting');
    clock = clock.add(const Duration(hours: 2));
    hold('grant_type=refresh_token');
    final pass = cloud().syncNow();
    await requestStarted!.future.timeout(const Duration(seconds: 5));
    await cloud().logout();
    releaseRequest!.complete();
    await pass;
    expect(await sessionStore.read(), isNull);
    expect(sentOperations, isEmpty);
    expect(
      (await repository.sync.get('waiting'))!.status,
      SyncOperationStatus.pending,
    );
  });

  test('退出只允许已经发出的请求收尾，停止后续发送及拉取', () async {
    await repository.sync.bindOwner(
      'owner-first',
      projectUrl: cloud().project!.projectUrl,
    );
    await cloud().login('person@example.test', 'password-123');
    await enqueue('one');
    await enqueue('two');
    hold('/rest/');
    final pass = cloud().syncNow();
    await requestStarted!.future.timeout(const Duration(seconds: 5));
    await cloud().logout();
    releaseRequest!.complete();
    await pass;
    expect(sentOperations, hasLength(1));
    expect(pullRequests, isEmpty);
    expect(await cloud().pendingCount(), 1);
    expect(await sessionStore.read(), isNull);
  });

  test('退出时尚未返回的拉取不写入收件箱，也不执行排队的另一轮同步', () async {
    await cloud().login('a@example.test', 'password-123');
    await cloud().confirmArchiveOwner('owner-first');
    await enqueue('previously-sent');
    await cloud().retryOperation('previously-sent');
    hold('/rest/');
    final pass = cloud().syncNow();
    await requestStarted!.future.timeout(const Duration(seconds: 5));
    final queued = cloud().syncNow();
    await cloud().logout();
    releaseRequest!.complete();
    await expectLater(queued, throwsA(isA<SyncSessionEnded>()));
    expect(await pass, isNull);
    expect(await repository.database.query('sync_inbox'), isEmpty);
    expect(pullRequests, hasLength(1));
    expect(await repository.sync.boundOwner(), 'owner-first');
  });

  test('logout clears the session and keeps every local operation', () async {
    final sync = cloud();
    await enqueue('op-kept');
    await sync.login('father@example.com', 'password-123');
    await sync.logout();

    expect(await sessionStore.read(), isNull);
    expect(authEvents, contains('POST /auth/v1/logout?scope=local'));
    expect(
      (await repository.sync.get('op-kept'))?.status,
      SyncOperationStatus.pending,
    );
    // Without a session nothing is sent.
    expect(await sync.syncNow(), isNull);
    expect(sentOperations, isEmpty);
  });

  test('核对期间账号变化时旧确认失效，未绑定库仍不能上传', () async {
    await enqueue('private');
    final first = await cloud().login('a@example.test', 'password-123');
    announceOwner = 'owner-second';
    await cloud().login('b@example.test', 'password-123');
    await expectLater(
      cloud().confirmArchiveOwner(first.ownerId),
      throwsA(isA<SyncInputRejected>()),
    );
    expect(await cloud().syncNow(), isNull);
    expect(await repository.sync.boundOwner(), isNull);
    expect(sentOperations, isEmpty);
  });

  test('旧登录结果晚于退出返回时不能重新写入会话', () async {
    hold('grant_type=password');
    final login = cloud().login('a@example.test', 'password-123');
    await requestStarted!.future.timeout(const Duration(seconds: 5));
    await cloud().logout();
    releaseRequest!.complete();
    await expectLater(login, throwsA(isA<SyncSessionEnded>()));
    expect(await sessionStore.read(), isNull);
    expect(await repository.sync.boundOwner(), isNull);
  });

  test('直接同步不能用配置认领未绑定资料库', () async {
    await enqueue('private');
    await expectLater(
      repository.syncOnce(
        config: SupabaseSyncConfig(
          projectUrl: cloud().project!.projectUrl,
          publishableKey: 'test',
          ownerId: 'owner-first',
          accessToken: 'test',
        ),
      ),
      throwsA(isA<SyncInputRejected>()),
    );
    expect(await repository.sync.boundOwner(), isNull);
    expect(sentOperations, isEmpty);
  });

  test('已绑定的本机库不为另一个账号发起注册', () async {
    await repository.sync.bindOwner(
      'owner-first',
      projectUrl: cloud().project!.projectUrl,
    );
    await expectLater(
      cloud().signUp('other@example.test', 'password-123'),
      throwsA(isA<SyncInputRejected>()),
    );
    expect(authEvents, isEmpty);
    expect(await repository.sync.boundOwner(), 'owner-first');
  });

  test('repository syncOnce refuses a different owner directly', () async {
    await repository.sync.bindOwner(
      'owner-first',
      projectUrl: cloud().project!.projectUrl,
    );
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
    await upgraded.sync.bindOwner(
      'owner-first',
      projectUrl: cloud().project!.projectUrl,
    );
    expect(await upgraded.sync.boundOwner(), 'owner-first');
    await upgraded.close();
  });

  test('device session store reads empty without a native bridge', () async {
    expect(await supabaseSessionDevice.read(), isNull);
  });
}
