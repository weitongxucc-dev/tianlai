import 'dart:async';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'connector_contract.dart';
import 'connector_credential_store.dart';

enum ConnectorAuditAction {
  refreshTasks('refresh_tasks'),
  search('search'),
  readItem('read_item'),
  readDocument('read_document'),
  listChatMessages('list_chat_messages');

  const ConnectorAuditAction(this.storageName);

  final String storageName;
}

typedef ConnectorAudit = ({
  String id,
  String connectorId,
  ConnectorAuditAction action,
  String querySummary,
  int resultCount,
  String status,
  String? error,
  int? durationMs,
  DateTime createdAt,
});

class ConnectorRegistry {
  ConnectorRegistry(this._database, this._credentials);

  final Database _database;
  final ConnectorCredentialStore _credentials;
  final _revocations = StreamController<String>.broadcast(sync: true);
  static const _uuid = Uuid();

  /// Live adapters discard their in-memory authorization when revoked locally.
  Stream<String> get revocations => _revocations.stream;

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS agent_connectors (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        display_name TEXT NOT NULL,
        permission TEXT NOT NULL CHECK(permission IN ('read_only', 'confirm_write')),
        status TEXT NOT NULL CHECK(status IN ('active', 'paused', 'revoked')),
        config_json TEXT NOT NULL DEFAULT '{}',
        operation_id TEXT NOT NULL UNIQUE,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS agent_connector_audits (
        id TEXT PRIMARY KEY,
        connector_id TEXT NOT NULL REFERENCES agent_connectors(id) ON DELETE CASCADE,
        action TEXT NOT NULL,
        query_summary TEXT NOT NULL,
        result_count INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        error TEXT,
        duration_ms INTEGER,
        created_at INTEGER NOT NULL
      )
    ''');
  }

  Future<ConnectorAccount> register({
    required ConnectorKind kind,
    required String displayName,
    ConnectorPermission permission = ConnectorPermission.readOnly,
    String configJson = '{}',
    Map<String, String> secrets = const {},
  }) async {
    final name = displayName.trim();
    if (name.isEmpty) throw const ConnectorFailure('请填写连接器名称。');
    final credentials = Map<String, String>.unmodifiable(secrets);
    final config = _validatedConfig(configJson, name, credentials.values);
    final now = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch,
      isUtc: true,
    );
    final account = ConnectorAccount(
      id: _uuid.v4(),
      kind: kind,
      displayName: name,
      permission: permission,
      configJson: config,
      operationId: _uuid.v4(),
      createdAt: now,
      updatedAt: now,
    );
    var attemptedCredentialWrite = false;
    try {
      await _database.transaction((db) async {
        await db.insert('agent_connectors', {
          'id': account.id,
          'kind': kind.name,
          'display_name': name,
          'permission': permission.storageName,
          'status': account.status.name,
          'config_json': config,
          'operation_id': account.operationId,
          'created_at': now.millisecondsSinceEpoch,
          'updated_at': now.millisecondsSinceEpoch,
        });
        if (credentials.isNotEmpty) {
          attemptedCredentialWrite = true;
          await _credentials.write(account.id, credentials);
        }
      });
    } catch (_) {
      if (attemptedCredentialWrite) await _credentials.delete(account.id);
      rethrow;
    }
    return account;
  }

  Future<ConnectorAccount?> account(String id) async {
    final rows = await _database.query(
      'agent_connectors',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return ConnectorAccount(
      id: row['id'] as String,
      kind: ConnectorKind.values.byName(row['kind'] as String),
      displayName: row['display_name'] as String,
      permission: ConnectorPermission.values.firstWhere(
        (permission) => permission.storageName == row['permission'],
      ),
      status: ConnectorStatus.values.byName(row['status'] as String),
      configJson: row['config_json'] as String,
      operationId: row['operation_id'] as String,
      createdAt: _timestamp(row['created_at'] as int),
      updatedAt: _timestamp(row['updated_at'] as int),
    );
  }

  Future<void> pause(String id) async {
    await _changeStatus(id, ConnectorStatus.paused);
    _revocations.add(id);
  }

  Future<void> resume(String id) => _changeStatus(id, ConnectorStatus.active);

  Future<void> revoke(String id) async {
    // Persist the block first. A failed Keystore deletion must never reactivate
    // access. Repeating revoke retries deletion even if already blocked.
    await _changeStatus(id, ConnectorStatus.revoked);
    _revocations.add(id);
    await _credentials.delete(id);
  }

  Future<void> _changeStatus(String id, ConnectorStatus status) async {
    final changed = await _database.update(
      'agent_connectors',
      {
        'status': status.name,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ? AND status <> ?',
      whereArgs: [id, ConnectorStatus.revoked.name],
    );
    if (changed != 0) return;
    if (await account(id) == null) {
      throw const ConnectorFailure('连接器不存在。');
    }
    if (status != ConnectorStatus.revoked) throw const ConnectorRevoked();
  }

  Future<ConnectorAccount> requireActive(String id) async =>
      _requireActive(await account(id));

  ConnectorAccount _requireActive(ConnectorAccount? account) =>
      switch (account?.status) {
        ConnectorStatus.active => account!,
        ConnectorStatus.paused => throw const ConnectorFailure('连接器已暂停。'),
        ConnectorStatus.revoked => throw const ConnectorRevoked(),
        null => throw const ConnectorFailure('连接器不存在。'),
      };

  Future<Map<String, String>?> readCredentials(String id) async {
    await requireActive(id);
    final secrets = await _credentials.read(id);
    await requireActive(id);
    return secrets;
  }

  Future<void> renew(String id, Map<String, String> values) async {
    // Serialize with pause/revoke so a late token response cannot restore a revoked credential.
    await _database.transaction((txn) async {
      final rows = await txn.query(
        'agent_connectors',
        columns: ['status'],
        where: 'id = ? AND kind = ?',
        whereArgs: [id, ConnectorKind.microsoftTodo.name],
      );
      if (rows.singleOrNull?['status'] != ConnectorStatus.active.name) {
        throw const ConnectorRevoked();
      }
      await _credentials.write(id, values);
    });
  }

  /// All provider read entry points go through this gate, not just Agent calls.
  Future<T> runRead<T>({
    required String connectorId,
    required ConnectorAuditAction action,
    required String query,
    required Future<T> Function(ConnectorAccount) read,
    int Function(T)? resultCount,
  }) async {
    final stopwatch = Stopwatch()..start();
    final registered = await account(connectorId);
    final T result;
    try {
      result = await read(_requireActive(registered));
      await requireActive(connectorId);
    } on ConnectorFailure catch (failure) {
      if (registered != null) {
        await recordAudit(
          connectorId: connectorId,
          action: action,
          query: query,
          failure: failure,
          durationMs: stopwatch.elapsedMilliseconds,
        );
      }
      rethrow;
    }
    await recordAudit(
      connectorId: connectorId,
      action: action,
      query: query,
      resultCount: resultCount?.call(result) ?? 1,
      durationMs: stopwatch.elapsedMilliseconds,
    );
    return result;
  }

  Future<void> recordAudit({
    required String connectorId,
    required ConnectorAuditAction action,
    required String query,
    int resultCount = 0,
    ConnectorFailure? failure,
    int? durationMs,
  }) async {
    // Arbitrary search terms can be bare credentials, including expired or
    // revoked ones the store no longer knows. Persist no original characters.
    final length = query.runes.take(81).length;
    final summary = length > 80 ? '[已脱敏，80+ 字符]' : '[已脱敏，$length 字符]';
    final error = switch (failure) {
      null => null,
      ConnectorAuthExpired() => 'auth_expired',
      ConnectorRateLimited() => 'rate_limited',
      ConnectorRevoked() => 'revoked',
      _ => 'connector_failure',
    };
    await _database.insert('agent_connector_audits', {
      'id': _uuid.v4(),
      'connector_id': connectorId,
      'action': action.storageName,
      'query_summary': summary,
      'result_count': resultCount,
      'status': error == null ? 'succeeded' : 'failed',
      'error': error,
      'duration_ms': durationMs,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<ConnectorAudit>> audits(String connectorId) async {
    final rows = await _database.query(
      'agent_connector_audits',
      where: 'connector_id = ?',
      whereArgs: [connectorId],
      orderBy: 'created_at DESC, rowid DESC',
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          connectorId: row['connector_id'] as String,
          action: ConnectorAuditAction.values.firstWhere(
            (action) => action.storageName == row['action'],
          ),
          querySummary: row['query_summary'] as String,
          resultCount: row['result_count'] as int,
          status: row['status'] as String,
          error: row['error'] as String?,
          durationMs: row['duration_ms'] as int?,
          createdAt: _timestamp(row['created_at'] as int),
        ),
    ];
  }

  static DateTime _timestamp(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  static String _validatedConfig(
    String configJson,
    String displayName,
    Iterable<String> privateValues,
  ) {
    final Object? config;
    try {
      config = jsonDecode(configJson);
    } on FormatException {
      throw const ConnectorFailure('连接器配置不是有效的 JSON。');
    }
    if (config is! Map<String, dynamic>) {
      throw const ConnectorFailure('连接器配置必须是 JSON 对象。');
    }

    final secrets = privateValues.where((value) => value.isNotEmpty).toList();
    void checkText(String value) {
      if (secrets.any(value.contains)) {
        throw const ConnectorFailure('连接器的普通元数据不能包含凭据。');
      }
    }

    void checkConfig(Object? value) {
      if (value is Map<String, dynamic>) {
        for (final entry in value.entries) {
          final key = entry.key.toLowerCase().replaceAll(
            RegExp('[^a-z0-9]'),
            '',
          );
          if (_sensitiveKey.hasMatch(key)) {
            throw const ConnectorFailure('连接器配置不能包含凭据字段。');
          }
          checkText(entry.key);
          checkConfig(entry.value);
        }
      } else if (value is List) {
        for (final item in value) {
          checkConfig(item);
        }
      } else if (value is String) {
        checkText(value);
        final url = Uri.tryParse(value);
        if (url != null && url.hasAuthority) {
          if (url.userInfo.isNotEmpty) {
            throw const ConnectorFailure('连接器配置不能包含带凭据的链接。');
          }
          for (final entry in url.queryParametersAll.entries) {
            final key = entry.key.toLowerCase().replaceAll(
              RegExp('[^a-z0-9]'),
              '',
            );
            if (_sensitiveKey.hasMatch(key)) {
              throw const ConnectorFailure('连接器配置不能包含带凭据的链接。');
            }
            for (final argument in entry.value) {
              checkText(argument);
            }
          }
        }
      }
    }

    checkText(displayName);
    checkConfig(config);
    return jsonEncode(config);
  }

  static final _sensitiveKey = RegExp(
    r'token|secret|password|passwd|credential|authorization|apikey|privatekey|cookie',
  );
}
