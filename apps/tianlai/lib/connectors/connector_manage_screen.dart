import 'dart:convert';

import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'connector_contract.dart';
import 'connector_registry.dart';
import 'github_screen.dart';
import 'todo_registration.dart';
import 'microsoft_todo.dart';

class ConnectorManageScreen extends StatefulWidget {
  const ConnectorManageScreen({super.key, required this.repository});
  final RecordRepository repository;
  @override
  State<ConnectorManageScreen> createState() => _ConnectorManageScreenState();
}

class _ConnectorManageScreenState extends State<ConnectorManageScreen> {
  late var accounts = widget.repository.agent.connectorAccounts();
  final busy = <String>{};
  ConnectorRegistry get registry => widget.repository.connectors;
  void reload() {
    final next = widget.repository.agent.connectorAccounts();
    setState(() {
      accounts = next;
    });
  }

  Future<void> change(String id, Future<void> Function() action) async {
    if (busy.contains(id)) return;
    setState(() => busy.add(id));
    try {
      await action();
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) {
        busy.remove(id);
        reload();
      }
    }
  }

  Future<void> revoke(String id) async {
    await registry.revoke(id);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已撤销授权并清除本机凭据。')));
    }
  }

  void showAudits(ConnectorAccount account) {
    final audits = registry.audits(account.id);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .7,
        child: SafeArea(
          child: FutureBuilder<List<ConnectorAudit>>(
            future: audits,
            builder: (context, snapshot) {
              final dates = MaterialLocalizations.of(context);
              return ListView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                children: [
                  Text(
                    '${account.displayName} · 调用审计',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (snapshot.hasError)
                    const Text('未能读取审计，请重新打开。')
                  else if (!snapshot.hasData)
                    const Center(child: CircularProgressIndicator())
                  else if (snapshot.data!.isEmpty)
                    const Text('暂无调用记录。')
                  else
                    for (final audit in snapshot.data!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${switch (audit.action) {
                            ConnectorAuditAction.refreshTasks => '核对外部事项',
                            ConnectorAuditAction.search => '搜索文档',
                            ConnectorAuditAction.readItem || ConnectorAuditAction.readDocument => '读取文档',
                            ConnectorAuditAction.listChatMessages => '读取会话',
                          }} · ${audit.status == 'succeeded' ? '成功' : '失败'}',
                        ),
                        subtitle: Text(
                          [
                            dates.formatShortDate(audit.createdAt.toLocal()),
                            TimeOfDay.fromDateTime(
                              audit.createdAt.toLocal(),
                            ).format(context),
                            audit.querySummary,
                            '${audit.resultCount} 条结果',
                            ?audit.error,
                          ].join(' · '),
                        ),
                      ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget accountGroup(ConnectorAccount account) {
    final active = account.status == ConnectorStatus.active;
    final revoked = account.status == ConnectorStatus.revoked;
    final working = busy.contains(account.id);
    final scope = jsonDecode(account.configJson) as Map<String, dynamic>;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TianlaiToolGroup(
        children: [
          ListTile(
            title: Text(account.displayName),
            subtitle: Text(
              '${switch (account.kind) {
                ConnectorKind.feishu => "飞书",
                ConnectorKind.githubIssues => "GitHub MCP",
                ConnectorKind.microsoftTodo => "Tasks.Read · ${scope['account']} · ",
              }}只读 · ${active
                  ? '已启用'
                  : revoked
                  ? '已撤销'
                  : '已暂停'}',
            ),
          ),
          if (account.kind == ConnectorKind.githubIssues && active)
            ListTile(
              title: const Text('查看开放事项'),
              subtitle: const Text('最近更新的 20 条 · 可转为本机待办'),
              trailing: const Icon(Icons.chevron_right),
              onTap: working
                  ? null
                  : () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GitHubList(widget.repository, account),
                      ),
                    ),
            ),
          for (final (key, label) in _scopes)
            if (scope[key] case final List ids when ids.isNotEmpty)
              ListTile(
                title: Text(label),
                subtitle: SelectableText(ids.join('、')),
              ),
          if (!revoked)
            SwitchListTile(
              title: const Text('允许读取'),
              value: active,
              onChanged: working
                  ? null
                  : (enable) => change(
                      account.id,
                      () => enable
                          ? registry.resume(account.id)
                          : registry.pause(account.id),
                    ),
            ),
          ListTile(
            title: const Text('脱敏调用审计'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showAudits(account),
          ),
          ListTile(
            title: Text(revoked ? '再次清除本机凭据' : '撤销授权'),
            onTap: working
                ? null
                : () => change(account.id, () => revoke(account.id)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: AppBar(title: const Text('外部连接器')),
    body: SafeArea(
      child: FutureBuilder<List<ConnectorAccount>>(
        future: accounts,
        builder: (_, snapshot) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (snapshot.hasError)
              LoadFailure(error: snapshot.error!, onRetry: reload)
            else if (!snapshot.hasData)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (snapshot.data!.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text('只读取你选定的范围。可以随时暂停、查看调用记录或撤销连接。'),
                ),
              for (final account in snapshot.data!) accountGroup(account),
              TianlaiToolGroup(
                children: [
                  ListTile(
                    title: const Text('添加飞书只读连接器'),
                    leading: const Icon(Icons.add),
                    onTap: () async {
                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (_) => _Registration(registry: registry),
                      );
                      if (mounted && saved == true) reload();
                    },
                  ),
                  ListTile(
                    title: const Text('添加 GitHub Issues'),
                    subtitle: const Text('官方 MCP · 单个仓库 · 只读'),
                    leading: const Icon(Icons.add),
                    onTap: () async {
                      final saved = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GitHubRegistration(registry),
                        ),
                      );
                      if (mounted && saved == true) reload();
                    },
                  ),
                  ListTile(
                    title: Text(
                      todoClientId.isEmpty
                          ? 'Microsoft To Do · 暂未开放'
                          : 'Microsoft To Do · 试用',
                    ),
                    subtitle: const Text('个人账号 · 选一份清单 · 只读'),
                    leading: const Icon(Icons.checklist_rounded),
                    onTap: todoClientId.isEmpty
                        ? null
                        : () async {
                            final saved = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    TodoRegistration(widget.repository),
                              ),
                            );
                            if (mounted && saved == true) reload();
                          },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

const _scopes = [
  ('folderIds', '文件夹白名单'),
  ('documentIds', '文档白名单'),
  ('chatIds', '会话白名单'),
];

class _Registration extends StatefulWidget {
  const _Registration({required this.registry});
  final ConnectorRegistry registry;

  @override
  State<_Registration> createState() => _RegistrationState();
}

class _RegistrationState extends State<_Registration> {
  var name = '';
  var token = '';
  var origin = '';
  final scopes = <String, String>{};
  bool saving = false;
  String? error;

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final ids = {
        for (final (key, _) in _scopes)
          key: (scopes[key] ?? '')
              .split(RegExp(r'[\s,，、]+'))
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList(),
      };
      if (name.trim().isEmpty || token.trim().isEmpty) {
        throw const ConnectorFailure('请填写显示名和访问令牌。');
      }
      if (ids.values.every((scope) => scope.isEmpty)) {
        throw const ConnectorFailure('请至少填写一个允许查阅的 ID。');
      }
      if (ids.values
              .expand((v) => v)
              .any((id) => !RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(id)) ||
          ids['folderIds']!.length > 50) {
        throw const ConnectorFailure('请核对范围 ID，文件夹最多 50 个。');
      }
      final domain = origin.trim();
      if (domain.isNotEmpty || ids['documentIds']!.isNotEmpty) {
        final uri = Uri.tryParse(domain);
        if (uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.hasQuery ||
            uri.hasFragment ||
            uri.userInfo.isNotEmpty ||
            !(uri.path == '/' || uri.path.isEmpty)) {
          throw const ConnectorFailure(
            '请填写完整的 HTTPS 工作区域名，例如 https://example.feishu.cn。',
          );
        }
      }
      await widget.registry.register(
        kind: ConnectorKind.feishu,
        displayName: name,
        configJson: jsonEncode({
          ...ids,
          if (domain.isNotEmpty) 'documentOrigin': domain,
        }),
        secrets: {'userAccessToken': token.trim()},
      );
      token = '';
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is ConnectorFailure ? e.message : '未能保存授权，请重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: const Text('添加飞书只读连接器'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            decoration: const InputDecoration(labelText: '显示名'),
            onChanged: (v) => name = v,
          ),
          const SizedBox(height: 12),
          const Text('只填写允许查阅的 ID，多个用逗号或空格分隔。'),
          for (final (key, label) in _scopes)
            TextField(
              decoration: InputDecoration(labelText: label),
              onChanged: (v) => scopes[key] = v,
            ),
          TextField(
            decoration: const InputDecoration(labelText: '工作区域名（读取文档时必填）'),
            keyboardType: TextInputType.url,
            onChanged: (v) => origin = v,
          ),
          TextField(
            decoration: const InputDecoration(labelText: '用户访问令牌'),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            onChanged: (v) => token = v,
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: const Text('保存授权'),
        ),
      ],
    ),
  );
}
