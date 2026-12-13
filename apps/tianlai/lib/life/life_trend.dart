import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'life_editors.dart';
import 'life_models.dart';
import 'life_store.dart';

DateTime lifeHistoryDay(DateTime endDay, int daysAgo) =>
    DateTime(endDay.year, endDay.month, endDay.day - daysAgo);

/// 每个自然日占一个位置。缺测保留 null，已录入的 0 仍参与绘图和统计。
List<double?> lifeMetricSlots(
  List<LifeDaySummary> days,
  DateTime endDay,
  int span,
  double? Function(LifeDailyMetrics) pick,
) {
  final byDay = {for (final day in days) lifeDayKey(day.day): day.metrics};
  return List.generate(span, (slot) {
    final metrics = byDay[lifeDayKey(lifeHistoryDay(endDay, span - 1 - slot))];
    return metrics == null ? null : pick(metrics);
  });
}

extension LifeMetricAppearance on LifeHealthMetric {
  (IconData, Color) get appearance => switch (this) {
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
}

class LifeTrend extends StatelessWidget {
  const LifeTrend({
    super.key,
    required this.days,
    required this.endDay,
    required this.metric,
    required this.slot,
    required this.select,
    required this.edit,
  });

  final List<LifeDaySummary> days;
  final DateTime endDay;
  final LifeHealthMetric metric;
  final int slot;
  final ValueChanged<int> select;
  final VoidCallback edit;
  bool get steps => metric == LifeHealthMetric.steps;
  static const span = 30;

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final t = Theme.of(context).textTheme;
    final (icon, tint) = metric.appearance;
    final values = lifeMetricSlots(days, endDay, span, metric.chartValue);
    final present = values.whereType<double>().toList();
    final name = metric.chartLabel;
    final focus = lifeHistoryDay(endDay, span - 1 - slot);
    final sample = days.where((d) => d.day == focus).firstOrNull?.metrics;
    final value = sample == null ? null : metric.valueLabel(sample);
    final source = sample == null
        ? null
        : metric.readingOf(sample)?.source.label;
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    final stamp = dateLabel(focus);
    final start = lifeHistoryDay(endDay, span - 1);
    String describe(int index) {
      final date = lifeHistoryDay(endDay, span - 1 - index);
      final data = days.where((d) => d.day == date).firstOrNull?.metrics;
      final label = data == null ? null : metric.valueLabel(data);
      return '${dateLabel(date)}，${label == null ? '未记录' : '$label ${metric.unit}'}';
    }

    final previous = slot > 0 && focus.isAfter(DateTime(1900))
        ? () => select(slot - 1)
        : null;
    final next = slot < span - 1 ? () => select(slot + 1) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TianlaiSceneBand(
          asset:
              'assets/visuals/life-${steps
                  ? 'path'
                  : metric == LifeHealthMetric.weight
                  ? 'lake'
                  : 'dusk'}.webp',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: '前一天',
                      onPressed: previous,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Text(
                        stamp,
                        key: const Key('trend-focus-day'),
                        textAlign: TextAlign.center,
                        style: numerals(t.titleMedium!),
                      ),
                    ),
                    IconButton(
                      tooltip: '后一天',
                      onPressed: next,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Icon(icon, size: 22, color: tint),
                    Text.rich(
                      TextSpan(
                        text: value ?? '未记录',
                        children: [
                          if (value != null)
                            TextSpan(
                              text: ' ${metric.unit}',
                              style: t.bodyMedium,
                            ),
                        ],
                      ),
                      key: const Key('trend-focus-value'),
                      style: numerals(
                        t.headlineLarge!,
                      ).copyWith(fontSize: large ? 26 : 36),
                    ),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    if (source != null) Text(source, style: t.bodySmall),
                    TextButton.icon(
                      onPressed: edit,
                      icon: Icon(
                        value == null ? Icons.add_rounded : Icons.edit_outlined,
                        size: 18,
                      ),
                      label: Text('录入${metric.label}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TianlaiRule(),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text('近 30 天$name趋势', style: t.titleMedium),
                  Text('已记录 ${present.length}/$span 天', style: t.bodySmall),
                ],
              ),
              if (present.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text('这 30 天没有$name记录', style: t.bodyMedium),
                ),
              Semantics(
                label:
                    '近 30 天$name面积折线图，已记录 ${present.length} 天，缺测 ${span - present.length} 天',
                value: describe(slot),
                decreasedValue: previous == null ? null : describe(slot - 1),
                increasedValue: next == null ? null : describe(slot + 1),
                onIncrease: next,
                onDecrease: previous,
                child: LayoutBuilder(
                  builder: (context, box) {
                    void track(Offset point) => select(
                      (((point.dx - 4) / (box.maxWidth - 8)) * span)
                          .floor()
                          .clamp(0, span - 1),
                    );
                    return GestureDetector(
                      key: const Key('trend-scale'),
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: (e) => track(e.localPosition),
                      onHorizontalDragStart: (e) => track(e.localPosition),
                      onHorizontalDragUpdate: (e) => track(e.localPosition),
                      child: Column(
                        children: [
                          if (present.isNotEmpty)
                            CustomPaint(
                              key: ValueKey('life-trend-$name'),
                              painter: _SeriesPainter(
                                values: values,
                                tokens: colors,
                                steps: steps,
                                micro: false,
                                tint: tint,
                                focus: slot,
                              ),
                              size: const Size(double.infinity, 116),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              children: [
                                for (int i = 0; i < span; i++)
                                  Expanded(
                                    child: SizedBox(
                                      height: present.isEmpty ? 54 : 30,
                                      child: Align(
                                        alignment: Alignment.center,
                                        child: AnimatedContainer(
                                          duration: tianlaiMotionDuration(
                                            context,
                                            duration: const Duration(
                                              milliseconds: 120,
                                            ),
                                          ),
                                          curve: TianlaiMotion.curve,
                                          width: slot == i ? 3 : 1,
                                          height: slot == i
                                              ? 24
                                              : i % 7 == 0
                                              ? 16
                                              : 8,
                                          color: slot == i
                                              ? tint
                                              : colors.muted.withValues(
                                                  alpha: values[i] == null
                                                      ? .25
                                                      : .70,
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 6,
                children: [
                  Text('${start.month}/${start.day}', style: t.bodySmall),
                  if (!large) Text('左右滑动看读数', style: t.bodySmall),
                  Text('${endDay.month}/${endDay.day}', style: t.bodySmall),
                ],
              ),
              if (large) Center(child: Text('左右滑动看读数', style: t.bodySmall)),
              if (present.isNotEmpty) ...[
                const SizedBox(height: 16),
                _stats(context, present),
              ],
              if (metric == LifeHealthMetric.pulse)
                Text('心率随血压一起记录', style: t.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stats(BuildContext context, List<double> present) {
    final t = Theme.of(context).textTheme;
    final mean = present.reduce((l, r) => l + r) / present.length;
    String format(double value) => steps
        ? lifeStepsDigits(value.round())
        : value.toStringAsFixed(metric == LifeHealthMetric.weight ? 1 : 0);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      runSpacing: 6,
      children: [
        for (final entry in [
          ('最低', present.reduce(math.min)),
          (steps ? '日均' : '均值', mean),
          ('最高', present.reduce(math.max)),
        ])
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(entry.$1, style: t.bodySmall),
              Text(format(entry.$2), style: numerals(t.titleLarge!)),
            ],
          ),
      ],
    );
  }
}

class LifeMetricHistoryScreen extends StatefulWidget {
  const LifeMetricHistoryScreen({
    super.key,
    required this.store,
    required this.day,
    required this.metric,
  });

  final LifeStore store;
  final DateTime day;
  final LifeHealthMetric metric;

  @override
  State<LifeMetricHistoryScreen> createState() =>
      _LifeMetricHistoryScreenState();
}

class _LifeMetricHistoryScreenState extends State<LifeMetricHistoryScreen> {
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _locate(DateTime day) {
    for (int i = 0; i < LifeTrend.span; i++) {
      if (day == lifeHistoryDay(widget.day, i)) {
        _select(LifeTrend.span - 1 - i);
        if (tianlaiReduceMotionOf(context)) {
          _scroll.jumpTo(0);
        } else {
          _scroll.animateTo(
            0,
            duration: TianlaiMotion.standard,
            curve: TianlaiMotion.curve,
          );
        }
        return;
      }
    }
  }

  int slot = LifeTrend.span - 1;
  DateTime get focusedDay =>
      lifeHistoryDay(widget.day, LifeTrend.span - 1 - slot);
  void _select(int next) {
    if (next != slot &&
        !lifeHistoryDay(
          widget.day,
          LifeTrend.span - 1 - next,
        ).isBefore(DateTime(1900))) {
      setState(() => slot = next);
    }
  }

  late Future<List<LifeDaySummary>> _history = _load();

  Future<List<LifeDaySummary>> _load() =>
      widget.store.history(endDay: widget.day);

  void _reload() {
    final history = _load();
    setState(() {
      _history = history;
    });
  }

  Future<void> _edit(BuildContext context, List<LifeDaySummary> history) async {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final initial =
        history.where((d) => d.day == focusedDay).firstOrNull?.metrics ??
        LifeDailyMetrics(day: focusedDay);
    final outcome = await lifeEditHealthMetric(
      context,
      widget.store,
      widget.metric,
      initial,
    );
    if (outcome != null && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.daylight,
    appBar: tianlaiDetailBar(context, '${widget.metric.label}历史'),
    body: SafeArea(
      top: false,
      child: FutureBuilder<List<LifeDaySummary>>(
        future: _history,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadFailure(error: snapshot.error!, onRetry: _reload);
          }
          final history = snapshot.data;
          if (history == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final metric = widget.metric;
          final text = Theme.of(context).textTheme;
          final samples = history.reversed.where(
            (d) => metric.readingOf(d.metrics) != null,
          );
          return ListView(
            controller: _scroll,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              LifeTrend(
                days: history,
                endDay: widget.day,
                metric: metric,
                slot: slot,
                select: _select,
                edit: () => _edit(context, history),
              ),
              if (samples.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                  child: Text('逐日记录', style: text.titleLarge),
                ),
              for (final d in samples)
                Semantics(
                  selected: focusedDay == d.day,
                  button: true,
                  hint: '在趋势中查看这一天',
                  child: InkWell(
                    key: ValueKey('trend-day-${lifeDayKey(d.day)}'),
                    onTap: () => _locate(d.day),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const TianlaiRule(),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      dateLabel(d.day),
                                      style: text.bodyLarge,
                                    ),
                                    Text(
                                      metric.readingOf(d.metrics)!.source.label,
                                      style: text.bodySmall,
                                    ),
                                  ],
                                ),
                                Text(
                                  '${metric.valueLabel(d.metrics)} ${metric.unit}',
                                  style: numerals(text.titleMedium!).copyWith(
                                    color: d.day == focusedDay
                                        ? metric.appearance.$2
                                        : context.tianlai.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class LifeMetricMicrochart extends StatelessWidget {
  const LifeMetricMicrochart({
    super.key,
    required this.metric,
    required this.values,
    this.tint,
  });

  final Color? tint;
  final LifeHealthMetric metric;
  final List<double?> values;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label:
        '近 ${values.length} 天${metric.chartLabel}趋势，'
        '已记录 ${values.whereType<double>().length} 天',
    child: CustomPaint(
      painter: _SeriesPainter(
        values: values,
        tokens: context.tianlai,
        steps: metric == LifeHealthMetric.steps,
        micro: true,
        tint: tint,
      ),
      size: const Size(0, 24),
    ),
  );
}

class _SeriesPainter extends CustomPainter {
  const _SeriesPainter({
    required this.values,
    required this.tokens,
    required this.steps,
    required this.micro,
    this.focus,
    this.tint,
  });

  final List<double?> values;
  final TianlaiThemeTokens tokens;
  final bool steps;
  final bool micro;
  final int? focus;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    final present = values.whereType<double>().toList();
    if (present.isEmpty || size.width < 10 || size.height < 10) return;
    final min = present.reduce(math.min);
    final max = present.reduce(math.max);
    final padding = math.max((max - min) * .12, .3);
    final low = steps ? 0.0 : min - padding;
    final high = steps ? math.max(max, 1.0) : max + padding;
    final plot = (Offset.zero & size).deflate(4);
    final slotWidth = plot.width / values.length;
    double x(int index) => plot.left + (index + .5) * slotWidth;
    double y(double value) =>
        plot.bottom - plot.height * (value - low) / (high - low);
    if (micro && steps) {
      final paint = Paint();
      for (var index = 0; index < values.length; index++) {
        final value = values[index];
        if (value == null) continue;
        final rect = Rect.fromCenter(
          center: Offset(
            x(index),
            (math.min(y(value), plot.bottom - 2) + plot.bottom) / 2,
          ),
          width: math.min(slotWidth * .55, 6),
          height: math.max(plot.bottom - y(value), 2),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3)),
          paint
            ..color = index == values.length - 1
                ? (tint ?? tokens.accent)
                : (tint ?? tokens.muted).withValues(alpha: .58),
        );
      }
      return;
    }

    if (!micro) {
      final grid = Paint()..color = tokens.line;
      for (final fraction in [.25, .65]) {
        final axis = plot.top + plot.height * fraction;
        for (var dash = plot.left; dash < plot.right; dash += 7) {
          canvas.drawLine(
            Offset(dash, axis),
            Offset(math.min(dash + 3, plot.right), axis),
            grid,
          );
        }
      }
    }

    final color = tint ?? (steps ? tokens.signal : tokens.ink);
    final stroke = Paint()
      ..color = color
      ..strokeWidth = micro ? 1.6 : 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final area = Paint()..color = color.withValues(alpha: .1);
    final dot = Paint()..color = color;
    final latest = values.lastIndexWhere((value) => value != null);
    var start = 0;
    while (start < values.length) {
      final value = values[start];
      if (value == null) {
        start++;
        continue;
      }
      var end = start;
      final path = Path()..moveTo(x(start), y(value));
      while (end + 1 < values.length && values[end + 1] != null) {
        end++;
        path.lineTo(x(end), y(values[end]!));
      }
      if (end > start) {
        if (!micro) {
          final fill = Path.from(path)
            ..lineTo(x(end), plot.bottom)
            ..lineTo(x(start), plot.bottom)
            ..close();
          canvas.drawPath(fill, area);
        }
        canvas.drawPath(path, stroke);
      } else if (start != latest || focus != null) {
        canvas.drawCircle(Offset(x(start), y(value)), 2, dot);
      }
      start = end + 1;
    }
    if (focus case final selected?) {
      canvas.drawLine(
        Offset(x(selected), plot.top),
        Offset(x(selected), plot.bottom),
        Paint()
          ..color = color.withValues(alpha: .6)
          ..strokeWidth = 1.2,
      );
      if (values[selected] case final value?) {
        final cursor = Offset(x(selected), y(value));
        canvas.drawCircle(cursor, 5, Paint()..color = tokens.surfaceRaised);
        canvas.drawCircle(cursor, 4, stroke);
      }
      return;
    }
    final lastPoint = Offset(x(latest), y(values[latest]!));
    if (!micro) {
      canvas.drawCircle(lastPoint, 4, Paint()..color = tokens.surfaceRaised);
    }
    canvas.drawCircle(
      lastPoint,
      micro ? 2.5 : 3,
      Paint()..color = tint ?? tokens.accent,
    );
  }

  @override
  bool shouldRepaint(covariant _SeriesPainter oldDelegate) =>
      !listEquals(oldDelegate.values, values) ||
      oldDelegate.tokens != tokens ||
      oldDelegate.focus != focus ||
      oldDelegate.tint != tint ||
      oldDelegate.steps != steps ||
      oldDelegate.micro != micro;
}
