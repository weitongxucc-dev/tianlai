import 'dart:convert';
import 'package:flutter/material.dart';

import '../agent/follow_up_screen.dart';
import '../agent/follow_ups.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'connector_contract.dart';
import 'connector_registry.dart';
import 'github_issues.dart';

class GitHubRegistration extends StatefulWidget {
  const GitHubRegistration(this.registry, {super.key});
  final ConnectorRegistry registry;
  @override
  State<GitHubRegistration> createState() => _GitHubRegistrationState();
}

class _GitHubRegistrationState extends State<GitHubRegistration> {
  final repo = TextEditingController();
  final secret = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    repo.dispose();
    secret.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    final name = repo.text.trim();
    final token = secret.text.trim();
    if (!validGitHubRepo(name)) {
      setState(() => error = '请输入所有者和仓库名，例如 owner/repo。');
      return;
    }
    if (!RegExp(r'^github_pat_[A-Za-z0-9_]{20,240}$').hasMatch(token)) {
      setState(() => error = '请使用只授权该仓库的 GitHub 细粒度令牌。');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.registry.register(
        kind: ConnectorKind.githubIssues,
        displayName: 'GitHub · $name',
        configJson: jsonEncode({'repository': name}),
        secrets: {'accessToken': token},
      );
      if (mounted) Navigator.pop(context, true);
    } on ConnectorFailure catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = '保存失败，请检查设备安全存储。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.tool,
      appBar: AppBar(title: const Text('GitHub 只读连接')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('选一个仓库', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text(
              '通过 GitHub 官方 MCP 服务，只读编号、标题和状态。这里和对话查询最近 20 条开放事项，对话引用可能交给在线模型。每日简报手动核对最近 20 条事项（含已关闭），结果只在本机查看。',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: repo,
              enabled: !busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: '仓库',
                hintText: 'owner/repo',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: secret,
              enabled: !busy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: '细粒度访问令牌'),
            ),
            const SizedBox(height: 12),
            const Text(
              '在 GitHub 为此仓库创建仅有 Issues 读取权限的细粒度令牌。令牌由设备安全存储保管。可随时暂停或撤销本机连接，令牌本身需在 GitHub 撤销。',
            ),
            const SizedBox(height: 16),
            if (error != null) Text(error!),
            FilledButton(
              onPressed: busy ? null : save,
              child: const Text('保存只读授权'),
            ),
            const Text('保存后点“查看开放事项”验证连接。'),
          ],
        ),
      ),
    ),
  );
}

class GitHubList extends StatefulWidget {
  const GitHubList(this.repo, this.account, {super.key});
  final RecordRepository repo;
  final ConnectorAccount account;
  @override
  State<GitHubList> createState() => _GitHubListState();
}

class _GitHubListState extends State<GitHubList> {
  Future<List<ConnectorItem>> load() =>
      widget.repo.agent.readConnector(widget.account, query: '', limit: 20);
  late Future<List<ConnectorItem>> request = load();
  bool reviewing = false;
  Future<void> review(ConnectorItem item) async {
    if (reviewing) return;
    reviewing = true;
    try {
      await widget.repo.connectors.requireActive(widget.account.id);
      if (mounted) {
        await reviewExternalTask(
          context,
          FollowUpStore(widget.repo.agent),
          widget.account,
          item,
        );
      }
    } on ConnectorFailure catch (e) {
      if (mounted) setState(() => request = Future.error(e));
    } finally {
      reviewing = false;
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: AppBar(title: const Text('开放事项')),
    body: SafeArea(
      child: FutureBuilder<List<ConnectorItem>>(
        future: request,
        builder: (context, snapshot) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              widget.account.displayName,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text('按更新时间展示最多 20 条。点一条核对并新建本机待办，不会修改 GitHub。'),
            const SizedBox(height: 12),
            if (snapshot.hasError) ...[
              Text(
                snapshot.error is ConnectorFailure
                    ? snapshot.error.toString()
                    : '查询失败，请稍后重试。',
              ),
              TextButton(
                onPressed: () => setState(() => request = load()),
                child: const Text('重试'),
              ),
            ] else if (!snapshot.hasData)
              const LinearProgressIndicator()
            else if (snapshot.requireData.isEmpty)
              const Text('仓库中没有未关闭的事项。')
            else
              for (final item in snapshot.requireData)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.title),
                  subtitle: Text(item.sourceUrl.toString()),
                  trailing: const Icon(Icons.add_task_rounded),
                  onTap: () => review(item),
                ),
          ],
        ),
      ),
    ),
  );
}
