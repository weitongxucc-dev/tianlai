import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'life_models.dart';

/// 近 30 天趋势：体重折线、步数柱状。
///
/// 只用 Flutter 自带的 CustomPainter，不引入图表依赖；缺数据的日期留空，
/// 折线在空档处断开，避免把「没记录」画成连续下降。
class LifeTrend extends StatelessWidget {
  const LifeTrend({
    super.key,
    required this.days,
    required this.endDay,
    this.span = 30,
  });

  /// 稀疏数据，按日期升序。
  final List<LifeDaySummary> days;
  final DateTime endDay;
  final int span;

  @override
  Widget build(BuildContext context) {
    final weights = _slots((metrics) => metrics.weight?.value);
    final steps = _slots((metrics) => metrics.steps?.value.toDouble());
    final hasWeight = weights.any((value) => value != null);
    final hasSteps = steps.any((value) => value != null);
    if (!hasWeight && !hasSteps) {
      return TianlaiSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('还没有可画的趋势', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              '录入两天以上的体重或步数后，这里会出现近 $span 天的变化。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }
    final tokens = Theme.of(context).extension<TianlaiThemeTokens>();
    final scheme = Theme.of(context).colorScheme;
    final line = tokens?.signal ?? scheme.primary;
    final grid = tokens?.line ?? scheme.outlineVariant;
    final label = tokens?.muted ?? scheme.onSurfaceVariant;
    final labelStyle =
        Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    final startDay = _dayAt(0);
    return Column(
      children: [
        if (hasWeight)
          _ChartBlock(
            title: '体重',
            caption: _weightCaption(weights),
            semantics: '近 $span 天体重折线图',
            child: CustomPaint(
              painter: _TrendPainter(
                values: weights,
                bars: false,
                line: line,
                grid: grid,
                labelColor: label,
                labelStyle: labelStyle,
                startDay: startDay,
                span: span,
                format: (value) => value.toStringAsFixed(1),
              ),
              size: const Size(double.infinity, 132),
            ),
          ),
        if (hasWeight && hasSteps) const SizedBox(height: 14),
        if (hasSteps)
          _ChartBlock(
            title: '步数',
            caption: _stepsCaption(steps),
            semantics: '近 $span 天步数柱状图',
            child: CustomPaint(
              painter: _TrendPainter(
                values: steps,
                bars: true,
                line: line,
                grid: grid,
                labelColor: label,
                labelStyle: labelStyle,
                startDay: startDay,
                span: span,
                format: (value) => value >= 10000
                    ? '${(value / 1000).round()}k'
                    : value.round().toString(),
              ),
              size: const Size(double.infinity, 132),
            ),
          ),
      ],
    );
  }

  String _weightCaption(List<double?> values) {
    final present = values.whereType<double>().toList();
    if (present.isEmpty) return '暂无数据';
    final low = present.reduce(math.min);
    final high = present.reduce(math.max);
    final change = present.last - present.first;
    final sign = change > 0
        ? '+'
        : change < 0
        ? '-'
        : '';
    return '最低 ${low.toStringAsFixed(1)} kg · 最高 ${high.toStringAsFixed(1)} kg · '
        '首末变化 $sign${change.abs().toStringAsFixed(1)} kg';
  }

  String _stepsCaption(List<double?> values) {
    final present = values.whereType<double>().toList();
    if (present.isEmpty) return '暂无数据';
    final low = present.reduce(math.min).round();
    final high = present.reduce(math.max).round();
    final change = present.last - present.first;
    final sign = change > 0
        ? '+'
        : change < 0
        ? '-'
        : '';
    return '最低 ${lifeStepsLabel(low)} · 最高 ${lifeStepsLabel(high)} · '
        '首末变化 $sign${lifeStepsLabel(change.abs().round())}';
  }

  DateTime _dayAt(int slot) =>
      DateTime(endDay.year, endDay.month, endDay.day - (span - 1) + slot);

  List<double?> _slots(double? Function(LifeDailyMetrics metrics) pick) {
    final byDay = <int, double?>{};
    for (final summary in days) {
      byDay[lifeDayKey(summary.day)] = pick(summary.metrics);
    }
    return [
      for (var slot = 0; slot < span; slot++) byDay[lifeDayKey(_dayAt(slot))],
    ];
  }
}

class _ChartBlock extends StatelessWidget {
  const _ChartBlock({
    required this.title,
    required this.caption,
    required this.semantics,
    required this.child,
  });

  final String title;
  final String caption;
  final String semantics;
  final Widget child;

  @override
  Widget build(BuildContext context) => TianlaiSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text('近 30 天', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 4),
        Text(caption, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 10),
        Semantics(label: semantics, child: child),
      ],
    ),
  );
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.values,
    required this.bars,
    required this.line,
    required this.grid,
    required this.labelColor,
    required this.labelStyle,
    required this.startDay,
    required this.span,
    required this.format,
  });

  final List<double?> values;
  final bool bars;
  final Color line;
  final Color grid;
  final Color labelColor;
  final TextStyle labelStyle;
  final DateTime startDay;
  final int span;
  final String Function(double value) format;

  static const _leftGutter = 42.0;
  static const _bottomGutter = 16.0;
  static const _topGutter = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final present = values.whereType<double>().toList();
    if (present.isEmpty) return;
    final dataLow = present.reduce(math.min);
    final dataHigh = present.reduce(math.max);
    var low = bars ? 0.0 : dataLow;
    var high = dataHigh;
    if (high - low < 0.5) {
      if (bars) {
        high = low + 1;
      } else {
        low -= 1;
        high += 1;
      }
    } else if (!bars) {
      final padding = (high - low) * .12;
      low -= padding;
      high += padding;
    }
    final plot = Rect.fromLTRB(
      _leftGutter,
      _topGutter,
      size.width - 8,
      size.height - _bottomGutter,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, gridPaint);
    canvas.drawLine(plot.topLeft, plot.topRight, gridPaint);

    _drawText(canvas, format(dataHigh), Offset(0, plot.top - 7), labelColor);
    _drawText(
      canvas,
      bars ? '0' : format(dataLow),
      Offset(0, plot.bottom - 9),
      labelColor,
    );
    _drawText(
      canvas,
      '${startDay.month}/${startDay.day}',
      Offset(plot.left, plot.bottom + 2),
      labelColor,
    );
    final endDay = DateTime(
      startDay.year,
      startDay.month,
      startDay.day + span - 1,
    );
    _drawTextRight(
      canvas,
      '${endDay.month}/${endDay.day}',
      plot.right,
      plot.bottom + 2,
      labelColor,
    );

    final slotWidth = plot.width / span;
    final scale = plot.height / (high - low);
    double xFor(int slot) => plot.left + slotWidth * (slot + .5);
    double yFor(double value) => plot.bottom - (value - low) * scale;

    if (bars) {
      final paint = Paint()..color = line.withValues(alpha: .82);
      final barWidth = math.min(math.max(slotWidth * .56, 2.0), 14.0);
      for (var slot = 0; slot < values.length; slot++) {
        final value = values[slot];
        if (value == null) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              xFor(slot) - barWidth / 2,
              yFor(value),
              xFor(slot) + barWidth / 2,
              plot.bottom,
            ),
            const Radius.circular(3),
          ),
          paint,
        );
      }
      return;
    }

    final stroke = Paint()
      ..color = line
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final dot = Paint()..color = line;
    Path? path;
    var previousSlot = -2;
    for (var slot = 0; slot < values.length; slot++) {
      final value = values[slot];
      if (value == null) {
        if (path != null) canvas.drawPath(path, stroke);
        path = null;
        previousSlot = -2;
        continue;
      }
      final point = Offset(xFor(slot), yFor(value));
      if (path == null || slot != previousSlot + 1) {
        if (path != null) canvas.drawPath(path, stroke);
        path = Path()..moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawCircle(point, 2.6, dot);
      previousSlot = slot;
    }
    if (path != null) canvas.drawPath(path, stroke);
  }

  void _drawText(Canvas canvas, String text, Offset offset, Color color) =>
      _layoutText(text, color).paint(canvas, offset);

  void _drawTextRight(
    Canvas canvas,
    String text,
    double right,
    double top,
    Color color,
  ) {
    final painter = _layoutText(text, color);
    painter.paint(canvas, Offset(right - painter.width, top));
  }

  TextPainter _layoutText(String text, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: labelStyle.copyWith(color: color),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      !listEquals(oldDelegate.values, values) ||
      oldDelegate.bars != bars ||
      oldDelegate.line != line ||
      oldDelegate.grid != grid ||
      oldDelegate.span != span ||
      oldDelegate.startDay != startDay;
}
