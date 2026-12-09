import 'package:flutter/material.dart';

// Paths from the exported acoustic duotone artwork, in its original viewBox.
enum AcousticGlyph {
  settings,
  voice,
  search,
  pause,
  companion,
  record,
  music,
  album,
  life,
}

class AcousticIcon extends StatelessWidget {
  const AcousticIcon(this.glyph, {super.key, this.color, this.size = 24});
  final AcousticGlyph glyph;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _AcousticPainter(
      glyph,
      color ?? Theme.of(context).colorScheme.onSurface,
    ),
  );
}

class _AcousticPainter extends CustomPainter {
  const _AcousticPainter(this.glyph, this.ink);
  final AcousticGlyph glyph;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (glyph) {
      case AcousticGlyph.settings:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawCircle(
          const Offset(12, 12),
          3,
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
        canvas.drawPath(
          Path()
            ..moveTo(19.4, 15)
            ..cubicTo(19.1277, 15.6171, 19.2583, 16.3378, 19.73, 16.82)
            ..lineTo(19.79, 16.88)
            ..cubicTo(20.5715, 17.6615, 20.5715, 18.9285, 19.79, 19.71)
            ..cubicTo(19.0085, 20.4915, 17.7415, 20.4915, 16.96, 19.71)
            ..lineTo(16.9, 19.65)
            ..cubicTo(16.4178, 19.1783, 15.6971, 19.0477, 15.08, 19.32)
            ..cubicTo(14.4755, 19.5791, 14.0826, 20.1724, 14.08, 20.83)
            ..lineTo(14.08, 21)
            ..cubicTo(14.08, 22.1046, 13.1846, 23, 12.08, 23)
            ..cubicTo(10.9754, 23, 10.08, 22.1046, 10.08, 21)
            ..lineTo(10.08, 20.91)
            ..cubicTo(10.0642, 20.2327, 9.63587, 19.6339, 9, 19.4)
            ..cubicTo(8.38291, 19.1277, 7.66219, 19.2583, 7.18, 19.73)
            ..lineTo(7.12, 19.79)
            ..cubicTo(6.33852, 20.5715, 5.07148, 20.5715, 4.29, 19.79)
            ..cubicTo(3.50852, 19.0085, 3.50852, 17.7415, 4.29, 16.96)
            ..lineTo(4.35, 16.9)
            ..cubicTo(4.82167, 16.4178, 4.95235, 15.6971, 4.68, 15.08)
            ..cubicTo(4.42093, 14.4755, 3.82764, 14.0826, 3.17, 14.08)
            ..lineTo(3, 14.08)
            ..cubicTo(1.89543, 14.08, 1, 13.1846, 1, 12.08)
            ..cubicTo(1, 10.9754, 1.89543, 10.08, 3, 10.08)
            ..lineTo(3.09, 10.08)
            ..cubicTo(3.76733, 10.0642, 4.36613, 9.63587, 4.6, 9)
            ..cubicTo(4.87235, 8.38291, 4.74167, 7.66219, 4.27, 7.18)
            ..lineTo(4.21, 7.12)
            ..cubicTo(3.42852, 6.33852, 3.42852, 5.07148, 4.21, 4.29)
            ..cubicTo(4.99148, 3.50852, 6.25852, 3.50852, 7.04, 4.29)
            ..lineTo(7.1, 4.35)
            ..cubicTo(7.58219, 4.82167, 8.30291, 4.95235, 8.92, 4.68)
            ..lineTo(9, 4.68)
            ..cubicTo(9.60447, 4.42093, 9.99738, 3.82764, 10, 3.17)
            ..lineTo(10, 3)
            ..cubicTo(10, 1.89543, 10.8954, 1, 12, 1)
            ..cubicTo(13.1046, 1, 14, 1.89543, 14, 3)
            ..lineTo(14, 3.09)
            ..cubicTo(14.0026, 3.74764, 14.3955, 4.34093, 15, 4.6)
            ..cubicTo(15.6171, 4.87235, 16.3378, 4.74167, 16.82, 4.27)
            ..lineTo(16.88, 4.21)
            ..cubicTo(17.6615, 3.42852, 18.9285, 3.42852, 19.71, 4.21)
            ..cubicTo(20.4915, 4.99148, 20.4915, 6.25852, 19.71, 7.04)
            ..lineTo(19.65, 7.1)
            ..cubicTo(19.1783, 7.58219, 19.0477, 8.30291, 19.32, 8.92)
            ..lineTo(19.32, 9)
            ..cubicTo(19.5791, 9.60447, 20.1724, 9.99738, 20.83, 10)
            ..lineTo(21, 10)
            ..cubicTo(22.1046, 10, 23, 10.8954, 23, 12)
            ..cubicTo(23, 13.1046, 22.1046, 14, 21, 14)
            ..lineTo(20.91, 14)
            ..cubicTo(20.2524, 14.0026, 19.6591, 14.3955, 19.4, 15)
            ..close(),
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
      case AcousticGlyph.voice:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawCircle(
          const Offset(12, 10),
          5,
          fill..color = const Color(0xffEAF6FD),
        );
        canvas.drawPath(
          Path()
            ..moveTo(12, 16)
            ..cubicTo(15.0376, 16, 17.5, 13.5376, 17.5, 10.5)
            ..lineTo(17.5, 7)
            ..cubicTo(17.5, 3.96243, 15.0376, 1.5, 12, 1.5)
            ..cubicTo(8.96243, 1.5, 6.5, 3.96243, 6.5, 7)
            ..lineTo(6.5, 10.5)
            ..cubicTo(6.5, 13.5376, 8.96243, 16, 12, 16)
            ..close(),
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
        canvas.drawPath(
          Path()
            ..moveTo(12, 16)
            ..lineTo(12, 20)
            ..moveTo(8.5, 20)
            ..lineTo(15.5, 20),
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
        canvas.drawCircle(
          const Offset(18, 6),
          2,
          fill..color = const Color(0xffA83222),
        );
      case AcousticGlyph.search:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawCircle(
          const Offset(11, 11),
          6.5,
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
        canvas.drawPath(
          Path()
            ..moveTo(19.5, 19.5)
            ..lineTo(16, 16),
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
      case AcousticGlyph.pause:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawPath(
          Path()
            ..moveTo(9, 5)
            ..lineTo(9, 19)
            ..moveTo(15, 5)
            ..lineTo(15, 19),
          stroke
            ..color = ink
            ..strokeWidth = 1.8,
        );
      case AcousticGlyph.companion:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawCircle(
          const Offset(10, 12),
          5,
          fill..color = const Color(0xffEAF6FD),
        );
        canvas.drawCircle(
          const Offset(10, 12),
          5,
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
        canvas.drawPath(
          Path()
            ..moveTo(15.5, 8.5)
            ..cubicTo(17.4057, 10.4442, 17.4057, 13.5558, 15.5, 15.5),
          stroke
            ..color = ink
            ..strokeWidth = 1.6,
        );
        canvas.drawCircle(
          const Offset(18.5, 12),
          1.5,
          fill..color = const Color(0xffA83222),
        );
      case AcousticGlyph.record:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawPath(
          Path()
            ..moveTo(6, 4)
            ..lineTo(15, 4)
            ..lineTo(18, 7)
            ..lineTo(18, 20)
            ..lineTo(6, 20)
            ..lineTo(6, 4)
            ..close(),
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
        canvas.drawPath(
          Path()
            ..moveTo(9, 12)
            ..lineTo(10.5, 12)
            ..lineTo(12, 9.5)
            ..lineTo(14, 14.5)
            ..lineTo(15.5, 12)
            ..lineTo(17, 12),
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
      case AcousticGlyph.music:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawCircle(
          const Offset(12, 12),
          8,
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
        canvas.drawCircle(
          const Offset(12, 12),
          3,
          fill..color = const Color(0xffA83222),
        );
        canvas.drawPath(
          Path()
            ..moveTo(16, 5)
            ..lineTo(16, 12),
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
      case AcousticGlyph.album:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4, 5, 16, 14),
            const Radius.circular(2),
          ),
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
        canvas.drawPath(
          Path()
            ..moveTo(4, 16)
            ..lineTo(8.5, 11.5)
            ..lineTo(12, 15)
            ..lineTo(15, 12)
            ..lineTo(20, 16),
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
        canvas.drawCircle(const Offset(15.5, 9), 1.2, fill..color = ink);
      case AcousticGlyph.life:
        canvas.scale(size.width / 24, size.height / 24);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4, 5, 16, 14),
            const Radius.circular(2),
          ),
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
        canvas.drawPath(
          Path()
            ..moveTo(7, 13)
            ..lineTo(9.5, 13)
            ..lineTo(11, 9.5)
            ..lineTo(13, 15.5)
            ..lineTo(14.5, 13)
            ..lineTo(17, 13),
          stroke
            ..color = ink
            ..strokeWidth = 1.5,
        );
    }
  }

  @override
  bool shouldRepaint(_AcousticPainter old) =>
      old.glyph != glyph || old.ink != ink;
}
