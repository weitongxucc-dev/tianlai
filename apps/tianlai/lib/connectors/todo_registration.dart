import 'dart:convert';
import 'package:flutter/material.dart';
import '../agent/linked_issue.dart';
import '../agent/phone_sources_screen.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'connector_contract.dart';
import 'microsoft_todo.dart';

class TodoRegistration extends StatefulWidget {
  const TodoRegistration(this.repository, {super.key});
  final RecordRepository repository;
  @override
  State<TodoRegistration> createState() => _TodoRegistrationState();
}

class _TodoRegistrationState extends State<TodoRegistration> {
  TodoSession? session;
  String? code, error, account, owner;
  Map<String, String>? credentials, lists;
  bool busy = false;
  @override
  void dispose() {
    session?.close();
    credentials = null;
    super.dispose();
  }

  Future<void> login() async {
    final api = TodoSession();
    session = api;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      owner = await LinkedIssue.ownerKey(widget.repository.database);
      if (!mounted) return;
      final result = await api.login((value) {
        if (mounted) setState(() => code = value);
      });
      if (!mounted) return;
      setState(() {
        code = null;
        account = result.account;
      });
      final names = await api.lists(result.credentials['accessToken']!);
      if (!mounted) return;
      lists = names;
      credentials = result.credentials;
    } catch (e) {
      error = e is ConnectorFailure ? e.message : '登录未成功，请重试。';
      account = null;
      code = null;
    } finally {
      api.close();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(String key) async {
    if (busy || credentials == null) return;
    setState(() => busy = true);
    try {
      if (await LinkedIssue.ownerKey(widget.repository.database) != owner) {
        throw const ConnectorFailure('本机账号已变化，请退出后重新登录。');
      }
      if (!mounted) return;
      await widget.repository.connectors.register(
        kind: ConnectorKind.microsoftTodo,
        displayName: 'Microsoft To Do · ${lists![key]}',
        configJson: jsonEncode({
          'listId': key,
          'account': account,
          'owner': owner,
        }),
        secrets: credentials!,
      );
      widget.repository.notifyChanged();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is ConnectorFailure ? e.message : '连接未保存，请重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: AppBar(title: const Text('Microsoft To Do · 试用')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('选择一份任务清单', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          const Text(
            '个人 Microsoft 账号 · Tasks.Read 可读取账号下的任务清单和任务。登录时使用基本身份信息，并允许续期。天籁先列出清单名称，只在你手动核对时读取所选清单，不发送给模型。',
          ),
          const SizedBox(height: 16),
          if (todoClientId.isEmpty)
            const Text('此版本尚未配置 Microsoft 登录，暂未开放。')
          else if (!busy && lists == null)
            FilledButton(onPressed: login, child: const Text('获取登录码')),
          if (code != null) ...[
            const Text('只在微软官方登录页输入此码，请勿发给他人。完成后返回天籁。'),
            SelectableText(
              code!,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            TextButton(
              onPressed: () async {
                try {
                  await phoneChannel.invokeMethod<void>('openMicrosoftLogin');
                } catch (_) {
                  if (mounted) {
                    setState(
                      () => error = '请在浏览器打开 https://microsoft.com/devicelogin',
                    );
                  }
                }
              },
              child: const Text('打开 Microsoft 登录页'),
            ),
          ],
          if (account != null) Text('当前账号  $account'),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (lists?.isEmpty == true) const Text('该账号暂无清单。'),
          if (lists?.isNotEmpty == true) ...[
            const Text('点选并保存后，可在每日简报手动核对。'),
            for (final e in lists!.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(e.value),
                trailing: TextButton(
                  onPressed: busy ? null : () => save(e.key),
                  child: const Text('选用此清单'),
                ),
              ),
          ],
        ],
      ),
    ),
  );
}
