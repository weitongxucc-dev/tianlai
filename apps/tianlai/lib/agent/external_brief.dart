import 'dart:convert';

import '../connectors/connector_contract.dart';
import '../connectors/connector_registry.dart';
import '../connectors/github_issues.dart';
import '../connectors/microsoft_todo.dart';
import '../records/record.dart';
import 'agent_runtime.dart';
import 'agenda_suggestion.dart';
import 'follow_ups.dart';
import 'linked_issue.dart';

typedef TaskChange = ({FollowUp local, ConnectorItem remote});
typedef BriefSource = ({
  ConnectorAccount account,
  List<FollowUp> linked,
  DateTime? last,
  bool available,
});

String dueLabel(String? day, DateTime? at) =>
    day == null ? followUpTime(at) : '$day · 仅日期';

String changeLabel(TaskChange change) {
  final link = change.local.issue!;
  final item = change.remote;
  return [
    if (link.completed != item.completed)
      item.completed ? (link.github ? '已关闭' : '已完成') : '重新开放',
    if (link.rescheduled(item)) '时间有变',
    if (link.renamed(item)) '标题有变',
  ].join('、');
}

/// Only matched changes are retained for the current app session. Source
/// lists and unconfirmed task text never go into the database.
class ExternalBrief {
  ExternalBrief(this.runtime) {
    runtime.repository.connectors.revocations.listen((id) {
      _changes.remove(id);
      runtime.repository.notifyChanged();
    });
  }
  final AgentRuntime runtime;
  final _changes = <String, Map<String, ConnectorItem>>{};
  final _busy = <String>{};
  ConnectorRegistry get registry => runtime.repository.connectors;

  Future<List<BriefSource>> sources(List<FollowUp> tasks) async {
    final result = <BriefSource>[];
    final owner = await LinkedIssue.ownerKey(runtime.database);
    for (final account in await runtime.connectorAccounts()) {
      final todo = account.kind == ConnectorKind.microsoftTodo;
      final linked = tasks
          .where(
            (t) => t.issue?.connection == account.id && t.issue?.owner == owner,
          )
          .toList();
      if (linked.isEmpty && !todo) continue;
      if (todo && jsonDecode(account.configJson)['owner'] != owner) continue;
      final available =
          account.status == ConnectorStatus.active &&
          (linked.isEmpty ||
              await linked.first.issue!.available(runtime.database));
      if (!available) _changes.remove(account.id);
      if (!available && linked.isEmpty) continue;
      final audit = await runtime.database.query(
        'agent_connector_audits',
        columns: ['created_at'],
        where: 'connector_id = ? AND action = ? AND status = ?',
        whereArgs: [
          account.id,
          ConnectorAuditAction.refreshTasks.storageName,
          'succeeded',
        ],
        orderBy: 'created_at DESC',
        limit: 1,
      );
      result.add((
        account: account,
        linked: linked,
        available: available,
        last: audit.isEmpty
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                audit.single['created_at'] as int,
              ),
      ));
    }
    return result;
  }

  List<TaskChange> pending(BriefSource source) {
    final found = _changes[source.account.id];
    if (!source.available || found == null) return [];
    return [
      for (final task in source.linked)
        if (found[task.task.id] case final item?)
          if (task.issue!.changed(item)) (local: task, remote: item),
    ];
  }

  Future<AgendaHint?> hint() async {
    if (_changes.isEmpty) return null;
    final tasks = await FollowUpStore(runtime).active();
    for (final t in tasks) {
      final link = t.issue;
      if (link == null) continue;
      final item = _changes[link.connection]?[t.task.id];
      if (item == null ||
          !link.changed(item) ||
          !await link.available(runtime.database)) {
        continue;
      }
      return (
        headline:
            '${link.source} · ${changeLabel((local: t, remote: item))}，核对「${t.task.title}」',
        reason: '${link.label} · ${followUpTime(item.fetchedAt)} 核对',
        action: '核对变化',
      );
    }
    return null;
  }

  Future<({List<ConnectorItem> choices, int missing})> refresh(
    BriefSource source,
  ) async {
    final account = source.account;
    final id = account.id;
    if (!_busy.add(id)) throw const ConnectorFailure('正在核对，请稍候。');
    _changes.remove(id);
    try {
      await registry.requireActive(id);
      if (account.kind == ConnectorKind.microsoftTodo &&
          jsonDecode(account.configJson)['owner'] !=
              await LinkedIssue.ownerKey(runtime.database)) {
        throw const ConnectorFailure('本机账号已变化，请重新连接。');
      }
      for (final t in source.linked) {
        if (!await t.issue!.available(runtime.database)) {
          throw const ConnectorFailure('账号或授权范围已变化。');
        }
      }
      final github = account.kind == ConnectorKind.githubIssues;
      final injected = runtime.connectorFactory?.call(account);
      final rows = injected != null
          ? await registry.runRead<List<ConnectorItem>>(
              connectorId: id,
              action: ConnectorAuditAction.refreshTasks,
              query: '',
              resultCount: (r) => r.length,
              read: (_) => injected.search('', limit: 20),
            )
          : github
          ? await GitHubIssues(registry, id).read(includeClosed: true)
          : await MicrosoftTodo(registry, id).tasks();
      await registry.requireActive(id);
      final owner = await LinkedIssue.ownerKey(runtime.database);
      if (source.linked.any((t) => t.issue!.owner != owner) ||
          (!github && jsonDecode(account.configJson)['owner'] != owner)) {
        throw const ConnectorFailure('本机账号已变化，请重新连接。');
      }
      final byId = <String, ConnectorItem>{};
      for (final row in rows) {
        if (row.kind != account.kind ||
            row.connectorId != id ||
            byId.containsKey(row.externalId)) {
          throw const ConnectorFailure('外部返回的事项无法核对。');
        }
        byId[row.externalId] = row;
      }
      var missing = 0;
      final changes = <String, ConnectorItem>{};
      for (final task in source.linked) {
        final link = task.issue!;
        final item = byId.remove(link.externalId);
        if (item == null) {
          missing++;
          continue;
        }
        if (link.changed(item)) changes[task.task.id] = item;
      }
      if (changes.isNotEmpty) _changes[id] = changes;
      return (
        choices: github
            ? <ConnectorItem>[]
            : byId.values.where((e) => !e.completed).toList(),
        missing: missing,
      );
    } finally {
      _busy.remove(id);
      runtime.repository.notifyChanged();
    }
  }

  Future<void> decide(TaskChange change, {required bool apply}) async {
    final id = change.remote.connectorId;
    final key = change.local.task.id;
    if (!identical(_changes[id]?[key], change.remote) || !_busy.add(id)) {
      throw const RecordConflict('内容已变化，请重新核对。');
    }
    try {
      await FollowUpStore(
        runtime,
      ).review(change.local, change.remote, apply: apply);
      _changes[id]?.remove(key);
      if (_changes[id]?.isEmpty == true) _changes.remove(id);
    } finally {
      _busy.remove(id);
    }
  }
}
