import 'dart:convert';

import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/tool_intro.dart';
import '../ui/dialog_actions.dart';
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

  Future<void> confirmRevoke(ConnectorAccount account, bool revoked) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ToolConfirmation(
        title: revoked ? '清除本机凭据？' : '停止读取？',
        confirm: revoked ? '清除' : '确认撤销',
        destructive: true,
        icon: Icons.link_off_rounded,
        body: Text(
          '将清除「${account.displayName}」在这台手机上的访问凭据。再次读取需要重新授权。已保存到手札或对话的内容会保留。',
        ),
      ),
    );
    if (mounted && confirmed == true) {
      await change(account.id, () => revoke(account.id));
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
                    '${account.displayName} · 读取记录',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text('这里只显示读取时间、操作和结果摘要。'),
                  const SizedBox(height: 14),
                  const TianlaiRule(),
                  if (snapshot.hasError)
                    const Text('未能打开记录，请重新打开。')
                  else if (!snapshot.hasData)
                    const Center(child: CircularProgressIndicator())
                  else if (snapshot.data!.isEmpty)
                    const Text('还没有读取过资料。')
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
    final ranges = [
      for (final (key, label) in _scopes)
        if (scope[key] case final List ids when ids.isNotEmpty)
          (label: label.replaceAll(' ID', ''), ids: ids),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ListTileTheme(
        contentPadding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                account.displayName,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              subtitle: Text(
                '${switch (account.kind) {
                  ConnectorKind.feishu => "飞书 ",
                  ConnectorKind.githubIssues => "GitHub ",
                  ConnectorKind.microsoftTodo => "Microsoft To Do · ${scope['account']} · ",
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
                          builder: (_) =>
                              GitHubList(widget.repository, account),
                        ),
                      ),
              ),
            if (ranges.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(revoked ? '曾允许读取的范围' : '读取范围'),
                subtitle: Text(
                  ranges
                      .map((range) => '${range.label} ${range.ids.length}')
                      .join(' · '),
                ),
                children: [
                  for (final range in ranges)
                    ListTile(
                      title: Text('${range.label} ID'),
                      subtitle: SelectableText(range.ids.join('、')),
                    ),
                ],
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
              title: const Text('查看读取记录'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showAudits(account),
            ),
            ListTile(
              textColor: context.tianlai.error,
              title: Text(revoked ? '再次清除本机凭据' : '撤销授权'),
              onTap: working ? null : () => confirmRevoke(account, revoked),
            ),
            const TianlaiRule(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: tianlaiDetailBar(context, '其他应用'),
    body: SafeArea(
      child: FutureBuilder<List<ConnectorAccount>>(
        future: accounts,
        builder: (_, snapshot) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
          children: [
            if (snapshot.hasError)
              LoadFailure(error: snapshot.error!, onRetry: reload)
            else if (!snapshot.hasData)
              const Center(child: CircularProgressIndicator())
            else ...[
              const ToolIntro(
                '只读你指定的内容',
                '不会修改原文。你可以随时暂停、查看读取记录或撤销授权。',
                ToolDrawing.links,
              ),
              const SizedBox(height: 16),
              for (final account in snapshot.data!) accountGroup(account),
              if (snapshot.data!.isEmpty) const TianlaiRule(),
              const SizedBox(height: 16),
              Text('添加来源', style: Theme.of(context).textTheme.titleLarge),
              ListTileTheme(
                contentPadding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('连接飞书'),
                      subtitle: const Text('指定文件夹、文档或会话 · 需要访问令牌'),
                      leading: const Icon(Icons.forum_outlined),
                      trailing: const Icon(Icons.add_rounded),
                      onTap: () async {
                        final saved = await showModalBottomSheet<bool>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          enableDrag: false,
                          showDragHandle: false,
                          isDismissible: false,
                          builder: (_) => _Registration(registry: registry),
                        );
                        if (mounted && saved == true) reload();
                      },
                    ),
                    ListTile(
                      title: const Text('添加 GitHub Issues'),
                      subtitle: const Text('查看一个仓库里的待办事项'),
                      leading: const Icon(Icons.task_alt_rounded),
                      trailing: const Icon(Icons.add_rounded),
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
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

const _scopes = [
  ('folderIds', '文件夹 ID'),
  ('documentIds', '文档 ID'),
  ('chatIds', '会话 ID'),
];

class _Registration extends StatefulWidget {
  const _Registration({required this.registry});
  final ConnectorRegistry registry;

  @override
  State<_Registration> createState() => _RegistrationState();
}

class _RegistrationState extends State<_Registration> {
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  var name = '';
  var token = '';
  var origin = '';
  final scopes = <String, String>{};
  bool saving = false;
  String? error;

  Future<void> save() async {
    if (saving) return;
    FocusScope.of(context).unfocus();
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
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
              child: Row(
                children: [
                  TextButton(
                    onPressed: saving ? null : () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  Expanded(
                    child: Text(
                      '连接飞书',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: saving ? null : save,
                    child: Text(saving ? '保存中' : '保存授权'),
                  ),
                ],
              ),
            ),
            const TianlaiRule(),
            Flexible(
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    Text(
                      '只读以下范围',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    const Text('至少填一项。多个 ID 用逗号或空格隔开，其他范围留空。'),
                    for (final (key, label) in _scopes)
                      TextField(
                        enabled: !saving,
                        autocorrect: false,
                        decoration: InputDecoration(labelText: label),
                        onChanged: (v) => scopes[key] = v,
                      ),
                    const SizedBox(height: 22),
                    Text(
                      '工作区与登录凭据',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    TextField(
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: '显示名',
                        hintText: '例如，我的工作区',
                      ),
                      onChanged: (v) => name = v,
                    ),
                    TextField(
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: '工作区域名',
                        helperText: '读取文档时必填，例如 https://example.feishu.cn',
                        helperMaxLines: 4,
                      ),
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      onChanged: (v) => origin = v,
                    ),
                    TextField(
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: '用户访问令牌'),
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      enableIMEPersonalizedLearning: false,
                      onChanged: (v) => token = v,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
