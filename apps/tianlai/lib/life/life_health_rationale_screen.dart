import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'blue_hour.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_store.dart';

/// Health Connect 的权限说明页。
///
/// 系统在用户查看健康数据权限时用 `ACTION_SHOW_PERMISSIONS_RATIONALE`
/// 打开本应用，Dart 侧收到请求后展示这一页。
class LifeHealthRationaleScreen extends StatefulWidget {
  const LifeHealthRationaleScreen({
    super.key,
    required this.repository,
    this.sources,
  });

  final RecordRepository repository;
  final LifeSources? sources;

  @override
  State<LifeHealthRationaleScreen> createState() =>
      _LifeHealthRationaleScreenState();
}

class _LifeHealthRationaleScreenState extends State<LifeHealthRationaleScreen> {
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
    _status = _store.sourceStatus(lifeDay(DateTime.now()));
  }

  void _refresh() {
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
      _refresh();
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

  @override
  Widget build(BuildContext context) => lifeBlueHourPage(
    context,
    Scaffold(
      appBar: AppBar(title: const Text('权限说明')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          TianlaiSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '天籁之声只读步数、体重和血压',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  '这些数值只用来在「生活」页记录自己的日常，不判断健康状态。',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TianlaiSectionHeader(title: '会读什么', subtitle: '只读这三项，读取范围是当天。'),
          const SizedBox(height: 10),
          TianlaiSurface(
            child: Column(
              children: [
                for (final kind in LifeMetricKind.values)
                  _RationaleRow(
                    icon: switch (kind) {
                      LifeMetricKind.weight => Icons.monitor_weight_outlined,
                      LifeMetricKind.steps => Icons.directions_walk_outlined,
                      LifeMetricKind.bloodPressure => Icons.favorite_border,
                    },
                    title: kind.label,
                    detail: '只读取数值与时间，不写入。',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TianlaiSectionHeader(title: '不会做什么'),
          const SizedBox(height: 10),
          TianlaiSurface(
            child: Column(
              children: const [
                _RationaleRow(
                  icon: Icons.block_outlined,
                  title: '不写入健康数据',
                  detail: '不会往 Health Connect 里加记录，也不会修改别人写的数据。',
                ),
                _RationaleRow(
                  icon: Icons.cloud_off_outlined,
                  title: '不上传',
                  detail: '读到的数值只保存在本机数据库，没有上传到服务器。',
                ),
                _RationaleRow(
                  icon: Icons.tune_outlined,
                  title: '可以随时收回',
                  detail: '在系统里撤销授权后不再自动读取；已经写入的数值保留，来源改为手动，历史不删除。',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder<LifeSourceStatus?>(
            future: _status,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TianlaiSurface(
                  child: Text(
                    '暂时读不到健康数据的状态：可以点下面的「在系统里管理权限」，'
                    '或者返回生活页手动录入。',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                );
              }
              final status = snapshot.data;
              if (status == null) {
                return TianlaiSurface(
                  child: Text(
                    '这台设备没有可自动读取的健康数据来源：生活页可以手动录入。',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                );
              }
              return _statusCard(status);
            },
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _authorize,
            icon: const Icon(Icons.verified_user_outlined),
            label: const Text('去授权'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _openSystemSettings,
            icon: const Icon(Icons.settings_outlined),
            label: const Text('在系统里管理权限'),
          ),
          const SizedBox(height: 10),
          Text(
            '授权页由系统弹出；如果之前拒绝过，可以在这里再点一次。'
            '撤销授权后，生活页已有的数值仍然保留。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );

  Widget _statusCard(LifeSourceStatus status) => TianlaiSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                status.source,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              status.state.label,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text('授权：${status.authorizationLabel}'),
        const SizedBox(height: 6),
        for (final kind in LifeMetricKind.values)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${kind.label}：${status.metricLabel(kind)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (status.message != null) ...[
          const SizedBox(height: 8),
          Text(status.message!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    ),
  );
}

class _RationaleRow extends StatelessWidget {
  const _RationaleRow({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, size: 20),
    title: Text(title, style: Theme.of(context).textTheme.labelLarge),
    subtitle: Text(detail, style: Theme.of(context).textTheme.bodySmall),
  );
}
