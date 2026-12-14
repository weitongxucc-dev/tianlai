import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/archive_identity.dart';
import 'package:tianlai/sync/supabase_auth.dart';
import 'package:tianlai/sync/supabase_session_store.dart';
import 'package:tianlai/sync/sync_queue.dart';
import 'package:tianlai/sync/sync_status.dart';

class _FakeTransport implements SyncTransport {
  final sent = <String>[];

  @override
  Future<void> send(SyncOperation operation) async {
    sent.add(operation.operationId);
  }
}

class _MemorySessionStore implements SupabaseSessionStore {
  _MemorySessionStore(this.session);

  SupabaseAuthSession? session;

  @override
  Future<SupabaseAuthSession?> read() async => session;

  @override
  Future<void> save(SupabaseAuthSession value) async => session = value;

  @override
  Future<void> clear() async => session = null;
}

SupabaseAuthSession _session(DateTime now, String url) => SupabaseAuthSession(
  projectId: syncProjectId(url),
  ownerId: 'owner-audit',
  email: 'owner@example.com',
  accessToken: 'access-audit',
  refreshToken: 'refresh-audit',
  expiresAt: now.add(const Duration(hours: 2)),
);

RecordDraft _draft(String id, String body) => RecordDraft(
  id: id,
  scope: id,
  kind: DraftKind.create,
  entryId: id,
  targetId: null,
  baseRevision: null,
  occurredAt: DateTime(2026, 11, 16),
  title: '散步',
  body: body,
);

/// 与 main.dart 启动同步同一调用形态：best effort，异常不阻断打开 App。
Future<void> _launchSync(CloudSync cloud) =>
    cloud.syncNow().then<void>((_) {}).catchError((Object _) {});

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  late LocalSyncStore store;
  late LocalSyncQueue queue;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-sync-audit-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    store = repository.sync;
    queue = LocalSyncQueue(store);
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<HttpServer> fakeRestServer(int statusCode) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain();
      if (request.method == 'GET' && statusCode == 201) {
        request.response.write('[]');
      } else {
        request.response.statusCode = statusCode;
      }
      await request.response.close();
    });
    return server;
  }

  group('失败分类对齐真实抛出物', () {
    test('传输层连接异常归为网络不可用', () {
      expect(
        classifySyncFailure(const SocketException('failed host lookup')),
        SyncFailureKind.network,
      );
      expect(
        classifySyncFailure(const HandshakeException('handshake failure')),
        SyncFailureKind.network,
      );
      expect(
        classifySyncFailure(TimeoutException('timed out')),
        SyncFailureKind.network,
      );
      expect(
        classifySyncFailure(const TlsException('bad certificate')),
        SyncFailureKind.network,
      );
    });

    test('登录层异常按状态码区分，不把所有 Auth 错误都当登录失效', () {
      expect(
        classifySyncFailure(const SupabaseAuthRequired()),
        SyncFailureKind.authExpired,
      );
      expect(
        classifySyncFailure(const SupabaseAuthError('登录回复缺少会话信息，请稍后重试。')),
        SyncFailureKind.authExpired,
      );
      expect(
        classifySyncFailure(
          const SupabaseAuthError('refresh_token_not_found', statusCode: 400),
        ),
        SyncFailureKind.authExpired,
      );
      expect(
        classifySyncFailure(
          const SupabaseAuthError('登录服务暂时不可用，请稍后重试。', statusCode: 503),
        ),
        SyncFailureKind.serverRejected,
      );
      expect(
        classifySyncFailure(
          const SupabaseAuthError('请求过于频繁，请稍后再试。', statusCode: 429),
        ),
        SyncFailureKind.serverRejected,
      );
    });

    test('同一批 HTTP 状态码分别落到四类，互不吞掉', () {
      expect(
        classifySyncFailure(HttpException('Supabase HTTP 401: jwt expired')),
        SyncFailureKind.authExpired,
      );
      expect(
        classifySyncFailure(HttpException('Supabase HTTP 403: forbidden')),
        SyncFailureKind.authExpired,
      );
      expect(
        classifySyncFailure(HttpException('Supabase HTTP 408: timeout')),
        SyncFailureKind.network,
      );
      expect(
        classifySyncFailure(HttpException('Supabase HTTP 409: duplicate key')),
        SyncFailureKind.contentInvalid,
      );
      expect(
        classifySyncFailure(
          HttpException('Supabase HTTP 422: invalid input syntax'),
        ),
        SyncFailureKind.contentInvalid,
      );
      expect(
        classifySyncFailure(HttpException('Supabase HTTP 503: unavailable')),
        SyncFailureKind.serverRejected,
      );
      // 500 的响应体里出现 conflict 字样时仍按服务器拒绝，不被内容校验吞掉。
      expect(
        classifySyncFailure(
          HttpException('Supabase HTTP 500: deadlock detected on conflict'),
        ),
        SyncFailureKind.serverRejected,
      );
    });

    test('本地内容问题与未配置保持各自归类', () {
      expect(
        classifySyncFailure(
          const SyncOperationConflict('operationId 已用于另一份内容'),
        ),
        SyncFailureKind.contentInvalid,
      );
      // 入队时已校验过本地 JSON，到这里的解析失败来自服务端响应，
      // 归为服务器拒绝，避免让用户白改内容。
      expect(
        classifySyncFailure(const FormatException('unexpected end of input')),
        SyncFailureKind.serverRejected,
      );
      // 未配置项目属于第五类：界面显示“同步未完成”，不冒充四类中任一。
      expect(
        classifySyncFailure(const SupabaseNotConfigured()),
        SyncFailureKind.unknown,
      );
    });

    test('账号隔离异常保留原文，不进四类文案', () {
      const mismatch = SyncOwnerMismatch('owner-a', 'owner-b');
      expect(classifySyncFailure(mismatch), SyncFailureKind.unknown);
      expect('$mismatch', contains('本机资料已绑定另一个账号'));
    });
  });

  group('启动同步路径', () {
    test('启动同步成功后队列清空且记录可读', () async {
      final server = await fakeRestServer(201);
      try {
        await repository.save(_draft('launch-ok', '早上在公园走了两圈。'));
        final url = 'http://${server.address.host}:${server.port}';
        await store.bindOwner('owner-audit', projectUrl: url);
        final cloud = CloudSync(
          repository,
          project: SupabaseProject(
            projectUrl: 'http://${server.address.host}:${server.port}',
            publishableKey: 'publishable-audit',
          ),
          sessionStore: _MemorySessionStore(_session(DateTime.now(), url)),
        );

        final result = await cloud.syncNow();

        expect(result, isNotNull);
        expect(result!.sent, 1);
        expect(result.failed, 0);
        expect(
          (await store.get('launch-ok'))!.status,
          SyncOperationStatus.succeeded,
        );
        final entries = await repository.list();
        expect(entries.single.body, '早上在公园走了两圈。');
      } finally {
        await server.close(force: true);
      }
    });

    test('启动同步失败不阻断打开，本机记录照常可读', () async {
      final server = await fakeRestServer(500);
      try {
        await repository.save(_draft('launch-fail', '夜里下了雨。'));
        final url = 'http://${server.address.host}:${server.port}';
        await store.bindOwner('owner-audit', projectUrl: url);
        final cloud = CloudSync(
          repository,
          project: SupabaseProject(
            projectUrl: 'http://${server.address.host}:${server.port}',
            publishableKey: 'publishable-audit',
          ),
          sessionStore: _MemorySessionStore(_session(DateTime.now(), url)),
        );

        await expectLater(_launchSync(cloud), completes);

        final entries = await repository.list();
        expect(entries.single.body, '夜里下了雨。');
        final failed = await store.get('launch-fail');
        expect(failed!.status, SyncOperationStatus.failed);
        expect(failed.failureKind, SyncFailureKind.serverRejected);
        expect(failed.nextAttemptAt, isNotNull);
      } finally {
        await server.close(force: true);
      }
    });

    test('服务器不可达时归为网络不可用，队列等待重试', () async {
      final server = await fakeRestServer(201);
      final port = server.port;
      await server.close(force: true);
      await repository.save(_draft('launch-offline', '断网时也能打开。'));
      final url = 'http://127.0.0.1:$port';
      await store.bindOwner('owner-audit', projectUrl: url);
      final cloud = CloudSync(
        repository,
        project: SupabaseProject(
          projectUrl: 'http://127.0.0.1:$port',
          publishableKey: 'publishable-audit',
        ),
        sessionStore: _MemorySessionStore(_session(DateTime.now(), url)),
      );

      await expectLater(_launchSync(cloud), completes);

      final failed = await store.get('launch-offline');
      expect(failed!.status, SyncOperationStatus.failed);
      expect(failed.failureKind, SyncFailureKind.network);
      expect(describeSyncOperation(failed).failureLabel, '网络不可用');
      expect(await repository.list(), hasLength(1));
    });
  });

  group('手动同步路径', () {
    test('队列为空时不发请求、不报错', () async {
      final transport = _FakeTransport();
      final result = await queue.runOnce(
        transport: transport,
        now: DateTime(2026, 11, 16, 11),
      );

      expect(result.sent, 0);
      expect(result.failed, 0);
      expect(transport.sent, isEmpty);
      expect(await store.recent(), isEmpty);
      expect(describeQueueSummary(const []), '还没有需要同步的内容。');
    });
  });

  group('冲突路径', () {
    test('冲突项给出重新保存指引，重试不改写本地记录也不重复入队', () async {
      final saved = await repository.save(_draft('conflict-1', '原始内容。'));
      await store.recordConflict(
        operationId: 'conflict-1',
        entityType: 'entry',
        entityId: saved.id,
        localRevision: 1,
        remoteRevision: 2,
        localPayload: '{"body":"原始内容。"}',
        remotePayload: '{"body":"云端内容。"}',
      );

      final conflicted = await store.get('conflict-1');
      expect(conflicted!.status, SyncOperationStatus.conflict);
      expect(conflicted.failureKind, SyncFailureKind.contentInvalid);
      final view = describeSyncOperation(conflicted);
      expect(view.stage, SyncStage.failed);
      expect(view.failureLabel, '内容校验未通过');
      expect(view.nextStep, contains('重新保存'));
      expect(await store.conflicts(), hasLength(1));

      final before = await repository.list();
      final transport = _FakeTransport();
      await store.retry('conflict-1');
      final result = await queue.runOnce(
        transport: transport,
        now: DateTime(2026, 11, 16, 12),
      );

      expect(result.sent, 1);
      expect(transport.sent, ['conflict-1']);
      expect((await store.recent()), hasLength(1));
      expect(
        (await store.get('conflict-1'))!.status,
        SyncOperationStatus.succeeded,
      );
      final after = await repository.list();
      expect(after.length, before.length);
      expect(after.single.body, '原始内容。');
      expect(after.single.revision, before.single.revision);
      // 冲突记录保留，供人工核对云端内容，不因重试被清除。
      expect(await store.conflicts(), hasLength(1));
    });
  });
}
