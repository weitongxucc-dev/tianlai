import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_day_screen.dart';
import 'life_health_rationale_screen.dart';
import 'life_editors.dart';
import 'life_entry_screen.dart';
import 'life_metric_matrix.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_sources_screen.dart';
import 'life_store.dart';
import 'life_trend.dart';

const _blueHourTop = Color(0xffdae2fc);
const _blueHourSurface = Color(0xfff1f3ff);
const _blueHourDusk = Color(0xffd7c3d3);
const _blueHourPrimary = Color(0xff1e2a5a);
const _blueHourPrimaryContainer = Color(0xff3e5a9a);
const _blueHourRaised = Color(0xeaffffff);
const _blueHourSunken = Color(0xffdae2fc);
const _blueHourInk = Color(0xff131b2e);
const _blueHourMuted = Color(0xff45464f);
const _blueHourLine = Color(0xffc6c5d0);

const _lifeTokens = TianlaiThemeTokens(
  surface: _blueHourSurface,
  surfaceRaised: _blueHourRaised,
  surfaceSunken: _blueHourSunken,
  ink: _blueHourInk,
  muted: _blueHourMuted,
  line: _blueHourLine,
  accent: _blueHourPrimary,
  accentSoft: Color(0xffd9e2ff),
  accentText: _blueHourPrimary,
  onAccent: _blueHourSurface,
  memory: _blueHourPrimaryContainer,
  signal: _blueHourPrimaryContainer,
  signalSoft: Color(0xffd9e2ff),
  player: Color(0xff0a1325),
  playerText: _blueHourSurface,
);

ThemeData _lifeTheme(ThemeData base) {
  final text = base.textTheme.apply(
    fontFamily: 'Noto Sans SC',
    bodyColor: _blueHourInk,
    displayColor: _blueHourInk,
  );
  return base.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    colorScheme: base.colorScheme.copyWith(
      primary: _blueHourPrimary,
      onPrimary: _blueHourSurface,
      primaryContainer: const Color(0xffd9e2ff),
      onPrimaryContainer: _blueHourPrimary,
      secondary: _blueHourPrimaryContainer,
      onSecondary: _blueHourSurface,
      surface: _blueHourSurface,
      onSurface: _blueHourInk,
      surfaceContainerLowest: _blueHourSurface,
      surfaceContainerLow: _blueHourSurface,
      surfaceContainer: _blueHourSunken,
      surfaceContainerHigh: _blueHourRaised,
      surfaceContainerHighest: _blueHourRaised,
      onSurfaceVariant: _blueHourMuted,
      outline: _blueHourLine,
      outlineVariant: _blueHourLine,
    ),
    textTheme: text,
    extensions: const [_lifeTokens],
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: _blueHourInk,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      surfaceTintColor: Colors.transparent,
      iconTheme: const IconThemeData(color: _blueHourInk),
      actionsIconTheme: const IconThemeData(color: _blueHourInk),
    ),
    cardTheme: CardThemeData(
      color: _blueHourRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: _blueHourLine.withValues(alpha: .7)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: _blueHourPrimary,
        foregroundColor: _blueHourSurface,
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: _blueHourPrimary,
      foregroundColor: _blueHourSurface,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      hintStyle: text.bodyMedium?.copyWith(color: _blueHourMuted),
      prefixIconColor: _blueHourMuted,
      suffixIconColor: _blueHourMuted,
      enabledBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _blueHourLine),
      ),
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _blueHourPrimary, width: 1.2),
      ),
    ),
  );
}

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
}

class _LifeScreenState extends State<LifeScreen> {
  late final LifeSources _sources = widget.sources ?? defaultLifeSources();
  late final LifeStore _store = LifeStore.of(
    widget.repository,
    sources: _sources,
  );
  late Future<_LifeContent> _content;
  bool _stepsTrend = false;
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
    final history = await _store.history(endDay: today);
    final latest = history.lastOrNull;
    return _LifeContent(
      today: latest?.day == today
          ? latest!.metrics
          : LifeDailyMetrics(day: today),
      diet: await _store.dietSummary(today),
      readings: sync.readings,
      history: history,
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

  Future<void> _inputPage(_LifeContent content) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => LifeEntryScreen(
          store: _store,
          initial: content.today,
          readings: content.readings,
          onOpenSources: _openSources,
        ),
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: _lifeTheme(baseTheme),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_blueHourTop, _blueHourSurface, _blueHourDusk],
              stops: [0, .48, 1],
            ),
          ),
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: MediaQuery.textScalerOf(context).scale(24) > 31
                  ? 96
                  : 64,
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
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  );
                },
              ),
              actions: [
                FutureBuilder<_LifeContent>(
                  future: _content,
                  builder: (context, snapshot) => IconButton(
                    tooltip: '指标录入',
                    onPressed: snapshot.data == null
                        ? null
                        : () => _inputPage(snapshot.data!),
                    icon: const Icon(Icons.add),
                  ),
                ),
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
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 100),
                    children: [
                      _todayOverview(content),
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Text(
                            '今日指标',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          TextButton(
                            onPressed: _openSources,
                            style: TextButton.styleFrom(
                              foregroundColor: context.tianlai.signal,
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: TianlaiRadii.control,
                                color: context.tianlai.signalSoft,
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                child: Text('手动 / 同步'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      LifeMetricMatrix(
                        today: today,
                        diet: content.diet,
                        history: content.history,
                        readings: content.readings,
                        onEditSteps: () => _editSteps(today),
                        onEditWeight: () => _editWeight(today),
                        onEditPressure: () => _editBloodPressure(today),
                        onAddDiet: _addDiet,
                      ),
                      ?_sourceNotice(content),
                      if (content.conflicts.isNotEmpty)
                        _conflictNotice(content.conflicts.first),
                      if (_revokedMetrics(content).isNotEmpty)
                        _revokedNotice(_revokedMetrics(content)),
                      if (content.diet.hasUnconfirmed)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: () => _openDay(today.day),
                            child: const Text('去确认'),
                          ),
                        ),
                      const SizedBox(height: 24),
                      LifeTrend(
                        days: content.history,
                        endDay: today.day,
                        steps: _stepsTrend,
                        onMetricChanged: (steps) =>
                            setState(() => _stepsTrend = steps),
                      ),
                      const SizedBox(height: 24),
                      const TianlaiSectionHeader(title: '按日'),
                      const SizedBox(height: 10),
                      ..._dayList(content.history),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _conflictNotice(String notice) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 16, color: _blueHourMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            notice,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: _blueHourMuted),
          ),
        ),
      ],
    ),
  );

  Widget _revokedNotice(List<String> metrics) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.link_off, size: 16, color: _blueHourMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${metrics.join('、')}的自动来源已断开，数值保留为手动记录。',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: _blueHourMuted),
          ),
        ),
      ],
    ),
  );

  Widget _todayOverview(_LifeContent content) {
    final steps = content.today.steps?.value;
    final tokens = _lifeTokens;
    final text = _lifeTheme(Theme.of(context)).textTheme;
    final summary = [
      if (steps != null) '步数达成 ${(steps * 100 / lifeStepGoal).round()}%',
      if (!content.diet.isEmpty) '饮食 ${content.diet.counted} 条已计入',
    ];
    final caption = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '今日节律',
          style: text.labelLarge?.copyWith(color: tokens.accentText),
        ),
        if (summary.isNotEmpty)
          Text(summary.join(' · '), style: text.bodyMedium)
        else
          Text(
            content.today.isEmpty
                ? '今天还没有记录'
                : '已记录${[if (content.today.weight != null) '体重', if (content.today.bloodPressure != null) '血压', if (!content.today.hasNumbers) '备注'].join('、')}',
            style: text.bodyMedium,
          ),
      ],
    );
    final entry = FilledButton(
      onPressed: () => _inputPage(content),
      child: const Text('记今日'),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Image.asset(
              'assets/editorial/balance.webp',
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, box) =>
                  box.maxWidth >= 260 &&
                      MediaQuery.textScalerOf(context).scale(16) <= 21
                  ? Row(
                      children: [
                        Expanded(child: caption),
                        const SizedBox(width: 12),
                        entry,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [caption, const SizedBox(height: 8), entry],
                    ),
            ),
          ),
        ],
      ),
    );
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
      label =
          content.readings.any((reading) => reading.message.contains('需要更新'))
          ? 'Health Connect 需要更新'
          : '未安装 Health Connect';
    } else if (failed) {
      label = '自动来源读取失败';
    } else if (content.readings.any((reading) => reading.sample == null)) {
      label = '今天还没有自动数据';
    }
    if (label == null) return null;
    final tokens = _lifeTokens;
    final text = _lifeTheme(Theme.of(context)).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: tokens.surfaceRaised,
        borderRadius: TianlaiRadii.small,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openSources,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: TianlaiRadii.small,
              border: Border.all(color: tokens.line),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                Icon(
                  Icons.monitor_heart_outlined,
                  size: 16,
                  color: tokens.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: text.bodySmall?.copyWith(fontSize: 12.5),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: tokens.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
    return metrics.note.trim().isEmpty ? '身体指标未记录' : '备注：${metrics.note}';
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
