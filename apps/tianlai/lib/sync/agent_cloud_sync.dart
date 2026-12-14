import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'local_sync.dart';

enum AgentCloudEntity {
  lifeMetric('life_metric'),
  lifeDiet('life_diet'),
  thread('agent_thread'),
  message('agent_message'),
  memory('agent_memory'),
  task('agent_task'),
  schedule('agent_schedule'),
  connector('agent_connector');

  const AgentCloudEntity(this.wireName);
  final String wireName;
}

class AgentCloudSnapshot {
  const AgentCloudSnapshot({
    required this.operationId,
    required this.revision,
    required this.payload,
    required this.deleted,
  });

  final String operationId;
  final int revision;
  final Map<String, Object?> payload;
  final bool deleted;
}

/// Persists exchange snapshots alongside the outbox. Domain repositories own
/// permission checks and decide when to publish or consume these snapshots.
/// Receiving a snapshot never runs a task, grants access or imports a credential.
class AgentCloudSync {
  const AgentCloudSync(this.store);

  final LocalSyncStore store;

  Future<SyncOperation> enqueue({
    required AgentCloudEntity type,
    required String id,
    required String operationId,
    required int? baseRevision,
    required Map<String, Object?> payload,
    bool deleted = false,
  }) => store.database.transaction(
    (txn) => enqueueOn(
      txn,
      type: type,
      id: id,
      operationId: operationId,
      baseRevision: baseRevision,
      payload: payload,
      deleted: deleted,
    ),
  );

  /// Allows the domain mutation and its outbox operation to use one transaction.
  static Future<SyncOperation> enqueueOn(
    Transaction txn, {
    required AgentCloudEntity type,
    required String id,
    required String operationId,
    required int? baseRevision,
    required Map<String, Object?> payload,
    bool deleted = false,
  }) async {
    _validatePayload(type, payload, deleted: deleted);
    await _createSchema(txn);
    final previous = await LocalSyncStore.getOn(txn, operationId);
    final current = await _head(txn, type, id);
    final revision = (baseRevision ?? 0) + 1;
    if (previous == null &&
        (current?.revision != baseRevision || (deleted && current == null))) {
      throw const SyncOperationConflict('本地同步版本已变化，请重新读取。');
    }
    final parent = previous == null
        ? current?.operationId
        : _decodeChange(previous.payload).parent;
    final operation = await LocalSyncStore.registerOn(
      txn,
      operationId: operationId,
      entityType: type.wireName,
      entityId: id,
      kind: deleted ? 'delete' : 'upsert',
      payload: jsonEncode({'parent_operation_id': parent, 'data': payload}),
      baseRevision: baseRevision,
      localRevision: revision,
      tombstone: deleted,
    );
    if (previous == null) {
      await _saveHead(txn, type, id, operationId, revision, payload, deleted);
    }
    return operation;
  }

  Future<AgentCloudSnapshot?> snapshot(AgentCloudEntity type, String id) async {
    return snapshotOn(store.database, type, id);
  }

  static Future<AgentCloudSnapshot?> snapshotOn(
    DatabaseExecutor db,
    AgentCloudEntity type,
    String id,
  ) async {
    await _createSchema(db);
    return _head(db, type, id);
  }

  /// Replays the checked envelopes that pullRecords persisted using the shared
  /// commit cursor. The inbox state and snapshot/conflict commit together.
  Future<({int applied, int conflicts, int processed})> replayIncoming(
    String owner, {
    void Function()? checkActive,
    Future<bool> Function(
      Transaction txn,
      AgentCloudEntity type,
      String id,
      Map<String, Object?> data,
      AgentCloudSnapshot? previous,
      bool deleted,
    )?
    applyDomain,
  }) async {
    await store.requireOwner(owner);
    return store.database.transaction((txn) async {
      checkActive?.call();
      await _createSchema(txn);
      final pending = await txn.query(
        'sync_inbox',
        where: 'owner_id = ? AND state = ?',
        whereArgs: [owner, 'waiting'],
        orderBy: 'server_cursor',
      );
      var applied = 0;
      var conflicts = 0;
      var processed = 0;
      for (final item in pending) {
        final row =
            jsonDecode(item['envelope'] as String) as Map<String, Object?>;
        final type = _types[row['entity_type']];
        if (type == null) continue;
        processed++;
        final id = row['entity_id'] as String;
        final operationId = row['operation_id'] as String;
        final raw = row['payload'] as String;
        final change = _decodeChange(raw);
        final revision = row['local_revision'] as int;
        final base = row['base_revision'] as int?;
        final deleted = row['tombstone'] as bool;
        _validatePayload(type, change.data, deleted: deleted);
        if (revision != (base ?? 0) + 1 ||
            revision < 1 ||
            (base != null && base < 1) ||
            (base == null) != (change.parent == null) ||
            (deleted && base == null) ||
            row['kind'] != (deleted ? 'delete' : 'upsert')) {
          throw const SyncOperationConflict('远端同步操作的修订无效。');
        }
        final current = await _head(txn, type, id);
        final local = await LocalSyncStore.getOn(txn, operationId);
        var state = 'applied';
        if (local != null &&
            local.entityType == type.wireName &&
            local.entityId == id &&
            local.payload == raw &&
            local.localRevision == revision &&
            local.baseRevision == base &&
            local.tombstone == deleted) {
          // Echo of a local edit. The current local head may already be newer.
        } else if (local == null &&
            current?.operationId == change.parent &&
            current?.revision == base &&
            (applyDomain == null ||
                await applyDomain(
                  txn,
                  type,
                  id,
                  change.data,
                  current,
                  deleted,
                ))) {
          await _saveHead(
            txn,
            type,
            id,
            operationId,
            revision,
            change.data,
            deleted,
          );
          applied++;
        } else {
          await txn.insert('sync_conflicts', {
            'id': 'agent-life:$operationId',
            'operation_id':
                local?.operationId ?? current?.operationId ?? operationId,
            'entity_type': type.wireName,
            'entity_id': id,
            'local_revision': current?.revision ?? local?.localRevision,
            'remote_revision': revision,
            'local_payload_sha256': _digest(jsonEncode(current?.payload)),
            'remote_payload_sha256': _digest(jsonEncode(change.data)),
            'status': 'open',
            'created_at': DateTime.now().millisecondsSinceEpoch,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          conflicts++;
          state = 'conflict';
        }
        await txn.update(
          'sync_inbox',
          {'state': state},
          where: 'operation_id = ?',
          whereArgs: [operationId],
        );
      }
      checkActive?.call();
      return (applied: applied, conflicts: conflicts, processed: processed);
    });
  }

  static final _types = {
    for (final type in AgentCloudEntity.values) type.wireName: type,
  };

  static const _connectorMetadata = {
    'name',
    'provider',
    'account_label',
    'scope',
    'status',
    'read_only',
    'last_access_at',
    'last_sync_at',
    'revoked_at',
  };

  static void _validatePayload(
    AgentCloudEntity type,
    Map<String, Object?> data, {
    required bool deleted,
  }) {
    if (deleted && data.isNotEmpty) {
      throw const SyncInputRejected('删除标记不能包含实体内容。');
    }
    if (type == AgentCloudEntity.connector &&
        data.entries.any(
          (field) =>
              !_connectorMetadata.contains(field.key) ||
              (field.value != null &&
                  (field.key == 'read_only'
                      ? field.value is! bool
                      : field.value is! String)),
        )) {
      throw const SyncInputRejected('连接器同步只允许白名单内的非凭据元数据。');
    }
  }

  static ({String? parent, Map<String, Object?> data}) _decodeChange(
    String raw,
  ) {
    final envelope = jsonDecode(raw);
    if (envelope is! Map<String, Object?> ||
        envelope.keys.any(
          (key) => key != 'parent_operation_id' && key != 'data',
        ) ||
        envelope['data'] is! Map<String, Object?>) {
      throw const SyncOperationConflict('同步实体内容格式无效。');
    }
    final parent = envelope['parent_operation_id'];
    if (parent != null && (parent is! String || parent.isEmpty)) {
      throw const SyncOperationConflict('同步实体缺少有效的上一个操作标识。');
    }
    return (
      parent: parent as String?,
      data: envelope['data'] as Map<String, Object?>,
    );
  }

  static String _digest(String payload) =>
      sha256.convert(utf8.encode(payload)).toString();

  static Future<void> _createSchema(DatabaseExecutor db) => db.execute('''
    CREATE TABLE IF NOT EXISTS sync_agent_life_heads (
      entity_type TEXT NOT NULL, entity_id TEXT NOT NULL,
      operation_id TEXT NOT NULL, revision INTEGER NOT NULL,
      payload TEXT NOT NULL, tombstone INTEGER NOT NULL,
      PRIMARY KEY (entity_type, entity_id)
    )''');

  static Future<AgentCloudSnapshot?> _head(
    DatabaseExecutor db,
    AgentCloudEntity type,
    String id,
  ) async {
    final rows = await db.query(
      'sync_agent_life_heads',
      where: 'entity_type = ? AND entity_id = ?',
      whereArgs: [type.wireName, id],
    );
    final row = rows.firstOrNull;
    if (row == null) return null;
    return AgentCloudSnapshot(
      operationId: row['operation_id'] as String,
      revision: row['revision'] as int,
      payload: jsonDecode(row['payload'] as String) as Map<String, Object?>,
      deleted: row['tombstone'] == 1,
    );
  }

  static Future<void> _saveHead(
    DatabaseExecutor db,
    AgentCloudEntity type,
    String id,
    String operationId,
    int revision,
    Map<String, Object?> payload,
    bool deleted,
  ) async {
    await db.insert('sync_agent_life_heads', {
      'entity_type': type.wireName,
      'entity_id': id,
      'operation_id': operationId,
      'revision': revision,
      'payload': jsonEncode(payload),
      'tombstone': deleted ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
