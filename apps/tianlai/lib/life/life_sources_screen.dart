import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_health_rationale_screen.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_store.dart';

/// 「自动来源」设置页：看清状态、去授权、去系统里撤销，并说明数据去哪了。
///
/// 只读状态与授权，不改任何已写入的数值；撤销授权后历史仍然保留。
class LifeSourcesScreen extends StatefulWidget {
  const LifeSourcesScreen({super.key, required this.repository, this.sources});

  final RecordRepository repository;
  final LifeSources? sources;

  @override
  State<LifeSourcesScreen> createState() => _LifeSourcesScreenState();
}

class _LifeSourcesScreenState extends State<LifeSourcesScreen> {
  late final LifeSources _sources = widget.sources ?? defaultLifeSources();
  late final LifeStore _store = LifeStore.of(
    widget.repository,
    sources: _sources,
  );
  late Future<LifeSourceStatus?> _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final next = _store.sourceStatus(lifeDay(DateTime.now()));
    setState(() {
      _status = next;
    });
  }

  Future<void> _authorize() async {
    setState(() => _busy = true);
    try {
      await _store.requestSourcePermissions();
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('授权流程已结束，状态已更新。')));
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSystemSettings() async {
    try {
      await _store.openSourceSettings();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _openRationale() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LifeHealthRationaleScreen(
          repository: widget.repository,
          sources: _sources,
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('自动来源')),
    body: FutureBuilder<LifeSourceStatus?>(
      future: _status,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _reload);
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final status = snapshot.data;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            if (status == null) _noSource() else _sourceCard(status),
            const SizedBox(height: 20),
            TianlaiSectionHeader(title: '规则', subtitle: '自动数据只补空位，不覆盖你手动改过的值。'),
            const SizedBox(height: 10),
            TianlaiSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('· 手动录入的当天数值优先，自动数据不会覆盖它。'),
                  const SizedBox(height: 6),
                  Text('· 撤销授权后不再自动读取，已有数值保留，来源改为手动。'),
                  const SizedBox(height: 6),
                  Text('· 读不到、没授权、没有数据都不会写 0，也不会阻塞手动录入。'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _openRationale,
              icon: const Icon(Icons.privacy_tip_outlined),
              label: const Text('查看权限说明'),
            ),
          ],
        );
      },
    ),
  );

  Widget _noSource() => TianlaiSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('还没有可自动读取的来源', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(
          '蓝牙秤与饮食识别都还没有接入；步数、体重、血压可以先手动录入。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );

  Widget _sourceCard(LifeSourceStatus status) {
    final tokens = Theme.of(context).extension<TianlaiThemeTokens>();
    final muted =
        tokens?.muted ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final canAuthorize = status.isAvailable;
    return TianlaiSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.monitor_heart_outlined, size: 20, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  status.source,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Chip(
                label: Text(status.state.label),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 10),
          _statusLine('授权', status.authorizationLabel),
          for (final kind in LifeMetricKind.values)
            _statusLine(kind.label, status.metricLabel(kind)),
          if (status.message != null) ...[
            const SizedBox(height: 8),
            Text(status.message!, style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _busy || !canAuthorize ? null : _authorize,
                child: Text(status.granted.isEmpty ? '授权' : '重新授权'),
              ),
              OutlinedButton(
                onPressed: canAuthorize ? _openSystemSettings : null,
                child: const Text('在系统里撤销授权'),
              ),
            ],
          ),
          if (status.granted.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '撤销方式：上面的按钮会打开 Health Connect 权限页，'
              '也可以到系统设置 → 健康数据 → 本应用的权限里关闭。'
              '撤销后不再自动读取，已经写入的数值保留，来源改为手动，历史不删除。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusLine(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}
