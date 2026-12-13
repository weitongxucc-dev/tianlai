import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'app_theme.dart';

enum ToolDrawing { letter, sound, access, links }

/// 小幅线稿让每种任务有不同的轮廓，状态始终由文字说明。
class ToolIntro extends StatelessWidget {
  const ToolIntro(this.title, this.detail, this.drawing, {super.key});
  final String title, detail;
  final ToolDrawing drawing;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.titleLarge),
        const SizedBox(height: 6),
        Text(detail, style: text.bodyMedium),
      ],
    );
    if (MediaQuery.textScalerOf(context).scale(16) > 20 ||
        MediaQuery.sizeOf(context).width < 360) {
      return words;
    }
    return Row(
      children: [
        Expanded(child: words),
        const SizedBox(width: 10),
        CustomPaint(
          painter: _ToolLinework(drawing, context.tianlai.accentText),
          size: const Size(104, 80),
        ),
      ],
    );
  }
}

class _ToolLinework extends CustomPainter {
  const _ToolLinework(this.drawing, this.ink);
  final ToolDrawing drawing;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.45
      ..color = ink;
    final wash = Paint()..color = ink.withValues(alpha: .10);
    switch (drawing) {
      case ToolDrawing.letter:
        final paper = Path()
          ..moveTo(23, 30)
          ..lineTo(95, 10)
          ..lineTo(73, 61)
          ..lineTo(54, 46)
          ..lineTo(44, 55)
          ..lineTo(43, 41)
          ..close();
        canvas.drawPath(paper, wash);
        canvas.drawPath(paper, pen);
        canvas.drawPath(
          Path()
            ..moveTo(43, 41)
            ..lineTo(95, 10)
            ..lineTo(54, 46),
          pen,
        );
        final trail = Path()
          ..moveTo(2, 51)
          ..cubicTo(18, 87, 43, 59, 27, 56)
          ..cubicTo(14, 55, 15, 80, 42, 58);
        pen.color = ink.withValues(alpha: .65);
        for (final part in trail.computeMetrics()) {
          for (double d = 0; d < part.length; d += 6) {
            canvas.drawPath(part.extractPath(d, d + 2.5), pen);
          }
        }
      case ToolDrawing.sound:
        for (var i = 0; i < 10; i++) {
          final curve = Path();
          for (var x = 0; x <= 100; x++) {
            final y =
                40.0 +
                math.sin(x * .092 - i * .23) *
                    math.sin(math.pi * x / 100) *
                    (30 - i * 1.5);
            if (x == 0) {
              curve.moveTo(0, y);
            } else {
              curve.lineTo(x.toDouble(), y);
            }
          }
          pen.color = ink.withValues(alpha: .9 - i * .08);
          canvas.drawPath(curve, pen);
        }
      case ToolDrawing.access:
        for (var i = 0; i < 5; i++) {
          final r = 29.0 - i * 5.5;
          final contour = Path()
            ..moveTo(52 - r, 37)
            ..arcToPoint(Offset(52 + r, 37), radius: Radius.circular(r))
            ..quadraticBezierTo(52 + r, 51, 43 + r, 60.0 + i * 2);
          pen.color = ink.withValues(alpha: .4 + i * .14);
          canvas.drawPath(contour, pen);
          canvas.drawPath(
            Path()
              ..moveTo(52 - r, 43)
              ..quadraticBezierTo(51 - r, 51, 44 - r, 56.0 + i * 2),
            pen,
          );
        }
      case ToolDrawing.links:
        for (var i = 0; i < 3; i++) {
          final y = 13.0 + i * 27;
          canvas.drawCircle(Offset(14, y), 9, wash);
          canvas.drawCircle(Offset(14, y), 3, pen);
          canvas.drawPath(
            Path()
              ..moveTo(24, y)
              ..cubicTo(53, y, 40, 40, 69, 40),
            pen,
          );
        }
        canvas.drawCircle(const Offset(82, 40), 18, wash);
        canvas.drawCircle(const Offset(82, 40), 12, pen);
        canvas.drawPath(
          Path()
            ..moveTo(77, 40)
            ..relativeLineTo(4, 4)
            ..relativeLineTo(6, -8),
          pen,
        );
    }
  }

  @override
  bool shouldRepaint(_ToolLinework old) =>
      old.drawing != drawing || old.ink != ink;
}
