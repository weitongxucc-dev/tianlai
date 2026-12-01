import 'dart:convert';
import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../records/record.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'cloud_sync.dart';
import 'local_sync.dart';
import 'sync_status.dart';

/// Account and cloud sync entry. Login uses an email and a password; nothing
/// is uploaded until the owner signs in, and local records always stay on the
/// device.
class SyncAccountScreen extends StatefulWidget {
  const SyncAccountScreen({super.key, required this.repository});

  final RecordRepository repository;

  @override
  State<SyncAccountScreen> createState() => _SyncAccountScreenState();
}

class _SyncAccountScreenState extends State<SyncAccountScreen> {
  late final CloudSync _cloud;
  late final TextEditingController _email;
  late final TextEditingController _password;
  bool _busy = false;
  bool _loaded = false;
  bool _signUpMode = false;
  String? _sessionEmail;
  String? _sessionOwnerId;
  int _pending = 0;
  int _lastSent = 0;
  int _lastFailed = 0;
  bool _hasLastRun = false;
  List<SyncOperationView> _queue = const [];
  List<Map<String, Object?>> _conflicts = [];
  String _queueSummary = '';

  @override
  void initState() {
    super.initState();
    _cloud = CloudSync(widget.repository);
    _email = TextEditingController();
    _password = TextEditingController();
    _reload();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final session = await _cloud.storedSession();
    final pending = await _cloud.pendingCount();
    final queue = await _cloud.recentOperations();
    final conflicts = session == null
        ? <Map<String, Object?>>[]
        : await widget.repository.database.query(
            'sync_inbox',
            where: 'owner_id = ? AND state = ?',
            whereArgs: [session.ownerId, 'conflict'],
            orderBy: 'server_cursor',
          );
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _conflicts = conflicts;
      _sessionEmail = session?.email.trim().isNotEmpty == true
          ? session!.email
          : null;
      _sessionOwnerId = session?.ownerId;
      _pending = pending;
      _queue = queue.map(describeSyncOperation).toList();
      _queueSummary = describeQueueSummary(queue);
    });
  }

  Future<void> _compare(Map<String, Object?> item) async {
    try {
      final envelope =
          jsonDecode(item['envelope'] as String) as Map<String, dynamic>;
      final remote = RecordDraft.fromJson(
        jsonDecode(envelope['payload'] as String) as Map<String, dynamic>,
      );
      final current = await widget.repository.get(remote.entryId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('核对冲突版本'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '本机 · 第 ${current.revision} 版',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (current.title.isNotEmpty) Text(current.title),
                SelectableText(current.body),
                const Divider(),
                Text(
                  '远端 · 第 ${envelope['local_revision']} 版',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (remote.title.isNotEmpty) Text(remote.title),
                SelectableText(remote.body),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('返回'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  /// 同步失败一律用分类文案反馈，不把异常原文或堆栈抛到界面。
  void _reportSyncFailure(Object error) {
    if (!mounted) return;
    if (error is SyncOwnerMismatch) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
      return;
    }
    final copy = describeFailureKind(classifySyncFailure(error));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${copy.label}：${copy.nextStep}')));
  }

  Future<void> _retryOne(String operationId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _cloud.retryOperation(operationId);
      await _reload();
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('尚未登录，记录继续保留在本机。')));
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.failed > 0 ? '这条仍未上传成功，本机记录完整保留。' : '这条已上传。'),
        ),
      );
    } catch (error) {
      _reportSyncFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retryAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _cloud.retryAll();
      await _reload();
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('尚未登录，记录继续保留在本机。')));
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.failed > 0
                ? '${result.sent} 条已上传，${result.failed} 条仍未成功。'
                : '${result.sent} 条已全部上传。',
          ),
        ),
      );
    } catch (error) {
      _reportSyncFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 登录失效时只清会话，本机记录与未上传队列都保留，重新登录后继续。
  Future<void> _relogin() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _cloud.logout();
      if (!mounted) return;
      setState(() {
        _hasLastRun = false;
        _signUpMode = false;
      });
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请重新登录；未上传的记录仍在本机。')));
    } catch (error) {
      _reportSyncFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (!email.contains('@') || !email.split('@').last.contains('.')) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入有效的邮箱地址。')));
      return;
    }
    if (password.length < 8) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('密码至少 8 位。')));
      return;
    }
    setState(() => _busy = true);
    try {
      if (_signUpMode) {
        await _cloud.signUp(email, password);
      } else {
        await _cloud.login(email, password);
      }
      _password.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_signUpMode ? '账号已创建，本机记录开始同步。' : '登录成功，本机记录开始同步。'),
        ),
      );
      await _runSync();
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sync() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _runSync();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runSync() async {
    try {
      final result = await _cloud.syncNow();
      await _reload();
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('尚未登录，记录继续保留在本机。')));
        return;
      }
      setState(() {
        _hasLastRun = true;
        _lastSent = result.sent;
        _lastFailed = result.failed;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '上传 ${result.sent} 条，收到 ${result.received} 条。'
            '${result.failed > 0 ? '上传失败 ${result.failed} 条。' : ''}'
            '${result.waiting > 0 ? '${result.waiting} 条等待关联资料。' : ''}'
            '${result.conflicts > 0 ? '${result.conflicts} 条与本机版本冲突，已保留双方内容。' : ''}',
          ),
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _logout() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出云端账号？'),
        content: const Text('本机全部记录、原音和照片都会完整保留，只是不再上传；未完成的同步会等下次登录后继续。'),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      await _cloud.logout();
      if (!mounted) return;
      setState(() {
        _hasLastRun = false;
      });
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已退出。本机资料完整保留。')));
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _statusRow({
    required IconData icon,
    required String title,
    required String value,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: context.tianlai.signal),
    title: Text(title),
    subtitle: Text(value),
  );

  Widget _queueRow(SyncOperationView item) {
    final scheme = Theme.of(context).colorScheme;
    final stageColor = switch (item.stage) {
      SyncStage.uploaded => scheme.primary,
      SyncStage.failed => scheme.error,
      _ => muted,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      item.stageLabel,
                      style: TextStyle(
                        color: stageColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                if (item.failureLabel != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${item.failureLabel} · ${item.nextStep}',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          if (item.canRetry)
            TextButton(
              onPressed: _busy ? null : () => _retryOne(item.operationId),
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('账号与同步')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
      children: [
        TianlaiSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('云端备份', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              _statusRow(
                icon: Icons.cloud_outlined,
                title: '云端项目',
                value: _cloud.project == null ? '未配置' : '已连接',
              ),
              if (_sessionEmail != null)
                _statusRow(
                  icon: Icons.person_outline,
                  title: '登录账号',
                  value: '$_sessionEmail · $_pending 条待同步$_ownerLabel',
                )
              else
                _statusRow(
                  icon: Icons.cloud_off_outlined,
                  title: '登录账号',
                  value: !_loaded
                      ? '正在读取…'
                      : _pending == 0
                      ? '未登录 · 记录仅保存在本机'
                      : '未登录 · $_pending 条待上传，仍保存在本机',
                ),
              if (_hasLastRun)
                _statusRow(
                  icon: Icons.done_all_outlined,
                  title: '最近同步',
                  value: _lastFailed > 0
                      ? '$_lastSent 条成功，$_lastFailed 条待重试'
                      : '$_lastSent 条成功',
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (_cloud.project == null) ...[
          Text('云端同步不可用', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('当前安装未包含云端项目配置；资料仍保存在本机。'),
        ] else if (_sessionEmail == null) ...[
          Text(
            _signUpMode ? '创建云端账号' : '登录云端账号',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (_signUpMode) const Text('设置密码后，本机记录会同步到云端。'),
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: '邮箱地址',
              prefixIcon: Icon(Icons.mail_outline),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: '密码（至少 8 位）',
              prefixIcon: Icon(Icons.password_outlined),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: _busy ? _spinner : const Icon(Icons.login),
            label: Text(_signUpMode ? '创建账号并同步' : '登录'),
          ),
          const SizedBox(height: 4),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: context.tianlai.muted),
            onPressed: _busy
                ? null
                : () => setState(() => _signUpMode = !_signUpMode),
            child: Text(_signUpMode ? '已有账号？直接登录' : '首次使用？创建账号'),
          ),
        ] else ...[
          Text('同步', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _sync,
            icon: _busy ? _spinner : const Icon(Icons.sync),
            label: const Text('立即同步'),
          ),
          const SizedBox(height: 20),
          Text('同步状态', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(_queueSummary, style: const TextStyle(color: muted)),
          const SizedBox(height: 8),
          for (final item in _conflicts)
            ListTile(
              leading: const Icon(Icons.merge_type),
              title: const Text('核对冲突版本'),
              onTap: () => _compare(item),
            ),
          for (final item in _queue) _queueRow(item),
          if (_queue.any((item) => item.stage == SyncStage.failed)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _retryAll,
              icon: const Icon(Icons.refresh),
              label: const Text('全部重试'),
            ),
          ],
          if (_queue.any(
            (item) => item.failureKind == SyncFailureKind.authExpired,
          )) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('登录已失效，需要重新登录后继续上传。')),
                TextButton(
                  onPressed: _busy ? null : _relogin,
                  child: const Text('重新登录'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : _logout,
            child: const Text('退出登录'),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          '云端同步只上传你允许的内容；退出登录或断网都不会删除本机资料。',
          style: TextStyle(color: context.tianlai.muted),
        ),
      ],
    ),
  );

  Widget get _spinner => const SizedBox(
    width: 18,
    height: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  String get _ownerLabel =>
      _sessionOwnerId == null || _sessionOwnerId!.length < 8
      ? ''
      : ' · ${_sessionOwnerId!.substring(0, 8)}';
}
