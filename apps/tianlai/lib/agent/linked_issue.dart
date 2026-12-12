import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../connectors/connector_contract.dart';
import '../connectors/github_issues.dart';
import '../records/record.dart';

/// Identifiers and the confirmed comparison baseline. Never trust a
/// link from the remote payload, or derive a repository from a task title.
class LinkedIssue {
  const LinkedIssue._(
    this.owner,
    this.connection,
    this.scope,
    this.externalId,
    this.checkedAt,
    this.kind,
    this.titleHash,
    this.completed,
    this.dueDay,
    this.dueAt,
  );

  final String owner;
  final String connection;
  final String scope;
  final String externalId;
  final ConnectorKind kind;
  final String? titleHash;
  final bool completed;
  final String? dueDay;
  final DateTime? dueAt;
  final DateTime checkedAt;
  bool get github => kind == ConnectorKind.githubIssues;
  String get source => github ? 'GitHub' : 'Microsoft To Do';
  String get label => github ? 'GitHub · $scope #$externalId' : source;
  static String digest(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  bool renamed(ConnectorItem item) =>
      titleHash != null && titleHash != digest(item.title);
  bool rescheduled(ConnectorItem item) =>
      dueDay != item.dueDay || dueAt != item.dueAt;
  bool changed(ConnectorItem item) =>
      renamed(item) || rescheduled(item) || completed != item.completed;
  LinkedIssue checked(ConnectorItem item) {
    if (item.kind != kind ||
        item.connectorId != connection ||
        item.externalId != externalId) {
      throw const ConnectorFailure('事项来源无法核对。');
    }
    return LinkedIssue._(
      owner,
      connection,
      scope,
      externalId,
      DateTime.now(),
      kind,
      digest(item.title),
      item.completed,
      item.dueDay,
      item.dueAt,
    );
  }

  static bool _valid(ConnectorKind kind, String scope, String id) {
    if (kind == ConnectorKind.microsoftTodo) {
      return scope.isNotEmpty &&
          id.isNotEmpty &&
          scope.length <= 1024 &&
          id.length <= 1024;
    }
    final n = int.tryParse(id);
    return kind == ConnectorKind.githubIssues &&
        validGitHubRepo(scope) &&
        n != null &&
        n > 0 &&
        '$n' == id;
  }

  static Future<String> ownerKey(DatabaseExecutor db) async {
    final rows = await db.query(
      'sync_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['owner_id'],
    );
    final value = rows.firstOrNull?['value'] as String?;
    return value == null || value.isEmpty
        ? 'local'
        : sha256.convert(utf8.encode(value)).toString();
  }

  static Future<LinkedIssue> fromItem(
    DatabaseExecutor db,
    ConnectorAccount account,
    ConnectorItem item,
  ) async {
    final github = account.kind == ConnectorKind.githubIssues;
    final scope = jsonDecode(
      account.configJson,
    )[github ? 'repository' : 'listId'];
    if (item.kind != account.kind ||
        account.id != item.connectorId ||
        scope is! String ||
        item.completed ||
        !_valid(account.kind, scope, item.externalId)) {
      throw const ConnectorFailure('事项来源无法核对。');
    }
    final issue = LinkedIssue._(
      await ownerKey(db),
      account.id,
      github ? scope.toLowerCase() : scope,
      item.externalId,
      DateTime.now(),
      account.kind,
      digest(item.title),
      false,
      item.dueDay,
      item.dueAt,
    );
    if (!await issue.available(db)) {
      throw const ConnectorFailure('来源已失效，请重新连接。');
    }
    return issue;
  }

  static LinkedIssue? parse(Object? value) {
    if (value case {
      'owner': final String owner,
      'connection': final String connection,
      'checkedAt': final int ms,
    } when ms > 0 && ms <= 8640000000000000) {
      final github = value['listId'] == null;
      final kind = github
          ? ConnectorKind.githubIssues
          : ConnectorKind.microsoftTodo;
      final scope = value[github ? 'repo' : 'listId'];
      final id = github ? '${value["number"]}' : value['taskId'];
      if (scope is! String || id is! String || !_valid(kind, scope, id)) {
        return null;
      }
      final due = value['dueAt'];
      return LinkedIssue._(
        owner,
        connection,
        github ? scope.toLowerCase() : scope,
        id,
        DateTime.fromMillisecondsSinceEpoch(ms),
        kind,
        value['titleHash'] as String?,
        value['completed'] == true,
        value['dueDay'] as String?,
        due is int ? DateTime.fromMillisecondsSinceEpoch(due) : null,
      );
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'owner': owner,
    'connection': connection,
    if (github) ...{
      'repo': scope,
      'number': int.parse(externalId),
    } else ...{
      'listId': scope,
      'taskId': externalId,
    },
    'titleHash': ?titleHash,
    'dueDay': ?dueDay,
    'dueAt': ?dueAt?.millisecondsSinceEpoch,
    if (completed) 'completed': true,
    'checkedAt': checkedAt.millisecondsSinceEpoch,
  };
  bool matches(LinkedIssue? other) =>
      other != null &&
      owner == other.owner &&
      connection == other.connection &&
      kind == other.kind &&
      scope == other.scope &&
      externalId == other.externalId;

  Future<bool> available(DatabaseExecutor db) async {
    if (await ownerKey(db) != owner) return false;
    final rows = await db.query(
      'agent_connectors',
      columns: ['config_json'],
      where: 'id = ? AND kind = ? AND status = ? AND permission = ?',
      whereArgs: [
        connection,
        kind.name,
        ConnectorStatus.active.name,
        ConnectorPermission.readOnly.storageName,
      ],
    );
    if (rows.isEmpty) return false;
    final config = jsonDecode(rows.single['config_json'] as String);
    if (config is! Map) return false;
    if (!github) return config['listId'] == scope && config['owner'] == owner;
    return config['repository'] is String &&
        (config['repository'] as String).toLowerCase() == scope;
  }

  /// Check again inside the transaction that inserts the task and its step.
  /// Do not require SQLite JSON extensions on older Android versions.
  Future<({String id, bool active})?> previous(DatabaseExecutor db) async {
    if (!await available(db)) throw const RecordConflict('来源已失效，请重新连接。');
    final rows = await db.query(
      'agent_tasks',
      columns: ['id', 'status', 'input_json'],
      where: 'input_json LIKE ?',
      whereArgs: ['%"linkedIssue"%'],
      orderBy: 'updated_at DESC, rowid DESC',
    );
    String? finished;
    for (final row in rows) {
      final data = jsonDecode(row['input_json'] as String);
      if (data is! Map ||
          data['kind'] != 'personal_follow_up' ||
          !matches(parse(data['linkedIssue']))) {
        continue;
      }
      final id = row['id'] as String;
      if (row['status'] == 'succeeded' || row['status'] == 'cancelled') {
        finished ??= id;
      } else {
        return (id: id, active: true);
      }
    }
    return finished == null ? null : (id: finished, active: false);
  }
}
