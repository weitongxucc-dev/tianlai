import 'dart:async';

import 'package:flutter/material.dart';

import '../album/album_screen.dart';
import '../records/record_repository.dart';
import '../records/record_editor.dart';
import '../records/records_screen.dart';
import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_day_screen.dart';
import 'life_editors.dart';
import 'life_entry_screen.dart';
import 'life_health_rationale_screen.dart';
import 'life_metric_matrix.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_sources_screen.dart';
import 'life_store.dart';
import 'life_timeline.dart';
import 'life_trend.dart';

class LifeScreen extends StatefulWidget {
  const LifeScreen({
    super.key,
    required this.repository,
    this.sources,
    this.now,
  });
  final DateTime Function()? now;

  final RecordRepository repository;
  final LifeSources? sources;

  @override
  State<LifeScreen> createState() => _LifeScreenState();
}

class _LifeContent {
  const _LifeContent({
    required this.metrics,
    required this.latest,
    required this.diet,
    required this.records,
    required this.history,
    required this.readings,
    required this.notices,
  });

  final LifeDailyMetrics metrics;
  final Map<LifeHealthMetric, LifeDailyMetrics> latest;
  final List<LifeDietEntry> diet;
  final List<LifeTimelineRecord> records;
  final List<LifeDaySummary> history;
  final List<LifeSourceReading> readings;
  final List<String> notices;
}

enum _LifeAction { filter, journal, sources, day, album }

class _LifeScreenState extends State<LifeScreen> with WidgetsBindingObserver {
  late final LifeSources _sources = widget.sources ?? defaultLifeSources();
  late final LifeStore _store = LifeStore.of(
    widget.repository,
    sources: _sources,
  );
  final _confirmingDiet = <String>{};
  DateTime? _selectedDay;
  bool _journalOnly = false;
  late Future<_LifeContent> _content;
  final _rationale = HealthRationaleRequests();
  StreamSubscription<void>? _rationaleSubscription;

  late final Timer _clock;
  DateTime get _now => (widget.now ?? DateTime.now)();
  late DateTime _today = lifeDay(_now);
  DateTime get _day => _selectedDay ?? _today;
  void _checkDay() {
    final day = lifeDay(_now);
    if (_today == day) return;
    _today = day;
    if (_selectedDay == null) {
      _refresh();
    } else {
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkDay();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _checkDay());
    _content = _load(_day);
    widget.repository.addListener(_refresh);
    _rationaleSubscription = _rationale.requests.listen(
      (_) => _openRationale(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await _rationale.takePending() && mounted) _openRationale();
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.removeListener(_refresh);
    _rationaleSubscription?.cancel();
    _rationale.dispose();
    super.dispose();
  }

  Future<_LifeContent> _load(DateTime day) async {
    final sync = day == lifeDay(_now) ? await _store.syncAutomatic(day) : null;
    final (history, diet, records) = await (
      _store.history(endDay: day),
      _store.dietFor(day),
      loadLifeTimelineRecords(widget.repository, day),
    ).wait;
    final last = history.lastOrNull;
    final metrics = last?.day == day
        ? last!.metrics
        : LifeDailyMetrics(day: day);
    final latest = await Future.wait([
      for (final metric in LifeHealthMetric.values)
        _latestMetric(metric, history, day),
    ]);
    return _LifeContent(
      metrics: metrics,
      latest: {
        for (final (metric, measurement) in latest) metric: ?measurement,
      },
      history: history,
      diet: diet,
      records: records,
      readings: sync?.readings ?? const [],
      notices: sync?.notices ?? const [],
    );
  }

  Future<(LifeHealthMetric, LifeDailyMetrics?)> _latestMetric(
    LifeHealthMetric metric,
    List<LifeDaySummary> history,
    DateTime day,
  ) async {
    for (final summary in history.reversed) {
      if (metric.readingOf(summary.metrics) != null) {
        return (metric, summary.metrics);
      }
    }
    return (metric, await _store.latestHealthMetric(metric, endDay: day));
  }

  void _refresh() {
    final content = _load(_day);
    setState(() {
      _content = content;
    });
  }

  Future<void> _refreshAwait() async {
    _refresh();
    // The FutureBuilder displays the error and retry action for this refresh.
    await _content.then<void>((_) {}, onError: (Object _) {});
  }

  Future<void> _openRationale() => _open(
    LifeHealthRationaleScreen(repository: widget.repository, sources: _sources),
  );

  Future<void> _openSources() => _open(
    LifeSourcesScreen(repository: widget.repository, sources: _sources),
  );

  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    if (mounted) _refresh();
  }

  Future<void> _openCalendar(BuildContext context, DateTime day) async {
    final today = lifeDay(_now);
    final selected = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(1900),
      lastDate: today,
      helpText: '选择生活日期',
    );
    if (!mounted || selected == null || selected == day) return;
    _selectDay(selected);
  }

  void _selectDay(DateTime selected) {
    if (selected == _day || selected.isAfter(_today)) return;
    setState(() {
      _selectedDay = selected == _today ? null : selected;
      _content = _load(selected);
    });
  }

  Future<void> _inputPage(_LifeContent content) async {
    if (content.metrics.day != lifeDay(_now)) {
      await _openDay(content.metrics.day);
      return;
    }
    await _open(
      LifeEntryScreen(
        store: _store,
        initial: content.metrics,
        readings: content.readings,
        onOpenSources: _openSources,
      ),
    );
  }

  Future<void> _openDay(DateTime day) =>
      _open(LifeDayScreen(repository: widget.repository, day: day));

  Future<void> _addDiet(BuildContext context, DateTime day) async {
    final now = _now;
    final eatenAt = day == lifeDay(now)
        ? now
        : DateTime(day.year, day.month, day.day, now.hour, now.minute);
    final entry = await lifeAddDiet(context, _store, eatenAt: eatenAt);
    if (entry != null && mounted) _refresh();
  }

  Future<void> _editDiet(BuildContext context, LifeDietEntry entry) async {
    final updated = await lifeEditDiet(context, _store, entry);
    if (updated != null && mounted) _refresh();
  }

  Future<void> _confirmDiet(BuildContext context, LifeDietEntry entry) async {
    if (!_confirmingDiet.add(entry.id)) return;
    setState(() {});
    try {
      await _store.confirmDiet(entry.id);
      if (mounted) await _refreshAwait();
    } catch (error) {
      if (context.mounted) showFailure(context, error);
    } finally {
      _confirmingDiet.remove(entry.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_LifeContent>(
    future: _content,
    builder: (context, snapshot) {
      final day = _day;
      final data = snapshot.data;
      final content = data?.metrics.day == day ? data : null;
      return TianlaiSpaceScaffold(
        appBar: tianlaiSectionBar(
          context,
          '生活',
          actions: [
            IconButton(
              tooltip: '日历',
              onPressed: () => _openCalendar(context, day),
              icon: const Icon(Icons.calendar_today_outlined),
            ),
            IconButton(
              tooltip: '指标录入',
              onPressed: content == null ? null : () => _inputPage(content),
              icon: const Icon(Icons.add),
            ),
            PopupMenuButton<_LifeAction>(
              tooltip: '生活选项',
              onSelected: (action) {
                switch (action) {
                  case _LifeAction.filter:
                    setState(() => _journalOnly = !_journalOnly);
                  case _LifeAction.journal:
                    _open(RecordsScreen(repository: widget.repository));
                  case _LifeAction.sources:
                    _openSources();
                  case _LifeAction.day:
                    _openDay(day);
                  case _LifeAction.album:
                    _open(AlbumScreen(repository: widget.repository));
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: _LifeAction.filter,
                  checked: _journalOnly,
                  child: const Text('仅看手札'),
                ),
                const PopupMenuItem(
                  value: _LifeAction.journal,
                  child: Text('全部手札'),
                ),
                const PopupMenuItem(
                  value: _LifeAction.sources,
                  child: Text('健康数据'),
                ),
                const PopupMenuItem(
                  value: _LifeAction.day,
                  child: Text('当天详情'),
                ),
                const PopupMenuItem(
                  value: _LifeAction.album,
                  child: Text('小桐相册'),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: RefreshIndicator(
            onRefresh: _refreshAwait,
            child: CustomScrollView(
              key: const PageStorageKey('life-timeline-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Color(0x55ffffff),
                                Color(0x24ffffff),
                                Colors.transparent,
                              ],
                              stops: [0, .36, .68, 1],
                            ).createShader(bounds),
                            blendMode: BlendMode.dstIn,
                            child: Image.asset(
                              'assets/visuals/life-lake.webp',
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                      ),
                      _LifeDates(
                        day: day,
                        today: _today,
                        onSelect: _selectDay,
                        onCalendar: () => _openCalendar(context, day),
                      ),
                    ],
                  ),
                ),
                if (snapshot.hasError)
                  SliverToBoxAdapter(
                    child: LoadFailure(
                      error: snapshot.error!,
                      onRetry: _refresh,
                    ),
                  )
                else if (content == null)
                  const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  ..._contentSlivers(context, content),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
      );
    },
  );

  List<Widget> _contentSlivers(BuildContext context, _LifeContent content) {
    final day = content.metrics.day;
    final text = Theme.of(context).textTheme;
    final notice = _sourceNotice(content);
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_journalOnly) ...[
                LifeMetricMatrix(
                  day: day,
                  latest: content.latest,
                  history: content.history,
                  readings: content.readings,
                  onOpen: (metric) => _open(
                    LifeMetricHistoryScreen(
                      store: _store,
                      day: day,
                      metric: metric,
                    ),
                  ),
                ),
                if (notice != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: _openSources,
                      child: Text(notice),
                    ),
                  ),
                const SizedBox(height: 4),
              ],
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(_journalOnly ? '当天手札' : '时间轴', style: text.titleLarge),
                  if (_journalOnly)
                    TextButton(
                      onPressed: () => setState(() => _journalOnly = false),
                      child: const Text('显示全部'),
                    )
                  else
                    TextButton.icon(
                      onPressed: () => _addDiet(context, day),
                      icon: const Icon(Icons.restaurant_outlined, size: 18),
                      label: const Text('记录一餐'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        sliver: LifeTimeline(
          repository: widget.repository,
          metrics: _journalOnly ? LifeDailyMetrics(day: day) : content.metrics,
          readings: content.readings,
          diet: _journalOnly ? const [] : content.diet,
          records: content.records,
          confirmingDiet: _confirmingDiet,
          onConfirmDiet: (entry) => _confirmDiet(context, entry),
          onEditDiet: (entry) => _editDiet(context, entry),
          onOpenDay: () => _openDay(day),
          journalOnly: _journalOnly,
          today: day == lifeDay(_now),
          onInput: () => _inputPage(content),
          onJournal: day == lifeDay(_now)
              ? () async {
                  await openRecordEditor(context, widget.repository);
                  if (mounted) _refresh();
                }
              : () => _openCalendar(context, day),
        ),
      ),
    ];
  }

  String? _sourceNotice(_LifeContent content) {
    final revoked = [
      for (final reading in content.readings)
        if (!reading.state.isConnected &&
            LifeHealthMetric.values.any(
              (metric) =>
                  metric.sourceKind == reading.kind &&
                  (metric.readingOf(content.metrics)?.source.isAutomatic ??
                      false),
            ))
          reading.kind.label,
    ];
    if (revoked.isNotEmpty) return '${revoked.join('、')}的自动来源已断开';
    if (content.notices case [final first, ...]) return first;
    if (content.metrics.weight != null &&
        content.metrics.steps != null &&
        content.metrics.bloodPressure != null) {
      return null;
    }
    final readings = content.readings;
    if (readings.any((reading) => reading.state == LifeSourceState.denied)) {
      return '健康数据未授权';
    }
    if (readings.any(
      (reading) => reading.state == LifeSourceState.notConnected,
    )) {
      return readings.any((reading) => reading.message.contains('需要更新'))
          ? '更新后可读取健康数据'
          : '尚未连接健康数据';
    }
    if (readings.any((reading) => reading.state == LifeSourceState.failed)) {
      return '自动来源读取失败';
    }
    if (readings.any((reading) => reading.sample == null)) return '今天还没有自动数据';
    return null;
  }
}

class _LifeDates extends StatelessWidget {
  const _LifeDates({
    required this.day,
    required this.today,
    required this.onSelect,
    required this.onCalendar,
  });
  final DateTime day, today;
  final ValueChanged<DateTime> onSelect;
  final VoidCallback onCalendar;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final recent = !day.isBefore(DateUtils.addDaysToDate(today, -6));
    final last = recent ? today : DateUtils.addDaysToDate(day, 3);
    final large = MediaQuery.textScalerOf(context).scale(14) > 20;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onCalendar,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${dateLabel(day)} · ${lifeWeekdayLabel(day)}',
                        style: text.titleMedium,
                      ),
                    ),
                  ),
                ),
              ),
              if (day != today)
                TextButton(
                  onPressed: () => onSelect(today),
                  child: const Text('回到今天'),
                ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            final count = large || width < 336 ? 5 : 7;
            final desiredEnd = count == 7
                ? last
                : day.isAfter(DateUtils.addDaysToDate(today, -3))
                ? today
                : DateUtils.addDaysToDate(day, 2);
            final earliestEnd = DateTime(1900, 1, count);
            final end = desiredEnd.isBefore(earliestEnd)
                ? earliestEnd
                : desiredEnd;
            final inset = ((width - count * 48) / 2).clamp(0.0, 14.0);
            return Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, 10),
              child: Row(
                children: [
                  for (int index = 0; index < count; index++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final date = DateUtils.addDaysToDate(
                            end,
                            index - count + 1,
                          );
                          final selected = day == date;
                          final tint = selected
                              ? colors.accentText
                              : colors.muted;
                          return Semantics(
                            label:
                                '${dateLabel(date)} ${lifeWeekdayLabel(date)}',
                            selected: selected,
                            button: true,
                            child: InkWell(
                              key: ValueKey('life-date-${lifeDayKey(date)}'),
                              onTap: () => onSelect(date),
                              child: ExcludeSemantics(
                                child: Column(
                                  children: [
                                    Text(
                                      date == today
                                          ? '今'
                                          : lifeWeekdayLabel(date).substring(1),
                                      style: text.bodySmall?.copyWith(
                                        color: tint,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    AnimatedContainer(
                                      duration: tianlaiMotionDuration(context),
                                      width: large ? 48 : 36,
                                      height: large ? 48 : 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: selected
                                            ? colors.accentText
                                            : Colors.transparent,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          '${date.day}',
                                          style: numerals(text.titleMedium!)
                                              .copyWith(
                                                color: selected
                                                    ? colors.onAccent
                                                    : colors.ink,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
