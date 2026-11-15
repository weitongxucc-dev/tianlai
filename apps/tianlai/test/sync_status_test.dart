import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/sync_queue.dart';
import 'package:tianlai/sync/sync_status.dart';

class _FakeTransport implements SyncTransport {
  _FakeTransport({this.error});

  Object? error;
  final sent = <String>[];

  @override
  Future<void> send(SyncOperation operation) async {
    final failure = error;
    if (failure != null) throw failure;
    sent.add(operation.operationId);
  }
}

SyncOperation _operation(
  SyncOperationStatus status, {
  String? error,
  String payload = '{"title":"一次散步"}',
  String operationId = 'op-1',
  String kind = 'create',
  int attemptCount = 1,
}) => SyncOperation(
  operationId: operationId,
  entityType: 'entry',
  entityId: 'entry-1',
  kind: kind,
  payload: payload,
  payloadSha256: 'digest',
  baseRevision: null,
  localRevision: 1,
  status: status,
  tombstone: false,
  error: error,
  createdAt: DateTime(2026, 11, 15, 9),
  updatedAt: DateTime(2026, 11, 15, 9),
  attemptCount: attemptCount,
  nextAttemptAt: null,
  lastAttemptAt: null,
);

RecordDraft _draft(String id, String body) => RecordDraft(
  id: id,
  scope: id,
  kind: DraftKind.create,
  entryId: id,
  targetId: null,
  baseRevision: null,
  occurredAt: DateTime(2026, 11, 15),
  title: '散步',
  body: body,
);

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  late LocalSyncStore store;
  late LocalSyncQueue queue;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-sync-status-');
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

  Future<SyncOperation> enqueue(String id, {String? payload}) => store.register(
    operationId: id,
    entityType: 'entry',
    entityId: 'entry-$id',
    kind: 'create',
    payload: payload ?? jsonEncode({'title': '记录 $id', 'body': '内容'}),
    localRevision: 1,
  );

  group('状态映射', () {
    test('内部状态映射为用户可见的四个阶段', () {
      final pending = describeSyncOperation(
        _operation(SyncOperationStatus.pending),
      );
      expect(pending.stage, SyncStage.pending);
      expect(pending.stageLabel, '待上传');

      final uploading = describeSyncOperation(
        _operation(SyncOperationStatus.sending),
      );
      expect(uploading.stage, SyncStage.uploading);
      expect(uploading.stageLabel, '上传中');

      final uploaded = describeSyncOperation(
        _operation(SyncOperationStatus.succeeded),
      );
      expect(uploaded.stage, SyncStage.uploaded);
      expect(uploaded.stageLabel, '已上传');
      expect(uploaded.canRetry, isFalse);

      final failed = describeSyncOperation(
        _operation(
          SyncOperationStatus.failed,
          error: '${SyncFailureKind.network.name}|连接失败',
        ),
      );
      expect(failed.stage, SyncStage.failed);
      expect(failed.stageLabel, '失败');
      expect(failed.canRetry, isTrue);
    });

    test('冲突状态同样呈现为失败，不向用户暴露内部枚举', () {
      final conflict = describeSyncOperation(
        _operation(SyncOperationStatus.conflict, error: 'payload_sha256 不一致'),
      );
      expect(conflict.stage, SyncStage.failed);
      expect(conflict.stageLabel, '失败');
      expect(conflict.failureLabel, '内容校验未通过');
    });

    test('标题来自入队内容，缺失或损坏时回退到中性描述', () {
      expect(describeSyncOperation(_operation(SyncOperationStatus.pending)).title, '一次散步');
      expect(
        describeSyncOperation(
          _operation(SyncOperationStatus.pending, payload: 'not-json'),
        ).title,
        '一条记录',
      );
      expect(
        describeSyncOperation(
          _operation(
            SyncOperationStatus.pending,
            payload: '{"body":""}',
            kind: 'delete',
          ),
        ).title,
        '一条删除操作',
      );
    });
  });

  group('失败分类', () {
    test('四类失败各有中文文案与可执行的下一步', () {
      final network = classifySyncFailure(
        const SocketException('failed host lookup'),
      );
      expect(network, SyncFailureKind.network);
      expect(describeFailureKind(network).label, '网络不可用');
      expect(describeFailureKind(network).nextStep, contains('检查网络'));

      final expired = classifySyncFailure(
        Exception('401 Unauthorized: JWT expired'),
      );
      expect(expired, SyncFailureKind.authExpired);
      expect(describeFailureKind(expired).label, '登录已失效');
      expect(describeFailureKind(expired).nextStep, contains('重新登录'));

      final rejected = classifySyncFailure(
        HttpException('Supabase HTTP 503: upstream unavailable'),
      );
      expect(rejected, SyncFailureKind.serverRejected);
      expect(describeFailureKind(rejected).label, '服务器拒绝');

      final invalid = classifySyncFailure(
        HttpException('Supabase HTTP 409: duplicate key value'),
      );
      expect(invalid, SyncFailureKind.contentInvalid);
      expect(describeFailureKind(invalid).label, '内容校验未通过');
    });

    test('登录失效的失败项在队列视图里给出重新登录提示', () {
      final view = describeSyncOperation(
        _operation(
          SyncOperationStatus.failed,
          error: '${SyncFailureKind.authExpired.name}|toke 已过期',
        ),
      );
      expect(view.failureKind, SyncFailureKind.authExpired);
      expect(view.failureLabel, '登录已失效');
      expect(view.nextStep, contains('重新登录'));
    });

    test('存储的失败原因压平换行并截断，不留堆栈', () {
      final stored = storeFailureText(
        Exception('第一行错误\n${StackTrace.current}'),
      );
      expect(stored.contains('\n'), isFalse);
      expect(stored.length, lessThan(200));
      expect(stored.startsWith('${SyncFailureKind.unknown.name}|'), isTrue);

      final long = storeFailureText(Exception('错' * 400));
      expect(long.length, lessThan(200));
    });

    test('早期没有分类前缀的行按文本回退分类', () {
      expect(parseFailureKind('SocketException: 连接被拒绝'), SyncFailureKind.network);
      expect(parseFailureKind('401 invalid access token'), SyncFailureKind.authExpired);
      expect(parseFailureKind('payload_sha256 不一致'), SyncFailureKind.contentInvalid);
      expect(parseFailureKind('HTTP 500'), SyncFailureKind.serverRejected);
      expect(parseFailureKind(null), SyncFailureKind.unknown);
    });
  });

  group('重试', () {
    test('单条重试沿用同一 operationId，不新增队列行', () async {
      await enqueue('retry-one');
      final transport = _FakeTransport(
        error: const SocketException('connection refused'),
      );
      final first = await queue.runOnce(
        transport: transport,
        now: DateTime(2026, 11, 15, 10),
      );
      expect(first.failed, 1);
      expect((await store.get('retry-one'))!.status, SyncOperationStatus.failed);

      transport.error = null;
      final restored = await store.retry('retry-one');
      expect(restored!.status, SyncOperationStatus.pending);
      final second = await queue.runOnce(
        transport: transport,
        only: {'retry-one'},
        now: DateTime(2026, 11, 15, 10, 1),
      );

      expect(second.sent, 1);
      expect(second.failed, 0);
      expect(transport.sent, ['retry-one']);
      final rows = await store.recent();
      expect(rows.length, 1);
      expect(rows.single.operationId, 'retry-one');
      expect(rows.single.status, SyncOperationStatus.succeeded);
      expect(rows.single.attemptCount, 2);
    });

    test('单条重试只发送这一条，不连带其它失败项', () async {
      await enqueue('retry-a');
      await enqueue('retry-b');
      final failing = _FakeTransport(
        error: const SocketException('connection refused'),
      );
      await queue.runOnce(transport: failing, now: DateTime(2026, 11, 15, 11));

      final transport = _FakeTransport();
      await store.retry('retry-a');
      final result = await queue.runOnce(
        transport: transport,
        only: {'retry-a'},
        now: DateTime(2026, 11, 15, 11, 1),
      );

      expect(result.sent, 1);
      expect(transport.sent, ['retry-a']);
      expect((await store.get('retry-a'))!.status, SyncOperationStatus.succeeded);
      expect((await store.get('retry-b'))!.status, SyncOperationStatus.failed);
    });

    test('全部重试清空退避时间并在下一轮整队列上传', () async {
      await enqueue('retry-all-a');
      await enqueue('retry-all-b');
      final failing = _FakeTransport(
        error: const SocketException('network is unreachable'),
      );
      await queue.runOnce(transport: failing, now: DateTime(2026, 11, 15, 12));

      final restored = await store.retryAll(now: DateTime(2026, 11, 15, 12, 5));
      expect(restored, 2);
      final transport = _FakeTransport();
      final result = await queue.runOnce(
        transport: transport,
        now: DateTime(2026, 11, 15, 12, 5),
      );

      expect(result.sent, 2);
      expect(transport.sent.toSet(), {'retry-all-a', 'retry-all-b'});
      expect((await store.recent()).length, 2);
    });

    test('重试未到期的失败项时立即发送，不等待退避', () async {
      await enqueue('retry-backoff');
      final failing = _FakeTransport(
        error: const SocketException('connection closed'),
      );
      final now = DateTime(2026, 11, 15, 13);
      await queue.runOnce(transport: failing, now: now);
      final scheduled = await store.get('retry-backoff');
      expect(scheduled!.nextAttemptAt!.isAfter(now), isTrue);

      final transport = _FakeTransport();
      await store.retry('retry-backoff');
      final result = await queue.runOnce(
        transport: transport,
        now: now.add(const Duration(seconds: 1)),
      );
      expect(result.sent, 1);
    });
  });

  group('脏数据不入队', () {
    test('非法 JSON 被拒绝且队列保持为空', () async {
      await expectLater(
        enqueue('dirty-json', payload: 'not-json'),
        throwsA(isA<SyncInputRejected>()),
      );
      expect(await store.recent(), isEmpty);
    });

    test('空内容、空标识、超长标识与超大内容都被拒绝', () async {
      await expectLater(
        enqueue('dirty-empty', payload: ''),
        throwsA(isA<SyncInputRejected>()),
      );
      await expectLater(
        store.register(
          operationId: 'dirty-entity',
          entityType: 'entry',
          entityId: '   ',
          kind: 'create',
          payload: '{"title":"x"}',
        ),
        throwsA(isA<SyncInputRejected>()),
      );
      await expectLater(
        enqueue('a' * (maxOperationIdentifierLength + 1)),
        throwsA(isA<SyncInputRejected>()),
      );
      await expectLater(
        enqueue(
          'dirty-large',
          payload: jsonEncode({'body': 'x' * (maxOperationPayloadBytes + 1)}),
        ),
        throwsA(isA<SyncInputRejected>()),
      );
      expect(await store.recent(), isEmpty);
    });

    test('非对象标量内容被拒绝，合法数组仍然入队', () async {
      await expectLater(
        enqueue('dirty-scalar', payload: '"just-a-string"'),
        throwsA(isA<SyncInputRejected>()),
      );
      await enqueue('clean-array', payload: '[{"title":"批量"}]');
      expect((await store.recent()).single.operationId, 'clean-array');
    });
  });

  group('失败不影响本地', () {
    test('同步失败后本地记录仍完整可读', () async {
      final saved = await repository.save(_draft('local-keep', '今天风很大。'));
      final transport = _FakeTransport(
        error: HttpException('Supabase HTTP 500: boom'),
      );
      final result = await queue.runOnce(
        transport: transport,
        now: DateTime(2026, 11, 15, 14),
      );

      expect(result.failed, 1);
      expect(result.sent, 0);
      final entries = await repository.list();
      expect(entries.length, 1);
      expect(entries.single.id, saved.id);
      expect(entries.single.body, '今天风很大。');
      expect((await repository.get(saved.id)).body, '今天风很大。');
    });

    test('队列摘要把失败与成功的数量说清楚', () {
      expect(describeQueueSummary(const []), '还没有需要同步的内容。');
      final summary = describeQueueSummary([
        _operation(SyncOperationStatus.pending, operationId: 'a'),
        _operation(
          SyncOperationStatus.failed,
          operationId: 'b',
          error: '${SyncFailureKind.network.name}|连接失败',
        ),
        _operation(SyncOperationStatus.succeeded, operationId: 'c'),
      ]);
      expect(summary, contains('1 条失败待重试'));
      expect(summary, contains('1 条待上传'));
      expect(summary, contains('1 条已上传'));
    });
  });
}
