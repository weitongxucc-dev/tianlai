import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_trend.dart';

class LifeMetricMatrix extends StatelessWidget {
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
  Widget build(BuildContext context) => Column(
    children: [
      _row(LifeHealthMetric.pressure, LifeHealthMetric.pulse),
      const SizedBox(height: 10),
      _row(LifeHealthMetric.weight, LifeHealthMetric.steps),
    ],
  );

  Widget _row(LifeHealthMetric left, LifeHealthMetric right) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _card(left)),
        const SizedBox(width: 10),
        Expanded(child: _card(right)),
      ],
    ),
  );

  Widget _card(LifeHealthMetric metric) => _MetricCard(
    key: ValueKey('life-metric-${metric.name}'),
    metric: metric,
    selectedDay: day,
    measurement: latest[metric],
    sourceState: readings
        .where((reading) => reading.kind == metric.sourceKind)
        .firstOrNull
        ?.state,
    values: lifeMetricSlots(history, day, 7, metric.chartValue),
    onTap: () => onOpen(metric),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    super.key,
    required this.metric,
    required this.selectedDay,
    required this.measurement,
    required this.sourceState,
    required this.values,
    required this.onTap,
  });

  final LifeHealthMetric metric;
  final DateTime selectedDay;
  final LifeDailyMetrics? measurement;
  final LifeSourceState? sourceState;
  final List<double?> values;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tianlai;
    final day = measurement;
    final secondary = text.bodySmall?.copyWith(color: tokens.muted);
    return Semantics(
      button: true,
      hint: '查看${metric.label}历史与补记',
      child: TianlaiSpatialTap(
        onTap: onTap,
        child: TianlaiGlassCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(metric.label, style: text.titleMedium)),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: tokens.muted,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (day == null)
                Text(
                  '待记录',
                  style: text.bodyMedium?.copyWith(color: tokens.muted),
                )
              else ...[
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      metric.valueLabel(day)!,
                      style: numerals(
                        text.titleMedium!,
                      ).copyWith(fontSize: 20, color: tokens.accentText),
                    ),
                    Text(metric.unit, style: secondary),
                  ],
                ),
                Text(
                  lifeDisplaySource(
                    metric.readingOf(day)!.source,
                    day.day == selectedDay ? sourceState : null,
                  ).label,
                  style: secondary,
                ),
                if (day.day != selectedDay)
                  Text(
                    lifeDayLabel(day.day),
                    style: numerals(text.bodySmall!).copyWith(
                      color: tokens.muted,
                      fontFamilyFallback: const ['Noto Sans SC'],
                    ),
                  ),
              ],
              const Spacer(),
              const SizedBox(height: 4),
              if (values.any((value) => value != null))
                LifeMetricMicrochart(
                  key: ValueKey('life-micro-${metric.name}'),
                  metric: metric,
                  values: values,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
