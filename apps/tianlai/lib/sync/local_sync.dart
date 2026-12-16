import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';
import 'archive_identity.dart';
import 'supabase_auth.dart';

enum SyncOperationStatus { pending, sending, succeeded, failed, conflict }

enum SyncMediaState { pending, uploading, ready, failed, deleted }

/// 同步失败的分类。判定只依赖异常类型名和可读文本，不保存堆栈，
/// 界面据此选择中文文案和可执行的下一步。
enum SyncFailureKind {
  network,
  authExpired,
  serverRejected,
  contentInvalid,
  unknown,
}

/// 入队前的输入校验失败。脏数据在这里被挡住，不会写入 sync_operations。
class SyncInputRejected implements Exception {
  const SyncInputRejected(this.message);

  final String message;

  @override
  String toString() => message;
}

const int maxOperationPayloadBytes = 64 * 1024;
const int maxOperationIdentifierLength = 200;

/// 失败原因在 `error` 列里的存储格式：`kind|可读消息`。
/// 早期写入的行没有前缀，读取时回退到文本分类。
const String _failureSeparator = '|';

bool _containsAny(String haystack, List<String> needles) {
  final lower = haystack.toLowerCase();
  return needles.any((needle) => lower.contains(needle));
}

bool _isNetworkType(String type) =>
    type.contains('SocketException') ||
    type.contains('HandshakeException') ||
    type.contains('TimeoutException') ||
    type.contains('TlsException');

/// 从异常里取出服务端状态码：Supabase Auth 自带字段，REST 从
/// `HTTP nnn` 文本里读。取不到时返回 null，交给类型与文本判定。
int? _statusCodeOf(Object error) {
  if (error is SupabaseAuthError) return error.statusCode;
  final match = RegExp(r'HTTP\s+(\d{3})').firstMatch('$error');
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// 把传输层与登录层的真实异常归到四类用户可见失败。
///
/// 判定顺序固定，避免互相吞掉：
/// 1. 连接类异常类型（Socket/TLS/握手/超时）一律网络不可用；
/// 2. 缺少 access token 是登录失效；
/// 3. 有状态码时按状态码分流（401/403 登录失效，408/504 网络，
///    409/422 内容校验，400/404 在登录请求上是登录失效、在业务请求上
///    是内容校验，429/5xx 服务器拒绝）；
/// 4. 没有状态码时按文本关键词判定；
/// 5. 剩余一律标为未知，不硬塞进四类。
SyncFailureKind classifySyncFailure(Object? error) {
  if (error == null) return SyncFailureKind.unknown;
  final text = '$error';
  final type = error.runtimeType.toString();

  if (_isNetworkType(type)) return SyncFailureKind.network;

  if (type.contains('SupabaseAuthRequired')) {
    return SyncFailureKind.authExpired;
  }

  final status = _statusCodeOf(error);
  if (status != null) {
    if (status == 401 || status == 403) return SyncFailureKind.authExpired;
    if (status == 408 || status == 504) return SyncFailureKind.network;
    if (status == 409 || status == 422) return SyncFailureKind.contentInvalid;
    if (status == 429 || status >= 500) return SyncFailureKind.serverRejected;
    if (status >= 400) {
      // 400/404 在登录请求上意味着凭证或刷新令牌失效；
      // 在业务请求上意味着请求体与表结构不符。
      return error is SupabaseAuthError
          ? SyncFailureKind.authExpired
          : SyncFailureKind.contentInvalid;
    }
  }

  if (_containsAny(text, [
    'socketexception',
    'handshakeexception',
    'timeoutexception',
    'tlsexception',
    'failed host lookup',
    'connection refused',
    'connection closed',
    'connection reset',
    'connection terminated',
    'network is unreachable',
  ])) {
    return SyncFailureKind.network;
  }

  if (_containsAny(text, [
    'jwt',
    'access token',
    'token has expired',
    'invalid claim',
    'refresh token',
  ])) {
    return SyncFailureKind.authExpired;
  }

  if (error is SupabaseAuthError) {
    // 没有状态码的登录错误（例如登录回复缺字段）仍是登录链路问题。
    return SyncFailureKind.authExpired;
  }

  if (type.contains('SyncOperationConflict') ||
      _containsAny(text, [
        'payload_sha256',
        'duplicate key',
        'invalid input syntax',
        '校验',
      ])) {
    return SyncFailureKind.contentInvalid;
  }

  if (type.contains('FormatException')) {
    // 入队阶段已用 jsonDecode 校验过本地内容，走到这里的解析失败通常来自
    // 服务端响应，按服务器拒绝处理，避免让用户误以为自己的记录有问题。
    return SyncFailureKind.serverRejected;
  }

  if (type.contains('HttpException') ||
      _containsAny(text, ['http 4', 'http 5'])) {
    return SyncFailureKind.serverRejected;
  }

  return SyncFailureKind.unknown;
}

/// 写入 `error` 列前的格式化：保留分类前缀，压平换行并截断，
/// 避免把异常堆栈原样存进本地库或展示给用户。
String storeFailureText(Object error) {
  final kind = classifySyncFailure(error);
  final flattened = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
  final message = flattened.length > 160
      ? '${flattened.substring(0, 160)}…'
      : flattened;
  return '${kind.name}$_failureSeparator$message';
}

SyncFailureKind parseFailureKind(String? stored) {
  if (stored == null || stored.trim().isEmpty) return SyncFailureKind.unknown;
  final index = stored.indexOf(_failureSeparator);
  if (index > 0) {
    final token = stored.substring(0, index);
    for (final kind in SyncFailureKind.values) {
      if (kind.name == token) return kind;
    }
  }
  return classifySyncFailure(stored);
}

String? parseFailureMessage(String? stored) {
  if (stored == null || stored.trim().isEmpty) return null;
  final index = stored.indexOf(_failureSeparator);
  final message = (index > 0 ? stored.substring(index + 1) : stored).trim();
  return message.isEmpty ? null : message;
}

/// 入队前的真实边界校验。payload 必须是 JSON 对象或数组，且不超过上限；
/// 标识为空或过长的操作直接拒绝，不进入重试队列。
void validateSyncInput({
  required String operationId,
  required String entityType,
  required String entityId,
  required String kind,
  required String payload,
}) {
  if (operationId.trim().isEmpty) {
    throw const SyncInputRejected('同步操作缺少 operationId，未入队。');
  }
  if (operationId.length > maxOperationIdentifierLength ||
      entityId.length > maxOperationIdentifierLength) {
    throw const SyncInputRejected('同步标识超过上限，未入队。');
  }
  if (entityType.trim().isEmpty ||
      entityId.trim().isEmpty ||
      kind.trim().isEmpty) {
    throw const SyncInputRejected('同步操作缺少实体类型、实体标识或操作类型，未入队。');
  }
  final bytes = utf8.encode(payload);
  if (bytes.isEmpty) {
    throw const SyncInputRejected('同步内容为空，未入队。');
  }
  if (bytes.length > maxOperationPayloadBytes) {
    throw const SyncInputRejected('同步内容超过 $maxOperationPayloadBytes 字节上限，未入队。');
  }
  Object? decoded;
  try {
    decoded = jsonDecode(payload);
  } on FormatException {
    throw const SyncInputRejected('同步内容不是合法 JSON，未入队。');
  }
  if (decoded is! Map && decoded is! List) {
    throw const SyncInputRejected('同步内容必须是 JSON 对象或数组，未入队。');
  }
}

class SyncOperation {
  const SyncOperation({
    required this.operationId,
    required this.entityType,
    required this.entityId,
    required this.kind,
    required this.payload,
    required this.payloadSha256,
    required this.baseRevision,
    required this.localRevision,
    required this.status,
    required this.tombstone,
    required this.error,
    required this.createdAt,
    required this.updatedAt,
    required this.attemptCount,
    required this.nextAttemptAt,
    required this.lastAttemptAt,
  });

  final String operationId;
  final String entityType;
  final String entityId;
  final String kind;
  final String payload;
  final String payloadSha256;
  final int? baseRevision;
  final int? localRevision;
  final SyncOperationStatus status;
  final bool tombstone;
  final String? error;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int attemptCount;
  final DateTime? nextAttemptAt;
  final DateTime? lastAttemptAt;

  /// 失败分类：冲突一律是内容校验问题（本地与远端内容不同），
  /// 不依赖是否写入了错误文本；成功、待上传与上传中为 null。
  SyncFailureKind? get failureKind => switch (status) {
    SyncOperationStatus.failed => parseFailureKind(error),
    SyncOperationStatus.conflict => SyncFailureKind.contentInvalid,
    _ => null,
  };

  /// 可读的失败原因，已去掉分类前缀和换行。
  String? get failureMessage => parseFailureMessage(error);

  factory SyncOperation.fromRow(Map<String, Object?> row) => SyncOperation(
    operationId: row['operation_id'] as String,
    entityType: row['entity_type'] as String,
    entityId: row['entity_id'] as String,
    kind: row['kind'] as String,
    payload: row['payload'] as String? ?? '',
    payloadSha256: row['payload_sha256'] as String,
    baseRevision: row['base_revision'] as int?,
    localRevision: row['local_revision'] as int?,
    status: SyncOperationStatus.values.byName(row['status'] as String),
    tombstone: row['tombstone'] == 1,
    error: row['error'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    attemptCount: row['attempt_count'] as int? ?? 0,
    nextAttemptAt: (row['next_attempt_at'] as int?) == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row['next_attempt_at'] as int),
    lastAttemptAt: (row['last_attempt_at'] as int?) == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row['last_attempt_at'] as int),
  );
}

class SyncMediaStatus {
  const SyncMediaStatus({
    required this.mediaId,
    required this.operationId,
    required this.state,
    required this.bytes,
    required this.sha256,
    required this.error,
    required this.updatedAt,
  });

  final String mediaId;
  final String operationId;
  final SyncMediaState state;
  final int bytes;
  final String? sha256;
  final String? error;
  final DateTime updatedAt;

  factory SyncMediaStatus.fromRow(Map<String, Object?> row) => SyncMediaStatus(
    mediaId: row['media_id'] as String,
    operationId: row['operation_id'] as String,
    state: SyncMediaState.values.byName(row['state'] as String),
    bytes: row['bytes'] as int,
    sha256: row['sha256'] as String?,
    error: row['error'] as String?,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );
}

class SyncConflictRecord {
  const SyncConflictRecord({
    required this.id,
    required this.operationId,
    required this.entityType,
    required this.entityId,
    required this.localRevision,
    required this.remoteRevision,
    required this.localPayloadSha256,
    required this.remotePayloadSha256,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String operationId;
  final String entityType;
  final String entityId;
  final int? localRevision;
  final int? remoteRevision;
  final String localPayloadSha256;
  final String remotePayloadSha256;
  final String status;
  final DateTime createdAt;

  factory SyncConflictRecord.fromRow(Map<String, Object?> row) =>
      SyncConflictRecord(
        id: row['id'] as String,
        operationId: row['operation_id'] as String,
        entityType: row['entity_type'] as String,
        entityId: row['entity_id'] as String,
        localRevision: row['local_revision'] as int?,
        remoteRevision: row['remote_revision'] as int?,
        localPayloadSha256: row['local_payload_sha256'] as String,
        remotePayloadSha256: row['remote_payload_sha256'] as String,
        status: row['status'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
      );
}

class SyncOperationConflict implements Exception {
  const SyncOperationConflict(this.message);
  final String message;
  @override
  String toString() => message;
}

class SyncOwnerMismatch implements Exception {
  const SyncOwnerMismatch(this.bound, this.requested);
  final String bound;
  final String requested;

  @override
  String toString() =>
      '本机资料已绑定另一个账号（$bound），不能上传到账号 $requested。为避免混淆，这份资料保持只在本机使用。';
}

class LocalSyncStore {
  LocalSyncStore(this.database);

  final Database database;

  static Future<void> createInbox(DatabaseExecutor db) => db.execute(
    '''CREATE TABLE IF NOT EXISTS sync_inbox (server_cursor INTEGER PRIMARY KEY, owner_id TEXT NOT NULL, operation_id TEXT NOT NULL UNIQUE, envelope TEXT NOT NULL, state TEXT NOT NULL)''',
  );

  static Future<void> createSchema(DatabaseExecutor database) async {
    await createInbox(database);
    await database.execute('''CREATE TABLE IF NOT EXISTS sync_operations (
      operation_id TEXT PRIMARY KEY,
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      payload_sha256 TEXT NOT NULL,
      payload TEXT NOT NULL,
      base_revision INTEGER,
      local_revision INTEGER,
      status TEXT NOT NULL,
      tombstone INTEGER NOT NULL CHECK(tombstone IN (0, 1)),
      error TEXT,
      attempt_count INTEGER NOT NULL DEFAULT 0,
      next_attempt_at INTEGER,
      last_attempt_at INTEGER,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await database.execute('''CREATE INDEX IF NOT EXISTS sync_operations_status
      ON sync_operations(status, updated_at)''');
    await database.execute('''CREATE TABLE IF NOT EXISTS sync_media_states (
      media_id TEXT PRIMARY KEY,
      operation_id TEXT NOT NULL UNIQUE,
      state TEXT NOT NULL,
      bytes INTEGER NOT NULL DEFAULT 0,
      sha256 TEXT,
      error TEXT,
      updated_at INTEGER NOT NULL)''');
    await database.execute('''CREATE TABLE IF NOT EXISTS sync_conflicts (
      id TEXT PRIMARY KEY,
      operation_id TEXT NOT NULL,
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      local_revision INTEGER,
      remote_revision INTEGER,
      local_payload_sha256 TEXT NOT NULL,
      remote_payload_sha256 TEXT NOT NULL,
      status TEXT NOT NULL,
      created_at INTEGER NOT NULL)''');
    await database.execute('''CREATE TABLE IF NOT EXISTS sync_settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL)''');
  }

  Future<SyncOperation?> get(String operationId) async =>
      getOn(database, operationId);

  static Future<SyncOperation?> getOn(
    DatabaseExecutor executor,
    String operationId,
  ) async {
    final rows = await executor.query(
      'sync_operations',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    return rows.isEmpty ? null : SyncOperation.fromRow(rows.single);
  }

  Future<List<SyncOperation>> pending({int limit = 100}) async {
    final rows = await database.query(
      'sync_operations',
      where: 'status IN (?, ?, ?)',
      whereArgs: [
        SyncOperationStatus.pending.name,
        SyncOperationStatus.failed.name,
        SyncOperationStatus.conflict.name,
      ],
      orderBy: 'updated_at, operation_id',
      limit: limit,
    );
    return rows.map(SyncOperation.fromRow).toList();
  }

  Future<List<SyncOperation>> due({DateTime? now, int limit = 10}) async {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final rows = await database.rawQuery(
      '''SELECT * FROM sync_operations
      WHERE status IN (?, ?)
      AND (next_attempt_at IS NULL OR next_attempt_at <= ?)
      ORDER BY updated_at, operation_id LIMIT ?''',
      [
        SyncOperationStatus.pending.name,
        SyncOperationStatus.failed.name,
        timestamp,
        limit,
      ],
    );
    return rows.map(SyncOperation.fromRow).toList();
  }

  /// 指定多条操作中的可发送项，用于单条与批量重试，不受普通轮次 limit 影响。
  Future<List<SyncOperation>> dueIds(
    Set<String> operationIds, {
    DateTime? now,
  }) async {
    if (operationIds.isEmpty) return const [];
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final placeholders = List.filled(operationIds.length, '?').join(', ');
    final rows = await database.rawQuery(
      '''SELECT * FROM sync_operations
      WHERE operation_id IN ($placeholders)
      AND status IN (?, ?)
      AND (next_attempt_at IS NULL OR next_attempt_at <= ?)
      ORDER BY updated_at, operation_id''',
      [
        ...operationIds,
        SyncOperationStatus.pending.name,
        SyncOperationStatus.failed.name,
        timestamp,
      ],
    );
    return rows.map(SyncOperation.fromRow).toList();
  }

  Future<SyncOperation> register({
    required String operationId,
    required String entityType,
    required String entityId,
    required String kind,
    required String payload,
    int? baseRevision,
    int? localRevision,
    bool tombstone = false,
  }) => database.transaction(
    (transaction) => registerOn(
      transaction,
      operationId: operationId,
      entityType: entityType,
      entityId: entityId,
      kind: kind,
      payload: payload,
      baseRevision: baseRevision,
      localRevision: localRevision,
      tombstone: tombstone,
    ),
  );

  static Future<SyncOperation> registerOn(
    DatabaseExecutor executor, {
    required String operationId,
    required String entityType,
    required String entityId,
    required String kind,
    required String payload,
    int? baseRevision,
    int? localRevision,
    bool tombstone = false,
  }) async {
    validateSyncInput(
      operationId: operationId,
      entityType: entityType,
      entityId: entityId,
      kind: kind,
      payload: payload,
    );
    final digest = sha256.convert(utf8.encode(payload)).toString();
    final existing = await getOn(executor, operationId);
    if (existing != null) {
      if (existing.payloadSha256 != digest ||
          existing.entityType != entityType ||
          existing.entityId != entityId ||
          existing.kind != kind ||
          existing.baseRevision != baseRevision ||
          existing.localRevision != localRevision ||
          existing.tombstone != tombstone) {
        throw const SyncOperationConflict('同步 operationId 已用于另一份内容，已拒绝覆盖。');
      }
      return existing;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await executor.insert('sync_operations', {
      'operation_id': operationId,
      'entity_type': entityType,
      'entity_id': entityId,
      'kind': kind,
      'payload_sha256': digest,
      'payload': payload,
      'base_revision': baseRevision,
      'local_revision': localRevision,
      'status': SyncOperationStatus.pending.name,
      'tombstone': tombstone ? 1 : 0,
      'error': null,
      'attempt_count': 0,
      'next_attempt_at': null,
      'last_attempt_at': null,
      'created_at': now,
      'updated_at': now,
    });
    return (await getOn(executor, operationId))!;
  }

  Future<void> setStatus(
    String operationId,
    SyncOperationStatus status, {
    String? error,
  }) async {
    final affected = await database.update(
      'sync_operations',
      {
        'status': status.name,
        'error': error,
        if (status == SyncOperationStatus.succeeded) 'next_attempt_at': null,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    if (affected != 1) throw const RecordConflict('同步操作不存在。');
  }

  Future<List<SyncOperation>> failedOperations({Set<String>? only}) async {
    if (only != null && only.isEmpty) return const [];
    final rows = await database.query(
      'sync_operations',
      where: only == null
          ? 'status = ?'
          : 'status = ? AND operation_id IN (${List.filled(only.length, '?').join(',')})',
      whereArgs: [SyncOperationStatus.failed.name, ...?only],
      orderBy: 'updated_at, operation_id',
    );
    return rows.map(SyncOperation.fromRow).toList();
  }

  Future<SyncOperation?> claim(
    String operationId, {
    DateTime? now,
    bool retryFailed = false,
  }) async {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final affected = await database.update(
      'sync_operations',
      {
        'status': SyncOperationStatus.sending.name,
        'attempt_count': 1 + ((await get(operationId))?.attemptCount ?? 0),
        'last_attempt_at': timestamp,
        'updated_at': timestamp,
      },
      where: retryFailed
          ? 'operation_id = ? AND status = ?'
          : '''operation_id = ? AND status IN (?, ?)
        AND (next_attempt_at IS NULL OR next_attempt_at <= ?)''',
      whereArgs: retryFailed
          ? [operationId, SyncOperationStatus.failed.name]
          : [
              operationId,
              SyncOperationStatus.pending.name,
              SyncOperationStatus.failed.name,
              timestamp,
            ],
    );
    return affected == 0 ? null : get(operationId);
  }

  Future<void> recoverSending({DateTime? now}) async {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await database.update(
      'sync_operations',
      {
        'status': SyncOperationStatus.failed.name,
        'error': '${SyncFailureKind.network.name}|上次同步在发送中断，已等待重试。',
        'next_attempt_at': timestamp,
        'updated_at': timestamp,
      },
      where: 'status = ?',
      whereArgs: [SyncOperationStatus.sending.name],
    );
  }

  /// 单条重试：只把这一条恢复为立即可发送。operationId 不变，
  /// 服务端 upsert 仍按同一主键合并，不会产生重复记录。
  Future<SyncOperation?> retry(String operationId, {DateTime? now}) async {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final affected = await database.update(
      'sync_operations',
      {
        'status': SyncOperationStatus.pending.name,
        'next_attempt_at': null,
        'updated_at': timestamp,
      },
      where: 'operation_id = ? AND status IN (?, ?, ?)',
      whereArgs: [
        operationId,
        SyncOperationStatus.pending.name,
        SyncOperationStatus.failed.name,
        SyncOperationStatus.conflict.name,
      ],
    );
    return affected == 0 ? null : get(operationId);
  }

  /// 全部重试：清空退避时间，让队列在下一次同步里重新尝试。
  Future<int> retryAll({DateTime? now}) async {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return database.update(
      'sync_operations',
      {
        'status': SyncOperationStatus.pending.name,
        'next_attempt_at': null,
        'updated_at': timestamp,
      },
      where: 'status IN (?, ?)',
      whereArgs: [
        SyncOperationStatus.failed.name,
        SyncOperationStatus.conflict.name,
      ],
    );
  }

  /// 界面用的最近操作列表，包含已上传的条目。
  Future<List<SyncOperation>> recent({int limit = 20}) async {
    final rows = await database.query(
      'sync_operations',
      orderBy: 'updated_at DESC, operation_id',
      limit: limit,
    );
    return rows.map(SyncOperation.fromRow).toList();
  }

  Future<void> markSuccess(String operationId, {DateTime? now}) async {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final affected = await database.update(
      'sync_operations',
      {
        'status': SyncOperationStatus.succeeded.name,
        'error': null,
        'next_attempt_at': null,
        'updated_at': timestamp,
      },
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    if (affected != 1) throw const RecordConflict('同步操作不存在。');
  }

  Future<void> markFailure(
    String operationId,
    Object error, {
    DateTime? now,
    Duration baseDelay = const Duration(seconds: 5),
    Duration maxDelay = const Duration(hours: 1),
  }) async {
    final current = await get(operationId);
    if (current == null) throw const RecordConflict('同步操作不存在。');
    final attempt = current.attemptCount.clamp(1, 30);
    final multiplier = 1 << (attempt - 1).clamp(0, 10);
    final delay = Duration(
      milliseconds: (baseDelay.inMilliseconds * multiplier).clamp(
        0,
        maxDelay.inMilliseconds,
      ),
    );
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await database.update(
      'sync_operations',
      {
        'status': SyncOperationStatus.failed.name,
        'error': storeFailureText(error),
        'next_attempt_at': timestamp + delay.inMilliseconds,
        'updated_at': timestamp,
      },
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
  }

  Future<SyncOperation> markDeleted({
    required String operationId,
    required String entityType,
    required String entityId,
    required String payload,
    int? baseRevision,
  }) async {
    final operation = await register(
      operationId: operationId,
      entityType: entityType,
      entityId: entityId,
      kind: 'delete',
      payload: payload,
      baseRevision: baseRevision,
      tombstone: true,
    );
    return operation;
  }

  Future<SyncMediaStatus> setMediaState({
    required String mediaId,
    required String operationId,
    required SyncMediaState state,
    int bytes = 0,
    String? sha256,
    String? error,
  }) async {
    return database.transaction(
      (transaction) => setMediaStateOn(
        transaction,
        mediaId: mediaId,
        operationId: operationId,
        state: state,
        bytes: bytes,
        sha256: sha256,
        error: error,
      ),
    );
  }

  static Future<SyncMediaStatus> setMediaStateOn(
    DatabaseExecutor executor, {
    required String mediaId,
    required String operationId,
    required SyncMediaState state,
    int bytes = 0,
    String? sha256,
    String? error,
  }) async {
    await registerOn(
      executor,
      operationId: operationId,
      entityType: 'media',
      entityId: mediaId,
      kind: 'upload',
      payload: jsonEncode({'mediaId': mediaId, 'operationId': operationId}),
    );
    final rows = await executor.query(
      'sync_media_states',
      where: 'media_id = ?',
      whereArgs: [mediaId],
    );
    if (rows.isNotEmpty && rows.single['operation_id'] != operationId) {
      throw const SyncOperationConflict('同一媒体已绑定另一份上传操作。');
    }
    await executor.insert('sync_media_states', {
      'media_id': mediaId,
      'operation_id': operationId,
      'state': state.name,
      'bytes': bytes,
      'sha256': sha256,
      'error': error,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    final result = await executor.query(
      'sync_media_states',
      where: 'media_id = ?',
      whereArgs: [mediaId],
    );
    return SyncMediaStatus.fromRow(result.single);
  }

  Future<SyncMediaStatus?> media(String mediaId) async {
    final rows = await database.query(
      'sync_media_states',
      where: 'media_id = ?',
      whereArgs: [mediaId],
    );
    return rows.isEmpty ? null : SyncMediaStatus.fromRow(rows.single);
  }

  Future<SyncConflictRecord> recordConflict({
    required String operationId,
    required String entityType,
    required String entityId,
    required int? localRevision,
    required int? remoteRevision,
    required String localPayload,
    required String remotePayload,
  }) async {
    final id = const Uuid().v4();
    await database.insert('sync_conflicts', {
      'id': id,
      'operation_id': operationId,
      'entity_type': entityType,
      'entity_id': entityId,
      'local_revision': localRevision,
      'remote_revision': remoteRevision,
      'local_payload_sha256': sha256
          .convert(utf8.encode(localPayload))
          .toString(),
      'remote_payload_sha256': sha256
          .convert(utf8.encode(remotePayload))
          .toString(),
      'status': 'open',
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    await setStatus(operationId, SyncOperationStatus.conflict);
    return (await conflicts()).firstWhere((item) => item.id == id);
  }

  /// Owner explicitly confirmed for this database. Uploads are read-only
  /// with respect to the binding.
  static Future<({String? owner, String? project})> readBinding(
    DatabaseExecutor db,
  ) async {
    final rows = await db.query(
      'sync_settings',
      where: 'key IN (?, ?)',
      whereArgs: ['owner_id', 'project_id'],
    );
    final values = {for (final row in rows) row['key']: row['value'] as String};
    final owner = values['owner_id'];
    final project = values['project_id'];
    if ((owner != null && owner.trim().isEmpty) ||
        (project != null && (owner == null || !isSyncProjectId(project)))) {
      throw const SyncInputRejected('本机资料的账号归属异常，已暂停同步。');
    }
    return (owner: owner, project: project);
  }

  Future<String?> boundOwner() async => (await readBinding(database)).owner;

  Future<void> requireOwner(String ownerId, {String? projectUrl}) async {
    final binding = await readBinding(database);
    if (binding.owner == null) {
      throw const SyncInputRejected('请先确认本机资料要同步到哪个账号。');
    }
    if (binding.owner != ownerId) {
      throw SyncOwnerMismatch(binding.owner!, ownerId);
    }
    if (projectUrl != null && binding.project != syncProjectId(projectUrl)) {
      throw const SyncInputRejected('云端服务尚未核对或已变更，已暂停同步。');
    }
  }

  Future<void> bindOwner(String ownerId, {required String projectUrl}) =>
      database.transaction(
        (txn) => bindOn(txn, ownerId, syncProjectId(projectUrl)),
      );

  /// Both fields commit together. Old backups can carry an owner without a
  /// service identity. They must stay offline until the user confirms again.
  static Future<void> bindOn(
    DatabaseExecutor txn,
    String ownerId,
    String? projectId,
  ) async {
    if (ownerId.trim().isEmpty) throw const SyncInputRejected('账号无效。');
    final current = await readBinding(txn);
    if (current.owner != null && current.owner != ownerId) {
      throw SyncOwnerMismatch(current.owner!, ownerId);
    }
    if (current.project != null && current.project != projectId) {
      throw const SyncInputRejected('本机资料已关联其他云端服务。');
    }
    if (projectId != null && !isSyncProjectId(projectId)) {
      throw const SyncInputRejected('云端项目标识无效。');
    }
    if (current.owner == null) {
      await txn.insert('sync_settings', {'key': 'owner_id', 'value': ownerId});
    }
    if (current.project == null && projectId != null) {
      await txn.insert('sync_settings', {
        'key': 'project_id',
        'value': projectId,
      });
    }
  }

  Future<List<SyncConflictRecord>> conflicts() async {
    final rows = await database.query(
      'sync_conflicts',
      where: 'status = ?',
      whereArgs: ['open'],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(SyncConflictRecord.fromRow).toList();
  }
}
