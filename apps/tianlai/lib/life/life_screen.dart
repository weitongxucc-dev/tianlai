import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'diet_recognition.dart';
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
    this.canAuthorize = false,
  });

  final LifeDailyMetrics today;
  final LifeDietSummary diet;
  final List<LifeSourceReading> readings;
  final List<LifeDaySummary> history;

  /// 自动数据因为当天已有手动值而被跳过的说明。
  final List<String> conflicts;

  /// 已安装 Health Connect 但还没授权，页面给出授权入口。
  final bool canAuthorize;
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
      canAuthorize:
          _store.canRequestSourcePermissions &&
          sync.readings.any(
            (reading) => reading.state == LifeSourceState.denied,
          ),
    );
  }

  Future<void> _authorizeSources() async {
    try {
      await _store.requestSourcePermissions();
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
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
      title: const Text('生活'),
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
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
            children: [
              _header(today),
              if (today.isEmpty && content.diet.isEmpty) _startHint(),
              const SizedBox(height: 16),
              _metricCards(content),
              if (content.canAuthorize) _authorizeRow(),
              if (content.conflicts.isNotEmpty)
                _conflictNotice(content.conflicts.first),
              if (_revokedMetrics(content).isNotEmpty)
                _revokedNotice(_revokedMetrics(content)),
              const SizedBox(height: 24),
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
              const SizedBox(height: 24),
              TianlaiSectionHeader(
                title: '近 30 天',
                subtitle: '体重折线与步数柱状，空档表示当天没有记录。',
              ),
              const SizedBox(height: 10),
              LifeTrend(days: content.history, endDay: today.day),
              const SizedBox(height: 24),
              TianlaiSectionHeader(
                title: '按日',
                subtitle: '点开某一天可以改数值、写一句备注、增删饮食。',
              ),
              const SizedBox(height: 10),
              ..._dayList(content.history),
            ],
          ),
        );
      },
    ),
  );

  Widget _header(LifeDailyMetrics today) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${dateLabel(today.day)} ${lifeWeekdayLabel(today.day)}',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 5),
        Text(
          '只记录，不判断。数字是你自己的回顾，不是健康结论。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ),
  );

  Widget _authorizeRow() => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        Icon(
          Icons.link,
          size: 16,
          color: Theme.of(context).extension<TianlaiThemeTokens>()?.muted,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '可以从手机的健康数据自动读取步数、体重和血压；读取不到时退回手动录入。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        TextButton(onPressed: _authorizeSources, child: const Text('授权')),
      ],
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
            '${metrics.join('、')}原来是自动写入的，现在自动来源不可用：'
            '数值保留并按手动展示，历史不会删除；点右上角「自动来源」可以重新授权。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );

  Widget _startHint() => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: TianlaiSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('今天还没有记录', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            '手动录入体重、步数、血压和饮食始终可用，不需要任何授权。'
            '自动来源尚未接入时，照样可以手动补上今天的数值。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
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
        sourceNote: content.today.weight == null
            ? _readingMessage(content.readings, LifeMetricKind.weight)
            : null,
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
        sourceNote: content.today.steps == null
            ? _readingMessage(content.readings, LifeMetricKind.steps)
            : null,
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
        sourceNote: content.today.bloodPressure == null
            ? _readingMessage(content.readings, LifeMetricKind.bloodPressure)
            : null,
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

  String _readingDetail(
    LifeMetricSource? source,
    DateTime? at,
    LifeSourceState? state,
  ) {
    if (source == null || at == null) return '还没有数值';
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

  String? _readingMessage(
    List<LifeSourceReading> readings,
    LifeMetricKind kind,
  ) {
    for (final reading in readings) {
      if (reading.kind == kind) return reading.message;
    }
    return null;
  }

  String _dietSubtitle(LifeDietSummary diet) {
    if (diet.isEmpty) return '今天还没有记录饮食';
    final parts = <String>['${diet.counted} 条已计入'];
    if (diet.pending > 0) parts.add('${diet.pending} 条待确认');
    if (diet.unrecognized > 0) parts.add('${diet.unrecognized} 条未识别');
    return parts.join(' · ');
  }

  Widget _dietCard(LifeDietSummary diet) {
    final latest = diet.latest;
    final tokens = Theme.of(context).extension<TianlaiThemeTokens>();
    return TianlaiSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latest == null)
            Text(
              '拍一张照片，或者只写下菜名也可以。',
              style: Theme.of(context).textTheme.bodyMedium,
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
          const SizedBox(height: 12),
          Divider(
            height: 1,
            color: tokens?.line ?? Theme.of(context).dividerColor,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 16,
                color:
                    tokens?.muted ??
                    Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _recognitionHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _unconfirmedLabel(LifeDietSummary diet) {
    final parts = <String>[
      if (diet.pending > 0) '${diet.pending} 条待确认',
      if (diet.unrecognized > 0) '${diet.unrecognized} 条未识别',
    ];
    return '${parts.join(' · ')}：确认后才计入今日汇总。';
  }

  /// 识别模型未配置时给一句实话；接上真实模型后这里随之改变。
  String get _recognitionHint =>
      _store.recognition is NotConfiguredDietRecognition
      ? NotConfiguredDietRecognition.message
      : '识别结果一律先「待确认」，核对后才计入今日汇总。';

  List<Widget> _dayList(List<LifeDaySummary> history) {
    if (history.isEmpty) {
      return [
        TianlaiSurface(
          child: Text(
            '这 30 天还没有记录。今天先补一条试试。',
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
    return ListTile(
      onTap: onTap,
      leading: SizedBox(
        width: 44,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${summary.day.day}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${summary.day.month}月',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      title: Text(
        _metricsSummary(summary.metrics),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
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
    this.sourceNote,
  });

  final IconData icon;
  final String title;
  final String? value;
  final String unit;
  final String? detail;
  final VoidCallback onAction;
  final String? sourceNote;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<TianlaiThemeTokens>();
    final muted =
        tokens?.muted ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return TianlaiSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              TextButton(
                onPressed: onAction,
                child: Text(value == null ? '录入' : '修改'),
              ),
            ],
          ),
          const SizedBox(height: 2),
          if (value == null)
            Text(
              '还没有记录',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(color: muted),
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
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
                const SizedBox(width: 4),
                Text(unit, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(detail!, style: Theme.of(context).textTheme.bodySmall),
          ],
          if (sourceNote != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.sync_disabled_outlined, size: 14, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    sourceNote!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
