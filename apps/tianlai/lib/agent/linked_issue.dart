import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../connectors/connector_contract.dart';
import '../connectors/github_issues.dart';
import '../records/record.dart';

/// Only stable identifiers and the local confirmation time. Never trust a
/// link from the remote payload, or derive a repository from a task title.
class LinkedIssue {
  const LinkedIssue._(
    this.owner,
    this.connection,
    this.repo,
    this.number,
    this.checkedAt,
  );

  final String owner;
  final String connection;
  final String repo;
  final int number;
  final DateTime checkedAt;

  static Future<String> _owner(DatabaseExecutor db) async {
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
    final number = int.tryParse(item.externalId);
    final repo = jsonDecode(account.configJson)['repository'];
    if (account.kind != ConnectorKind.githubIssues ||
        item.kind != account.kind ||
        account.id != item.connectorId ||
        repo is! String ||
        !validGitHubRepo(repo) ||
        number == null ||
        number < 1 ||
        number.toString() != item.externalId) {
      throw const ConnectorFailure('事项来源无法核对。');
    }
    final issue = LinkedIssue._(
      await _owner(db),
      account.id,
      repo.toLowerCase(),
      number,
      DateTime.now(),
    );
    if (!await issue.available(db)) {
      throw const ConnectorFailure('来源已失效，请重新连接。');
    }
    return issue;
  }

  static LinkedIssue? parse(Object? value) {
    if (value
        case {
          'owner': final String owner,
          'connection': final String connection,
          'repo': final String repo,
          'number': final int number,
          'checkedAt': final int ms,
        }
        when validGitHubRepo(repo) &&
            number > 0 &&
            ms > 0 &&
            ms <= 8640000000000000) {
      return LinkedIssue._(
        owner,
        connection,
        repo.toLowerCase(),
        number,
        DateTime.fromMillisecondsSinceEpoch(ms),
      );
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'owner': owner,
    'connection': connection,
    'repo': repo,
    'number': number,
    'checkedAt': checkedAt.millisecondsSinceEpoch,
  };
  bool matches(LinkedIssue? other) =>
      other != null &&
      owner == other.owner &&
      connection == other.connection &&
      repo == other.repo &&
      number == other.number;

  Future<bool> available(DatabaseExecutor db) async {
    if (await _owner(db) != owner) return false;
    final rows = await db.query(
      'agent_connectors',
      columns: ['config_json'],
      where: 'id = ? AND kind = ? AND status = ? AND permission = ?',
      whereArgs: [
        connection,
        ConnectorKind.githubIssues.name,
        ConnectorStatus.active.name,
        ConnectorPermission.readOnly.storageName,
      ],
    );
    if (rows.isEmpty) return false;
    final config = jsonDecode(rows.single['config_json'] as String);
    return config is Map &&
        config['repository'] is String &&
        (config['repository'] as String).toLowerCase() == repo;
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
