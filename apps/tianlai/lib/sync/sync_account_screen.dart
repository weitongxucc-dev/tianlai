import 'dart:convert';
import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../records/record.dart';
import '../ui/app_theme.dart';
import '../ui/tool_intro.dart';
import '../ui/dialog_actions.dart';
import '../ui/tool_choices.dart';
import 'cloud_sync.dart';
import 'local_sync.dart';
import 'sync_status.dart';
import 'media_cloud_sync.dart';

/// First sync requires a separate decision about this local archive.
class SyncAccountScreen extends StatefulWidget {
  const SyncAccountScreen({super.key, required this.repository, this.cloud});

  final RecordRepository repository;
  final CloudSync? cloud;

  @override
  State<SyncAccountScreen> createState() => _SyncAccountScreenState();
}

class _SyncAccountScreenState extends State<SyncAccountScreen> {
  late final CloudSync _cloud;
  late final TextEditingController _email;
  late final TextEditingController _password;
  bool _busy = false;
  bool _showPassword = false;
  bool _signUpMode = false;
  CloudSyncSummary? _summary;
  bool _readFailed = false;
  int _readGeneration = 0;
  String? get _sessionEmail =>
      _summary?.session?.email.trim().isNotEmpty == true
      ? _summary!.session!.email
      : null;
  bool get _canSync =>
      _cloud.project != null &&
      _summary?.session != null &&
      !_summary!.needsConfirmation &&
      _summary!.owner == _summary!.session!.ownerId;

  @override
  void initState() {
    super.initState();
    _cloud = widget.cloud ?? CloudSync(widget.repository);
    widget.repository.addListener(_reload);
    _email = TextEditingController();
    _password = TextEditingController();
    _reload();
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final generation = ++_readGeneration;
    try {
      final summary = await _cloud.summary();
      if (!mounted || generation != _readGeneration) return;
      setState(() {
        _summary = summary;
        if (summary.owner != null || summary.session != null) {
          _signUpMode = false;
        }
        _readFailed = false;
      });
    } on Exception {
      if (mounted && generation == _readGeneration) {
        setState(() => _readFailed = true);
      }
    }
  }

  Future<void> _select(BackupOriginal item, bool selected) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _cloud.selectMedia(item.id, selected);
    } catch (error) {
      _reportSyncFailure(error);
    } finally {
      await _reload();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _compare(Map<String, Object?> item) async {
    try {
      if (item['entity_type'] != 'entry' || item['envelope'] == null) {
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const Text('核对两个版本'),
            content: SelectableText(
              '${_entityLabel(item['entity_type'])} · ${item['entity_id']}\n'
              '本机版本 ${item['local_revision'] ?? '未知'} · 云端版本 ${item['remote_revision'] ?? '未知'}。请在两台设备上核对内容，双方版本均已保留。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('返回'),
              ),
            ],
          ),
        );
        return;
      }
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
          title: const Text('核对两个版本'),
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
                  '云端 · 第 ${envelope['local_revision']} 版',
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
        ).showSnackBar(const SnackBar(content: Text('本轮未连接云端，记录继续保留在本机。')));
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
        ).showSnackBar(const SnackBar(content: Text('本轮未连接云端，记录继续保留在本机。')));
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
      if (!mounted) return;
      _email.clear();
      _password.clear();
      _showPassword = false;
      await _reload();
      if (!mounted || _readFailed) return;
      if (_canSync) {
        await _runSync();
      } else if (_summary?.needsConfirmation == true &&
          _summary?.session != null) {
        await _askToBind(_summary!);
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askToBind(CloudSyncSummary snapshot) async {
    final account = snapshot.session!;
    final name = account.email.trim().isEmpty ? account.ownerId : account.email;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => ToolConfirmation(
        title: '把这份资料同步到这个账号？',
        icon: Icons.cloud_outlined,
        confirm: '确认并同步',
        body: Text(
          '$name\n服务地址：${_cloud.project!.projectUrl}\n\n本机有 ${snapshot.pending} 项待上传，已勾选 ${snapshot.pendingMedia} 份待备份原件。'
          '确认后会上传待同步内容并接收此账号的记录。以后这份本机资料只能和这个账号同步。'
          '\n\n不确定时可以先取消，继续在本机使用。',
        ),
      ),
    );
    if (!mounted || ok != true) return;
    await _cloud.confirmArchiveOwner(account.ownerId);
    if (!mounted) return;
    await _reload();
    if (mounted && !_readFailed && _canSync) await _runSync();
  }

  Future<void> _confirmFirstSync(CloudSyncSummary summary) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _askToBind(summary);
    } catch (error) {
      if (mounted) showFailure(context, error);
      await _reload();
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
        ).showSnackBar(const SnackBar(content: Text('本轮未连接云端，记录继续保留在本机。')));
        return;
      }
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
      builder: (_) => const ToolConfirmation(
        title: '退出登录？',
        icon: Icons.logout_rounded,
        confirm: '退出',
        body: Text('退出后停止云端同步。本机记录、原音和照片仍可在这台设备上查看。'),
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      await _cloud.logout();
      if (!mounted) return;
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

  String _entityLabel(Object? type) => switch (type) {
    'entry' => '生活记录',
    'life_metric' => '日常指标',
    'life_diet' => '饮食条目',
    'media' => '媒体索引',
    'agent_message' => '会话消息',
    'agent_thread' => '会话',
    'agent_task' => '任务',
    'agent_memory' => '记忆',
    'agent_schedule' => '日程',
    'agent_connector' => '其他应用',
    _ => '同步记录',
  };

  Widget _queueRow(BuildContext context, SyncOperation operation) {
    final item = describeSyncOperation(operation);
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
                        operation.entityType == 'entry'
                            ? item.title
                            : _entityLabel(operation.entityType),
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
                        fontWeight: TianlaiType.emphasis,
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
          if (_canSync && item.canRetry)
            TextButton(
              onPressed: _busy ? null : () => _retryOne(item.operationId),
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: tianlaiDetailBar(context, '账号与同步'),
    body: Builder(builder: _body),
  );

  Widget _body(BuildContext context) {
    final summary = _summary;
    if (_readFailed) {
      return Center(
        child: TextButton(
          onPressed: _reload,
          child: const Text('读取同步状态失败，点此重试'),
        ),
      );
    }
    if (summary == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final queue = summary.queue;
    final signedIn = summary.session != null;
    final text = Theme.of(context).textTheme;
    final available = _cloud.project != null;
    final awaitingOwner = available && signedIn && summary.needsConfirmation;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        ToolIntro(
          signedIn
              ? (_sessionEmail ?? '已登录')
              : available
              ? '换台设备，接着写'
              : '记录保存在本机',
          !available
              ? '这个版本暂不支持云端同步。换手机前，请先到「备份与找回记录」保存副本。'
              : awaitingOwner
              ? '已登录，尚未开启同步。本机记录仍留在这台设备上。'
              : signedIn
              ? '最近同步 · ${summary.lastRun ?? '尚无记录'}'
              : summary.owner == null
              ? '登录后由你决定是否同步。不登录也能继续使用本机资料。'
              : '登录原账号后继续同步。退出后本机资料仍可查看。',
          ToolDrawing.letter,
        ),
        if (awaitingOwner)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: _busy ? null : () => _confirmFirstSync(summary),
              child: const Text('核对账号并开启同步'),
            ),
          ),
        if (summary.owner != null && available && !signedIn) ...[
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            title: const Text('请使用原账号登录'),
            subtitle: const Text('本机记录已经绑定账号，点此查看编号'),
            children: [SelectableText(summary.owner!, style: text.bodyMedium)],
          ),
        ],
        if (available && !signedIn) ...[
          const SizedBox(height: 18),
          if (summary.owner == null)
            ToolChoices(
              first: '登录',
              second: '注册',
              secondSelected: _signUpMode,
              onSelect: _busy
                  ? null
                  : (signup) => setState(() {
                      _signUpMode = signup;
                      _showPassword = false;
                      _password.clear();
                    }),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _email,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: '邮箱地址',
              prefixIcon: Icon(Icons.mail_outline_rounded),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _password,
            enabled: !_busy,
            obscureText: !_showPassword,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '密码',
              hintText: '至少 8 位',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _showPassword ? '隐藏密码' : '显示密码',
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(
                  _showPassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('登录后会同步本机记录。照片和录音原件只上传你勾选的部分。', style: text.bodyMedium),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _submit,
              icon: _busy ? _spinner : const Icon(Icons.arrow_forward_rounded),
              iconAlignment: IconAlignment.end,
              label: Text(_signUpMode ? '创建账号' : '登录账号'),
            ),
          ),
        ],
        const SizedBox(height: 20),
        const TianlaiRule(),
        const SizedBox(height: 16),
        Text(available ? '同步进度' : '本机记录', style: text.titleLarge),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${summary.pending} 条待上传 · ${summary.conflicts.length} 条待核对',
          ),
          subtitle: signedIn && available
              ? null
              : Text('最近同步 · ${summary.lastRun ?? '尚无记录'}'),
        ),
        if (_canSync)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _busy ? null : _sync,
              icon: _busy ? _spinner : const Icon(Icons.sync),
              label: const Text('立即同步'),
            ),
          ),
        for (final item in summary.conflicts)
          ListTile(
            leading: const Icon(Icons.difference_outlined),
            title: Text('${_entityLabel(item['entity_type'])} · 版本冲突'),
            subtitle: const Text('双方内容均已保留，点此核对'),
            onTap: () => _compare(item),
          ),
        for (final item in queue)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _queueRow(context, item),
          ),
        if (summary.pending > queue.length)
          const ListTile(subtitle: Text('显示最早的 30 项待上传内容')),
        if (_canSync &&
            queue.any((item) => item.status == SyncOperationStatus.failed))
          TextButton(
            onPressed: _busy ? null : _retryAll,
            child: const Text('重试失败项'),
          ),
        if (signedIn &&
            available &&
            ((!_canSync && !awaitingOwner) ||
                queue.any(
                  (item) => item.failureKind == SyncFailureKind.authExpired,
                )))
          TextButton(
            onPressed: _busy ? null : _relogin,
            child: const Text('重新登录'),
          ),
        const SizedBox(height: 20),
        const TianlaiRule(),
        const SizedBox(height: 16),
        Text('照片与录音原件', style: text.titleLarge),
        if (available || summary.pendingMedia > 0)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('已勾选待备份 ${summary.pendingMedia} 份'),
            subtitle: Text(
              '只上传勾选的原件，本机仍保留。${awaitingOwner
                  ? '确认本机资料归属后可勾选。'
                  : signedIn
                  ? '取消勾选会停止后续备份，已有云端副本保留。'
                  : available
                  ? '登录后可勾选。'
                  : '当前无法上传。'}',
            ),
          ),
        if (summary.originals.isEmpty)
          const ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('本机暂无媒体原件'),
          ),
        for (final item in summary.originals)
          CheckboxListTile(
            value: item.state != null,
            title: Text(item.label),
            subtitle: Text(switch (item.state) {
              null => '未勾选备份',
              SyncMediaState.ready => '已备份',
              SyncMediaState.failed => '上传失败，点「立即同步」重试',
              _ => '等待备份',
            }),
            onChanged: !_canSync || _busy
                ? null
                : (value) => _select(item, value == true),
          ),
        if (signedIn)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: TextButton(
              onPressed: _busy ? null : _logout,
              child: const Text('退出登录'),
            ),
          ),
      ],
    );
  }

  Widget get _spinner => const SizedBox(
    width: 18,
    height: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
