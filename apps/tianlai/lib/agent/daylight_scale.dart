import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'agenda_suggestion.dart';

/// 一天对应一条弧线。滑动只预览已知的时刻，不移动待办或更改提醒。
class DaylightScale extends StatefulWidget {
  const DaylightScale({
    super.key,
    required this.now,
    required this.moments,
    required this.open,
  });
  final DateTime now;
  final List<PlanMoment> moments;
  final VoidCallback open;
  @override
  State<DaylightScale> createState() => _DaylightScaleState();
}

class _DaylightScaleState extends State<DaylightScale> {
  double? cursor;
  static double _position(DateTime time) =>
      (time.hour * 60 + time.minute) / 1440;
  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final text = Theme.of(context).textTheme;
    final moments =
        widget.moments
            .where((m) => DateUtils.isSameDay(m.at, widget.now))
            .toList()
          ..sort((a, b) => a.at.compareTo(b.at));
    final pos = cursor;
    final selected = pos == null || moments.isEmpty
        ? null
        : moments.reduce(
            (a, b) =>
                (_position(a.at) - pos).abs() <= (_position(b.at) - pos).abs()
                ? a
                : b,
          );
    final now = widget.now;
    final clock = (selected?.at ?? now).toString().substring(11, 16);
    return Semantics(
      button: true,
      label:
          '${selected == null ? '现在' : '预览'} $clock，今天有 ${moments.length} 项定时安排，打开每日简报',
      child: InkWell(
        onTap: widget.open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Text(
                    clock,
                    style: numerals(
                      text.headlineSmall!,
                    ).copyWith(fontSize: 25, color: colors.accentText),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      void move(Offset offset) => setState(
                        () => cursor =
                            ((offset.dx - 7) / math.max(1, box.maxWidth - 14))
                                .clamp(0, 1)
                                .toDouble(),
                      );
                      void release() => setState(() => cursor = null);
                      return GestureDetector(
                        key: const Key('agenda-day-arc'),
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: moments.isEmpty
                            ? null
                            : (e) => move(e.localPosition),
                        onHorizontalDragUpdate: moments.isEmpty
                            ? null
                            : (e) => move(e.localPosition),
                        onHorizontalDragEnd: (_) => release(),
                        onHorizontalDragCancel: release,
                        child: SizedBox(
                          height: 52,
                          child: CustomPaint(
                            painter: _DaylightPainter(
                              now: _position(now),
                              times: moments
                                  .map((m) => _position(m.at))
                                  .toList(),
                              selected: selected == null
                                  ? null
                                  : _position(selected.at),
                              colors: colors,
                              fontSize: MediaQuery.textScalerOf(
                                context,
                              ).scale(12).clamp(10.0, 16.0),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            if (selected != null)
              Text(
                '${selected.title} · ${selected.source}',
                key: const Key('moment-preview'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(color: colors.accentText),
              ),
          ],
        ),
      ),
    );
  }
}

class _DaylightPainter extends CustomPainter {
  const _DaylightPainter({
    required this.now,
    required this.times,
    required this.selected,
    required this.colors,
    required this.fontSize,
  });
  final double now, fontSize;
  final List<double> times;
  final double? selected;
  final TianlaiThemeTokens colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 20) return;
    Offset point(double t) =>
        Offset(7 + (size.width - 14) * t, 31 - 17 * math.sin(math.pi * t));
    final path = Path();
    for (int i = 0; i <= 96; i++) {
      final p = point(i / 96);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      path,
      pen..color = colors.accentText.withValues(alpha: .24),
    );
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, point(now).dx, size.height));
    canvas.drawPath(path, pen..color = colors.accentText);
    canvas.restore();
    for (int i = 0; i <= 24; i++) {
      final p = point(i / 24);
      canvas.drawLine(
        p + const Offset(0, 4),
        p + Offset(0, i % 6 == 0 ? 11 : 6),
        pen..color = colors.muted.withValues(alpha: .48),
      );
    }
    for (final hour in size.width < 100 ? [12] : [6, 12, 18]) {
      final at = point(hour / 24);
      final label = TextPainter(
        text: TextSpan(
          text: hour.toString().padLeft(2, '0'),
          style: TextStyle(
            color: colors.muted,
            fontFamily: TianlaiType.family,
            fontWeight: TianlaiType.body,
            fontSize: fontSize,
            height: 1.1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(at.dx - label.width / 2, 32));
      label.dispose();
    }
    final fill = Paint();
    for (final time in times) {
      canvas.drawCircle(point(time), 3.5, fill..color = colors.surfaceRaised);
      canvas.drawCircle(point(time), 3.5, pen..color = colors.accentText);
    }
    final focus = point(selected ?? now);
    canvas.drawCircle(
      focus,
      9,
      fill..color = colors.accent.withValues(alpha: .14),
    );
    canvas.drawCircle(
      focus,
      5,
      fill
        ..color = selected == null
            ? const Color(0xffe39239)
            : colors.accentText,
    );
    canvas.drawCircle(focus, 5, pen..color = colors.surfaceRaised);
  }

  @override
  bool shouldRepaint(_DaylightPainter old) =>
      old.now != now ||
      old.fontSize != fontSize ||
      old.selected != selected ||
      old.colors != colors ||
      old.times.length != times.length ||
      times.asMap().entries.any((e) => old.times[e.key] != e.value);
}
