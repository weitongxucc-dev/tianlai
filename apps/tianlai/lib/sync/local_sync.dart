import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';

enum SyncOperationStatus { pending, sending, succeeded, failed, conflict }

enum SyncMediaState { pending, uploading, ready, failed, deleted }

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

  static Future<void> createSchema(DatabaseExecutor database) async {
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
    final digest = sha256.convert(utf8.encode(payload)).toString();
    final existing = await getOn(executor, operationId);
    if (existing != null) {
      if (existing.payloadSha256 != digest ||
          existing.entityType != entityType ||
          existing.entityId != entityId ||
          existing.kind != kind ||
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

  Future<SyncOperation?> claim(String operationId, {DateTime? now}) async {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final affected = await database.update(
      'sync_operations',
      {
        'status': SyncOperationStatus.sending.name,
        'attempt_count': 1 + ((await get(operationId))?.attemptCount ?? 0),
        'last_attempt_at': timestamp,
        'updated_at': timestamp,
      },
      where: '''operation_id = ? AND status IN (?, ?)
        AND (next_attempt_at IS NULL OR next_attempt_at <= ?)''',
      whereArgs: [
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
        'error': '上次同步在发送中断，已等待重试。',
        'next_attempt_at': timestamp,
        'updated_at': timestamp,
      },
      where: 'status = ?',
      whereArgs: [SyncOperationStatus.sending.name],
    );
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
        'error': '$error',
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

  /// The owner this local database is bound to. The first upload binds the
  /// database to the signed-in account; a different account afterwards never
  /// receives this database's pending operations (PRD account isolation).
  Future<String?> boundOwner() async {
    final rows = await database.query(
      'sync_settings',
      where: 'key = ?',
      whereArgs: ['owner_id'],
    );
    final value = rows.isEmpty ? null : rows.single['value'] as String?;
    return (value == null || value.trim().isEmpty) ? null : value;
  }

  Future<void> bindOwner(String ownerId) => database.insert(
    'sync_settings',
    {'key': 'owner_id', 'value': ownerId},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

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
