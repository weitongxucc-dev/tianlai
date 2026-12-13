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

class LifeTrend extends StatelessWidget {
  const LifeTrend({
    super.key,
    required this.days,
    required this.endDay,
    required this.metric,
  });

  final List<LifeDaySummary> days;
  final DateTime endDay;
  final LifeHealthMetric metric;
  bool get steps => metric == LifeHealthMetric.steps;
  static const _span = 30;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final values = lifeMetricSlots(days, endDay, _span, metric.chartValue);
    final present = values.whereType<double>().toList();
    final name = metric.chartLabel;
    return TianlaiGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('近 30 天$name趋势', style: text.titleMedium),
          const SizedBox(height: 12),
          if (present.isEmpty) ...[
            Text('还没有可画的趋势', style: text.titleMedium),
            const SizedBox(height: 4),
            Text('这 30 天没有$name记录', style: text.bodySmall),
          ] else ...[
            _stats(context, present, values.last),
            const SizedBox(height: 12),
            Semantics(
              image: true,
              label:
                  '近 30 天$name面积折线图，已记录 ${present.length} 天，'
                  '缺测 ${_span - present.length} 天',
              child: CustomPaint(
                key: ValueKey('life-trend-$name'),
                painter: _SeriesPainter(
                  values: values,
                  tokens: tokens,
                  steps: steps,
                  micro: false,
                ),
                size: const Size(double.infinity, 112),
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  _date(lifeHistoryDay(endDay, _span - 1)),
                  style: text.bodySmall,
                ),
                Text('已记录 ${present.length}/$_span 天', style: text.bodySmall),
                Text(_date(endDay), style: text.bodySmall),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _date(DateTime day) => '${day.month}/${day.day}';

  Widget _stats(BuildContext context, List<double> present, double? today) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final mean = present.reduce((left, right) => left + right) / present.length;
    final entries = steps
        ? [('日均', mean), ('最高', present.reduce(math.max)), ('今日', today)]
        : [
            ('最低', present.reduce(math.min)),
            ('均值', mean),
            ('最新', present.last),
          ];
    String format(double? value) => value == null
        ? '—'
        : steps
        ? lifeStepsDigits(value.round())
        : metric == LifeHealthMetric.weight
        ? value.toStringAsFixed(1)
        : value.round().toString();
    return LayoutBuilder(
      builder: (context, box) {
        final stacked =
            box.maxWidth < 235 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        final stats = [
          for (var index = 0; index < entries.length; index++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Column(
                children: [
                  Text(entries[index].$1, style: text.bodySmall),
                  Text(
                    format(entries[index].$2),
                    textAlign: TextAlign.center,
                    style: numerals(text.bodyMedium!).copyWith(
                      color: index == 2 && entries[index].$2 != null
                          ? tokens.accentText
                          : tokens.ink,
                    ),
                  ),
                ],
              ),
            ),
        ];
        return DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.surfaceSunken,
            borderRadius: TianlaiRadii.small,
          ),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: stats,
                )
              : Row(
                  children: [for (final stat in stats) Expanded(child: stat)],
                ),
        );
      },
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
    final latest = history.lastOrNull?.metrics;
    final initial = latest?.day == widget.day
        ? latest!
        : LifeDailyMetrics(day: widget.day);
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
    appBar: AppBar(title: Text('${widget.metric.label}历史')),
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
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => _edit(context, history),
                  icon: const Icon(Icons.add),
                  label: Text('录入${metric.label}'),
                ),
              ),
              LifeTrend(days: history, endDay: widget.day, metric: metric),
              const SizedBox(height: 16),
              for (final day in history.reversed)
                if (metric.readingOf(day.metrics) case final reading?)
                  ListTile(
                    title: Text(
                      '${metric.valueLabel(day.metrics)} ${metric.unit}',
                      style: numerals(
                        text.titleMedium!,
                      ).copyWith(fontFamilyFallback: const ['Noto Sans SC']),
                    ),
                    subtitle: Text(
                      '${dateLabel(day.day)} · ${reading.source.label}',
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
    this.tint,
  });

  final List<double?> values;
  final TianlaiThemeTokens tokens;
  final bool steps;
  final bool micro;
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
    final area = Paint()..color = steps ? tokens.signalSoft : tokens.accentSoft;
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
      } else if (start != latest) {
        canvas.drawCircle(Offset(x(start), y(value)), 2, dot);
      }
      start = end + 1;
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
      oldDelegate.tint != tint ||
      oldDelegate.steps != steps ||
      oldDelegate.micro != micro;
}
