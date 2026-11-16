import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_day_screen.dart';
import 'life_health_rationale_screen.dart';
import 'life_editors.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_sources_screen.dart';
import 'life_store.dart';
import 'life_trend.dart';

/// 「生活」页：今日体重、步数、血压、饮食，近 30 天趋势与按日列表。
///
/// 手动录入始终可用；自动来源未接入时只在卡片里说明现状，不报错、不空卡。
class LifeScreen extends StatefulWidget {
  const LifeScreen({super.key, required this.repository, this.sources});

  final RecordRepository repository;

  /// 自动来源集合。默认在 Android 上读 Health Connect，其他平台只保留手动录入。
  final LifeSources? sources;

  @override
  State<LifeScreen> createState() => _LifeScreenState();
}

class _LifeContent {
  const _LifeContent({
    required this.today,
    required this.diet,
    required this.readings,
    required this.history,
    this.conflicts = const [],
  });

  final LifeDailyMetrics today;
  final LifeDietSummary diet;
  final List<LifeSourceReading> readings;
  final List<LifeDaySummary> history;

  /// 自动数据因为当天已有手动值而被跳过的说明。
  final List<String> conflicts;

  /// 已安装 Health Connect 但还没授权，页面给出授权入口。
}

class _LifeScreenState extends State<LifeScreen> {
  late final LifeSources _sources = widget.sources ?? defaultLifeSources();
  late final LifeStore _store = LifeStore.of(
    widget.repository,
    sources: _sources,
  );
  late Future<_LifeContent> _content;
  HealthRationaleRequests? _rationale;
  StreamSubscription<void>? _rationaleSubscription;

  @override
  void initState() {
    super.initState();
    _content = _load();
    _listenRationaleRequests();
  }

  /// 系统在用户查看健康数据权限时会用 rationale intent 打开应用。
  void _listenRationaleRequests() {
    final requests = HealthRationaleRequests();
    _rationale = requests;
    _rationaleSubscription = requests.requests.listen((_) => _openRationale());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pending = await requests.takePending();
      if (pending && mounted) _openRationale();
    });
  }

  @override
  void dispose() {
    _rationaleSubscription?.cancel();
    _rationale?.dispose();
    super.dispose();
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
    if (mounted) _refresh();
  }

  Future<void> _openSources() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            LifeSourcesScreen(repository: widget.repository, sources: _sources),
      ),
    );
    if (mounted) _refresh();
  }

  Future<_LifeContent> _load() async {
    final today = lifeDay(DateTime.now());
    // 先按「手动优先」规则同步自动来源，再读回当天数值。
    final sync = await _store.syncAutomatic(today);
    final metrics = await _store.day(today);
    return _LifeContent(
      today: metrics ?? LifeDailyMetrics(day: today),
      diet: await _store.dietSummary(today),
      readings: sync.readings,
      history: await _store.history(days: 30),
      conflicts: sync.notices,
    );
  }

  void _refresh() {
    final next = _load();
    setState(() {
      _content = next;
    });
  }

  Future<void> _refreshAwait() async {
    final next = _load();
    setState(() {
      _content = next;
    });
    // 让下拉刷新等到这一轮读取结束，失败信息由 FutureBuilder 显示。
    await next.then<void>((_) {}, onError: (Object _) {});
  }

  Future<void> _editWeight(LifeDailyMetrics metrics) async {
    final outcome = await lifeEditWeight(
      context,
      _store,
      metrics.day,
      initial: metrics.weight?.value,
    );
    if (outcome != null && mounted) _refresh();
  }

  Future<void> _editSteps(LifeDailyMetrics metrics) async {
    final outcome = await lifeEditSteps(
      context,
      _store,
      metrics.day,
      initial: metrics.steps?.value,
    );
    if (outcome != null && mounted) _refresh();
  }

  Future<void> _editBloodPressure(LifeDailyMetrics metrics) async {
    final outcome = await lifeEditBloodPressure(
      context,
      _store,
      metrics.day,
      initial: metrics.bloodPressure?.value,
    );
    if (outcome != null && mounted) _refresh();
  }

  Future<void> _addDiet() async {
    final entry = await lifeAddDiet(context, _store, eatenAt: DateTime.now());
    if (entry != null && mounted) _refresh();
  }

  Future<void> _openDay(DateTime day) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LifeDayScreen(repository: widget.repository, day: day),
      ),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: FutureBuilder<_LifeContent>(
        future: _content,
        builder: (context, snapshot) {
          final day = snapshot.data?.today.day;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('生活'),
              if (day != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${dateLabel(day)} ${lifeWeekdayLabel(day)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      actions: [
        IconButton(
          tooltip: '自动来源',
          onPressed: _openSources,
          icon: const Icon(Icons.monitor_heart_outlined),
        ),
        IconButton(
          tooltip: '刷新',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<_LifeContent>(
      future: _content,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _refresh);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final content = snapshot.data!;
        final today = content.today;
        return RefreshIndicator(
          onRefresh: _refreshAwait,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
            children: [
              if (today.isEmpty && content.diet.isEmpty) _startHint(),
              const SizedBox(height: 12),
              _metricCards(content),
              ?_sourceNotice(content),
              if (content.conflicts.isNotEmpty)
                _conflictNotice(content.conflicts.first),
              if (_revokedMetrics(content).isNotEmpty)
                _revokedNotice(_revokedMetrics(content)),
              const SizedBox(height: 24),
              if (content.diet.isEmpty)
                _dietEmptyAction()
              else ...[
                TianlaiSectionHeader(
                  title: '今日饮食',
                  subtitle: _dietSubtitle(content.diet),
                  action: TextButton.icon(
                    onPressed: _addDiet,
                    icon: const Icon(Icons.add_a_photo_outlined),
                    label: const Text('新增'),
                  ),
                ),
                const SizedBox(height: 10),
                _dietCard(content.diet),
              ],
              const SizedBox(height: 24),
              const TianlaiSectionHeader(title: '近 30 天'),
              const SizedBox(height: 10),
              LifeTrend(days: content.history, endDay: today.day),
              const SizedBox(height: 24),
              const TianlaiSectionHeader(title: '按日'),
              const SizedBox(height: 10),
              ..._dayList(content.history),
            ],
          ),
        );
      },
    ),
  );

  Widget _conflictNotice(String notice) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline,
          size: 16,
          color: Theme.of(context).extension<TianlaiThemeTokens>()?.muted,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(notice, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    ),
  );

  Widget _revokedNotice(List<String> metrics) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.link_off,
          size: 16,
          color: Theme.of(context).extension<TianlaiThemeTokens>()?.muted,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${metrics.join('、')}的自动来源已断开，数值保留为手动记录。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );

  Widget _startHint() => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Text('今天还没有记录', style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _metricCards(_LifeContent content) {
    final cards = [
      _MetricCard(
        icon: Icons.monitor_weight_outlined,
        title: LifeMetricKind.weight.label,
        value: content.today.weight?.value.toStringAsFixed(1),
        unit: 'kg',
        detail: _readingDetail(
          content.today.weight?.source,
          content.today.weight?.updatedAt,
          _stateFor(content.readings, LifeMetricKind.weight),
        ),
        onAction: () => _editWeight(content.today),
      ),
      _MetricCard(
        icon: Icons.directions_walk_outlined,
        title: LifeMetricKind.steps.label,
        value: content.today.steps == null
            ? null
            : lifeStepsDigits(content.today.steps!.value),
        unit: '步',
        detail: _readingDetail(
          content.today.steps?.source,
          content.today.steps?.updatedAt,
          _stateFor(content.readings, LifeMetricKind.steps),
        ),
        onAction: () => _editSteps(content.today),
      ),
      _MetricCard(
        icon: Icons.favorite_border,
        title: LifeMetricKind.bloodPressure.label,
        value: content.today.bloodPressure?.value.valueLabel,
        unit: 'mmHg',
        detail: content.today.bloodPressure == null
            ? null
            : [
                if (content.today.bloodPressure!.value.pulse != null)
                  '心率 ${content.today.bloodPressure!.value.pulse} 次/分',
                _readingDetail(
                  content.today.bloodPressure!.source,
                  content.today.bloodPressure!.updatedAt,
                  _stateFor(content.readings, LifeMetricKind.bloodPressure),
                ),
              ].join(' · '),
        onAction: () => _editBloodPressure(content.today),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 700) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < cards.length; index++) ...[
                  if (index > 0) const SizedBox(width: 12),
                  Expanded(child: cards[index]),
                ],
              ],
            ),
          );
        }
        return Column(
          children: [
            for (var index = 0; index < cards.length; index++) ...[
              if (index > 0) const SizedBox(height: 12),
              cards[index],
            ],
          ],
        );
      },
    );
  }

  String? _readingDetail(
    LifeMetricSource? source,
    DateTime? at,
    LifeSourceState? state,
  ) {
    if (source == null || at == null) return null;
    return '${lifeDisplaySource(source, state).label} · ${lifeTimeLabel(at)}';
  }

  LifeSourceState? _stateFor(
    List<LifeSourceReading> readings,
    LifeMetricKind kind,
  ) {
    for (final reading in readings) {
      if (reading.kind == kind) return reading.state;
    }
    return null;
  }

  /// 曾经是自动写入、但现在自动来源不再可用（撤销授权/没安装/读取失败）的指标。
  List<String> _revokedMetrics(_LifeContent content) {
    final revoked = <String>[];
    void check(LifeMetricSource? source, LifeMetricKind kind) {
      if (source == null || !source.isAutomatic) return;
      final state = _stateFor(content.readings, kind);
      if (state != null && !state.isConnected) revoked.add(kind.label);
    }

    check(content.today.weight?.source, LifeMetricKind.weight);
    check(content.today.steps?.source, LifeMetricKind.steps);
    check(content.today.bloodPressure?.source, LifeMetricKind.bloodPressure);
    return revoked;
  }

  /// 自动来源没读到时，只在数值卡下方合并成一行说明，避免每张卡重复同一段话。
  Widget? _sourceNotice(_LifeContent content) {
    if (content.today.weight != null &&
        content.today.steps != null &&
        content.today.bloodPressure != null) {
      return null;
    }
    String? label;
    var denied = false;
    var unavailable = false;
    var failed = false;
    for (final reading in content.readings) {
      if (reading.state == LifeSourceState.denied) denied = true;
      if (reading.state == LifeSourceState.notConnected) unavailable = true;
      if (reading.state == LifeSourceState.failed) failed = true;
    }
    if (denied) {
      label = '健康数据未授权';
    } else if (unavailable) {
      label = content.readings.any(
        (reading) => reading.message.contains('需要更新'),
      )
          ? 'Health Connect 需要更新'
          : '未安装 Health Connect';
    } else if (failed) {
      label = '自动来源读取失败';
    } else if (content.readings.any((reading) => reading.sample == null)) {
      label = '今天还没有自动数据';
    }
    if (label == null) return null;
    final tokens = context.tianlai;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: tokens.surfaceRaised,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openSources,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.line),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                Icon(Icons.monitor_heart_outlined, size: 16, color: tokens.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: tokens.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _dietSubtitle(LifeDietSummary diet) {
    if (diet.isEmpty) return '今天还没有记录饮食';
    final parts = <String>['${diet.counted} 条已计入'];
    if (diet.pending > 0) parts.add('${diet.pending} 条待确认');
    if (diet.unrecognized > 0) parts.add('${diet.unrecognized} 条未识别');
    return parts.join(' · ');
  }

  /// 没有饮食记录时只留一个动作行，不再显示空的标题和说明。
  Widget _dietEmptyAction() {
    final tokens = context.tianlai;
    return Material(
      color: tokens.surfaceRaised,
      borderRadius: TianlaiRadii.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _addDiet,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: TianlaiRadii.surface,
            border: Border.all(color: tokens.line),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Icon(Icons.restaurant_outlined, size: 20, color: tokens.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '记录一餐',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Icon(Icons.add_rounded, size: 20, color: tokens.accentText),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dietCard(LifeDietSummary diet) {
    final latest = diet.latest;
    return TianlaiSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latest == null)
            Text(
              '还没有饮食记录',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
            )
          else
            Row(
              children: [
                _DietThumbnail(entry: latest),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        latest.label,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        latest.detailLabel,
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          if (diet.hasUnconfirmed) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _unconfirmedLabel(diet),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: () => _openDay(lifeDay(DateTime.now())),
                  child: const Text('去确认'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _unconfirmedLabel(LifeDietSummary diet) {
    final parts = <String>[
      if (diet.pending > 0) '${diet.pending} 条待确认',
      if (diet.unrecognized > 0) '${diet.unrecognized} 条未识别',
    ];
    return parts.join(' · ');
  }

  List<Widget> _dayList(List<LifeDaySummary> history) {
    if (history.isEmpty) {
      return [
        TianlaiSurface(
          child: Text(
            '这 30 天还没有记录',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ];
    }
    final ordered = history.reversed.toList();
    return [
      TianlaiSurface(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            for (var index = 0; index < ordered.length; index++) ...[
              if (index > 0) const Divider(height: 1),
              _DayTile(
                summary: ordered[index],
                onTap: () => _openDay(ordered[index].day),
              ),
            ],
          ],
        ),
      ),
    ];
  }
}

String _metricsSummary(LifeDailyMetrics metrics) {
  final parts = <String>[
    if (metrics.weight != null) lifeWeightLabel(metrics.weight!.value),
    if (metrics.steps != null) lifeStepsLabel(metrics.steps!.value),
    if (metrics.bloodPressure != null)
      '血压 ${metrics.bloodPressure!.value.valueLabel}',
  ];
  if (parts.isEmpty) {
    return metrics.note.trim().isEmpty ? '只有一条备注' : '备注：${metrics.note}';
  }
  return parts.join(' · ');
}

class _DayTile extends StatelessWidget {
  const _DayTile({required this.summary, required this.onTap});

  final LifeDaySummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = summary.dietCount == 0
        ? '饮食未记录'
        : '饮食 ${summary.dietCount} 条';
    // 日期放在标题行里，而不是固定宽度的 leading：字体放大时不会撑破行高。
    return ListTile(
      onTap: onTap,
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${summary.day.month}/${summary.day.day}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _metricsSummary(summary.metrics),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
    );
  }
}

class _DietThumbnail extends StatelessWidget {
  const _DietThumbnail({required this.entry});

  final LifeDietEntry entry;

  static const double _size = 56;

  @override
  Widget build(BuildContext context) {
    final path = entry.media?.path;
    if (path == null) {
      return Container(
        width: _size,
        height: _size,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: TianlaiRadii.small,
        ),
        child: Icon(
          Icons.restaurant_outlined,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }
    return ClipRRect(
      borderRadius: TianlaiRadii.small,
      child: Image.file(
        File(path),
        width: _size,
        height: _size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: _size,
          height: _size,
          alignment: Alignment.center,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Text(
            '照片\n读取失败',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.unit,
    required this.detail,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String? value;
  final String unit;
  final String? detail;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final hasValue = value != null;
    return Material(
      color: tokens.surfaceRaised,
      borderRadius: TianlaiRadii.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onAction,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: TianlaiRadii.surface,
            border: Border.all(color: tokens.line),
          ),
          padding: const EdgeInsets.fromLTRB(16, 13, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: tokens.muted),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      title,
                      style: text.labelMedium?.copyWith(
                        fontSize: 12.5,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: text.labelMedium?.copyWith(fontSize: 12),
                    ),
                    onPressed: onAction,
                    child: Text(hasValue ? '修改' : '录入'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (!hasValue)
                Text(
                  '—',
                  style: text.headlineSmall?.copyWith(color: tokens.muted),
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        value!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.headlineSmall?.copyWith(
                          fontSize: 26,
                          letterSpacing: -.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(unit, style: text.bodySmall?.copyWith(fontSize: 11.5)),
                  ],
                ),
              if (detail != null && hasValue) ...[
                const SizedBox(height: 5),
                Text(
                  detail!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(fontSize: 11.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
