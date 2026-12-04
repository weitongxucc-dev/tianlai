import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_trend.dart';

/// 设计稿的步数进度参考值。
const lifeStepGoal = 10000;

class LifeMetricMatrix extends StatelessWidget {
  const LifeMetricMatrix({
    super.key,
    required this.today,
    required this.diet,
    required this.history,
    required this.readings,
    required this.onEditSteps,
    required this.onEditWeight,
    required this.onEditPressure,
    required this.onAddDiet,
  });

  final LifeDailyMetrics today;
  final LifeDietSummary diet;
  final List<LifeDaySummary> history;
  final List<LifeSourceReading> readings;
  final VoidCallback onEditSteps;
  final VoidCallback onEditWeight;
  final VoidCallback onEditPressure;
  final VoidCallback onAddDiet;

  String? _detail<T extends Object>(
    LifeMetricReading<T>? reading,
    LifeMetricKind kind, {
    bool historical = false,
  }) {
    if (reading == null) return null;
    final state = historical
        ? null
        : readings.where((entry) => entry.kind == kind).firstOrNull?.state;
    final source = lifeDisplaySource(reading.source, state).label;
    final timestamp = lifeTimeLabel(reading.updatedAt, now: today.day);
    return historical ? '$source · 录入于$timestamp' : '$source · $timestamp';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tianlai;
    final steps = today.steps;
    final weight = today.weight;
    final weights = lifeMetricSlots(
      history,
      today.day,
      8,
      (day) => day.weight?.value,
    );
    final weekAgo = weights.first;
    final change = weight == null || weekAgo == null
        ? null
        : ((weight.value - weekAgo) * 10).round() / 10;
    final yesterday = lifeHistoryDay(today.day, 1);
    final yesterdayPressure = history
        .where((day) => day.day == yesterday)
        .firstOrNull
        ?.metrics
        .bloodPressure;
    final pressure = today.bloodPressure ?? yesterdayPressure;
    final latestMeal = diet.latest;
    final stepsCard = _MetricCard(
      key: const ValueKey('life-metric-steps'),
      title: '步数',
      headerDetail: _StepRing(steps: steps?.value),
      onTap: onEditSteps,
      children: [
        _MetricValue(
          value: steps == null ? null : lifeStepsDigits(steps.value),
          unit: '步',
        ),
        Text('目标 ${lifeStepsLabel(lifeStepGoal)}', style: text.bodySmall),
        ?_detailWidget(context, _detail(steps, LifeMetricKind.steps)),
        LifeMetricMicrochart(
          key: const ValueKey('life-micro-steps'),
          values: lifeMetricSlots(
            history,
            today.day,
            7,
            (day) => day.steps?.value.toDouble(),
          ),
          steps: true,
        ),
        _EditLabel(hasValue: steps != null),
      ],
    );
    final weightCard = _MetricCard(
      key: const ValueKey('life-metric-weight'),
      title: '体重',
      headerDetail: change == null
          ? null
          : Semantics(
              label:
                  '较七天前 ${change > 0
                      ? '增加'
                      : change < 0
                      ? '减少'
                      : '持平'}'
                  '${change == 0 ? '' : ' ${change.abs().toStringAsFixed(1)} 千克'}',
              excludeSemantics: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.signalSoft,
                  borderRadius: TianlaiRadii.small,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    '${change > 0 ? '+' : ''}${change.toStringAsFixed(1)} kg',
                    style: numerals(
                      text.bodySmall!,
                    ).copyWith(color: tokens.signal),
                  ),
                ),
              ),
            ),
      onTap: onEditWeight,
      children: [
        _MetricValue(value: weight?.value.toStringAsFixed(1), unit: 'kg'),
        if (change != null) Text('较 7 天前', style: text.bodySmall),
        ?_detailWidget(context, _detail(weight, LifeMetricKind.weight)),
        LifeMetricMicrochart(
          key: const ValueKey('life-micro-weight'),
          values: weights.sublist(1),
          steps: false,
        ),
        _EditLabel(hasValue: weight != null),
      ],
    );
    final pressureCard = _MetricCard(
      key: const ValueKey('life-metric-pressure'),
      title: '血压',
      headerDetail: today.bloodPressure == null && pressure != null
          ? Text(
              '今日待录入',
              style: text.bodySmall?.copyWith(color: tokens.accentText),
            )
          : null,
      onTap: onEditPressure,
      children: [
        _MetricValue(value: pressure?.value.valueLabel, unit: 'mmHg'),
        if (today.bloodPressure == null && pressure != null)
          Text('昨日记录', style: text.bodySmall),
        ?_detailWidget(
          context,
          _detail(
            pressure,
            LifeMetricKind.bloodPressure,
            historical: today.bloodPressure == null,
          ),
        ),
        if (pressure != null) ...[
          _PressureCoverage(today: today.day, history: history),
          Text('近 3 天记录', style: text.bodySmall),
        ],
        _EditLabel(hasValue: today.bloodPressure != null),
      ],
    );
    final dietCard = _MetricCard(
      key: const ValueKey('life-metric-diet'),
      title: '饮食',
      onTap: onAddDiet,
      children: [
        if (latestMeal != null) ...[
          Text(latestMeal.label, style: text.titleMedium),
          Text(latestMeal.detailLabel, style: text.bodySmall),
          Text(
            lifeTimeLabel(latestMeal.eatenAt, now: today.day),
            style: numerals(text.bodySmall!),
          ),
          if (latestMeal.media case final media?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ClipRRect(
                borderRadius: TianlaiRadii.small,
                child: Image.file(
                  File(media.path),
                  width: 52,
                  height: 52,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) =>
                      Text('照片读取失败', style: text.bodySmall),
                ),
              ),
            ),
        ] else
          Text('今天还没有饮食记录', style: text.bodySmall),
        if (!diet.isEmpty)
          Text(
            [
              '${diet.counted} 条已计入',
              if (diet.pending > 0) '${diet.pending} 条待确认',
              if (diet.unrecognized > 0) '${diet.unrecognized} 条未识别',
            ].join(' · '),
            style: text.bodySmall,
          ),
        Text('记录一餐', style: text.bodySmall?.copyWith(color: tokens.accentText)),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final twoColumns =
            box.maxWidth >= 300 &&
            MediaQuery.textScalerOf(context).scale(16) <= 21;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (twoColumns) ...[
              _metricPair(stepsCard, weightCard),
              const SizedBox(height: 16),
              _metricPair(pressureCard, dietCard),
            ] else
              for (final (index, card) in [
                stepsCard,
                weightCard,
                pressureCard,
                dietCard,
              ].indexed) ...[if (index > 0) const SizedBox(height: 12), card],
          ],
        );
      },
    );
  }

  Widget? _detailWidget(BuildContext context, String? detail) => detail == null
      ? null
      : Text(detail, style: Theme.of(context).textTheme.bodySmall);

  Widget _metricPair(Widget left, Widget right) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: left),
        const SizedBox(width: 16),
        Expanded(child: right),
      ],
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    super.key,
    required this.title,
    required this.children,
    required this.onTap,
    this.headerDetail,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onTap;
  final Widget? headerDetail;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: context.tianlai.muted,
                  ),
                ),
                ?headerDetail,
              ],
            ),
            const SizedBox(height: 6),
            for (final (index, child) in children.indexed) ...[
              if (index > 0) const SizedBox(height: 2),
              child,
            ],
            const SizedBox(height: 12),
            TianlaiRule(),
          ],
        ),
      ),
  );
}

class _MetricValue extends StatelessWidget {
  const _MetricValue({required this.value, required this.unit});

  final String? value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          value ?? '—',
          semanticsLabel: value == null ? '今天未记录' : null,
          style: numerals(text.titleLarge!).copyWith(height: 1.2),
        ),
        if (value != null) Text(unit, style: text.bodySmall),
      ],
    );
  }
}

class _EditLabel extends StatelessWidget {
  const _EditLabel({required this.hasValue});
  final bool hasValue;

  @override
  Widget build(BuildContext context) => Text(
    hasValue ? '修改' : '录入',
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: context.tianlai.accentText),
  );
}

class _StepRing extends StatelessWidget {
  const _StepRing({required this.steps});
  final int? steps;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final fraction = steps == null ? null : steps! / lifeStepGoal;
    return Semantics(
      image: true,
      label: '步数目标进度',
      value: fraction == null ? '今天未记录' : '${(fraction * 100).round()}%',
      child: CustomPaint(
        key: const ValueKey('life-step-ring'),
        painter: _StepRingPainter(
          progress: fraction?.clamp(0.0, 1.0),
          track: tokens.surfaceSunken,
          fill: tokens.accent,
        ),
        size: const Size.square(32),
      ),
    );
  }
}

class _StepRingPainter extends CustomPainter {
  const _StepRingPainter({
    required this.progress,
    required this.track,
    required this.fill,
  });
  final double? progress;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = track;
    final center = size.center(Offset.zero);
    const radius = 12.5;
    canvas.drawCircle(center, radius, paint);
    if ((progress ?? 0) > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * progress!,
        false,
        paint
          ..color = fill
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StepRingPainter oldDelegate) =>
      progress != oldDelegate.progress ||
      track != oldDelegate.track ||
      fill != oldDelegate.fill;
}

/// 三格依次表示前天、昨天、今天是否有记录。
class _PressureCoverage extends StatelessWidget {
  const _PressureCoverage({required this.today, required this.history});
  final DateTime today;
  final List<LifeDaySummary> history;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final available = {
      for (final entry in history)
        if (entry.metrics.bloodPressure != null) entry.day,
    };
    final recorded = [
      for (final offset in [2, 1, 0])
        available.contains(lifeHistoryDay(today, offset)),
    ];
    return Semantics(
      label: '近 3 天血压记录，已记录 ${recorded.where((value) => value).length} 天',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ClipRRect(
          borderRadius: TianlaiRadii.control,
          child: Row(
            children: [
              for (final (index, value) in recorded.indexed) ...[
                if (index > 0) const SizedBox(width: 2),
                Expanded(
                  child: ColoredBox(
                    color: value ? tokens.signal : tokens.surfaceSunken,
                    child: const SizedBox(height: 6),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
