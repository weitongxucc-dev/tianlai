import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_trend.dart';

class LifeMetricMatrix extends StatefulWidget {
  const LifeMetricMatrix({
    super.key,
    required this.day,
    required this.latest,
    required this.history,
    required this.readings,
    required this.onOpen,
  });

  final DateTime day;
  final Map<LifeHealthMetric, LifeDailyMetrics> latest;
  final List<LifeDaySummary> history;
  final List<LifeSourceReading> readings;
  final ValueChanged<LifeHealthMetric> onOpen;

  @override
  State<LifeMetricMatrix> createState() => _LifeMetricMatrixState();
}

class _LifeMetricMatrixState extends State<LifeMetricMatrix> {
  int? _slot;

  @override
  void didUpdateWidget(LifeMetricMatrix oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day) _slot = null;
  }

  void _preview(int? slot) {
    if (slot != _slot) setState(() => _slot = slot);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final slot = _slot;
    final focus = slot == null ? null : lifeHistoryDay(widget.day, 6 - slot);
    final sample = focus == null
        ? null
        : widget.history
              .where((item) => item.day == focus)
              .firstOrNull
              ?.metrics;
    final hasValues = widget.history.any(
      (item) =>
          !item.day.isBefore(lifeHistoryDay(widget.day, 6)) &&
          LifeHealthMetric.values.any(
            (metric) => metric.readingOf(item.metrics) != null,
          ),
    );
    Widget metricView(LifeHealthMetric metric) {
      final reading = focus == null
          ? widget.latest[metric]
          : sample != null && metric.readingOf(sample) != null
          ? sample
          : null;
      return Expanded(
        child: _Reading(
          key: ValueKey('life-metric-${metric.name}'),
          metric: metric,
          selectedDay: widget.day,
          measurement: reading,
          slot: slot,
          sourceState: widget.readings
              .where((r) => r.kind == metric.sourceKind)
              .firstOrNull
              ?.state,
          values: lifeMetricSlots(
            widget.history,
            widget.day,
            7,
            metric.chartValue,
          ),
          preview: hasValues ? _preview : null,
          onTap: () => widget.onOpen(metric),
        ),
      );
    }

    Widget pair(LifeHealthMetric a, LifeHealthMetric b) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          metricView(a),
          VerticalDivider(
            thickness: 1,
            width: 24,
            indent: 10,
            endIndent: 10,
            color: colors.line,
          ),
          metricView(b),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TianlaiRule(),
        pair(LifeHealthMetric.pressure, LifeHealthMetric.pulse),
        const TianlaiRule(),
        pair(LifeHealthMetric.weight, LifeHealthMetric.steps),
        const TianlaiRule(),
        if (hasValues)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              focus == null
                  ? '近七天 · 左右滑动对照同一天'
                  : '${dateLabel(focus)} · 松开回到最新读数',
              key: const Key('life-scrub-date'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: focus == null ? colors.muted : colors.accentText,
              ),
            ),
          ),
      ],
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({
    super.key,
    required this.metric,
    required this.selectedDay,
    required this.measurement,
    required this.sourceState,
    required this.values,
    required this.onTap,
    required this.preview,
    required this.slot,
  });
  final LifeHealthMetric metric;
  final DateTime selectedDay;
  final LifeDailyMetrics? measurement;
  final LifeSourceState? sourceState;
  final List<double?> values;
  final VoidCallback onTap;
  final ValueChanged<int?>? preview;
  final int? slot;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final day = measurement;
    final (icon, tint) = switch (metric) {
      LifeHealthMetric.pressure => (
        Icons.monitor_heart_outlined,
        TianlaiLifeColors.dusk,
      ),
      LifeHealthMetric.pulse => (
        Icons.favorite_border_rounded,
        const Color(0xffa0435e),
      ),
      LifeHealthMetric.weight => (Icons.scale_outlined, TianlaiLifeColors.lake),
      LifeHealthMetric.steps => (
        Icons.directions_walk_rounded,
        TianlaiLifeColors.path,
      ),
    };
    final last = values.lastIndexWhere((value) => value != null);
    final previous = last <= 0
        ? -1
        : values.lastIndexWhere((value) => value != null, last - 1);
    final delta = previous < 0 ? null : values[last]! - values[previous]!;
    final digits = metric == LifeHealthMetric.weight ? 1 : 0;
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    void move(Offset offset) {
      final width = context.size!.width;
      preview?.call((((offset.dx - 4) / (width - 8)) * 7).floor().clamp(0, 6));
    }

    return Semantics(
      button: true,
      hint: '查看${metric.label}历史与补记',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: preview == null
            ? null
            : (d) => move(d.localPosition),
        onHorizontalDragUpdate: preview == null
            ? null
            : (d) => move(d.localPosition),
        onHorizontalDragCancel: () => preview?.call(null),
        onHorizontalDragEnd: (_) => preview?.call(null),
        child: TianlaiSpatialTap(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (!large) ...[
                      Icon(icon, color: tint, size: 19),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        metric.label,
                        style: text.bodyLarge?.copyWith(
                          fontWeight: TianlaiType.emphasis,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.muted,
                    ),
                  ],
                ),
                if (day == null)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: slot != null && last >= 0
                          ? (large ? 19 : 15)
                          : 5,
                    ),
                    child: Text(
                      slot == null ? '待记录' : '未记录',
                      style: text.bodyMedium?.copyWith(color: colors.muted),
                    ),
                  )
                else ...[
                  Wrap(
                    spacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        metric.valueLabel(day)!,
                        style: numerals(text.headlineSmall!).copyWith(
                          fontSize: large ? 19 : 25,
                          height: 1.32,
                          color: colors.ink,
                        ),
                      ),
                      Text(metric.unit, style: text.bodySmall),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      Text(
                        lifeDisplaySource(
                          metric.readingOf(day)!.source,
                          day.day == selectedDay ? sourceState : null,
                        ).label,
                        style: text.bodySmall,
                      ),
                      if (day.day != selectedDay && slot == null)
                        Text(
                          lifeDayLabel(day.day),
                          style: text.bodySmall?.copyWith(
                            color: colors.accentText,
                          ),
                        ),
                    ],
                  ),
                ],
                const Spacer(),
                if (last >= 0) ...[
                  const SizedBox(height: 5),
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: 28,
                        child: LifeMetricMicrochart(
                          key: ValueKey('life-micro-${metric.name}'),
                          metric: metric,
                          values: values,
                          tint: tint,
                        ),
                      ),
                      if (slot != null)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Align(
                                alignment: Alignment((slot! - 3) / 3.5, 0),
                                child: ColoredBox(
                                  color: tint,
                                  child: const SizedBox(width: 1, height: 28),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (delta != null && !large)
                    Text(
                      slot == null
                          ? '${metric == LifeHealthMetric.pressure ? '收缩压' : ''}较上次 ${delta == 0 ? '持平' : '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(digits)}'}'
                          : '${values.whereType<double>().length} 天有记录',
                      style: text.bodySmall?.copyWith(color: tint),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
