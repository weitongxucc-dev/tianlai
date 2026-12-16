import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../ui/app_theme.dart';

/// Quick times. Heights only distinguish parts of a day, not sunrise data.
class DayArc extends StatelessWidget {
  const DayArc({super.key, required this.at, required this.onPick});
  final DateTime? at;
  final ValueChanged<int> onPick;
  static const _hours = [7, 10, 13, 16, 19, 22];
  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final minimum = MediaQuery.textScalerOf(
      context,
    ).scale(42).clamp(48.0, 126.0);
    return LayoutBuilder(
      builder: (context, box) {
        // Size whole time slots to the viewport so the first and last labels
        // remain readable at either end of a large-text scroll.
        final slots = (box.maxWidth / minimum).floor().clamp(1, _hours.length);
        final width = math.max(minimum, box.maxWidth / slots) * _hours.length;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _ArcSky(tokens.accentText)),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, hour) in _hours.indexed)
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final active = at?.hour == hour && at?.minute == 0;
                            final label =
                                '${hour.toString().padLeft(2, "0")}:00';
                            final color = active
                                ? tokens.accentText
                                : tokens.ink;
                            return Semantics(
                              selected: active,
                              child: InkWell(
                                key: ValueKey('quick-hour-$hour'),
                                onTap: () => onPick(hour),
                                borderRadius: BorderRadius.circular(20),
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    top: _ArcSky.y(i / 5) - 15,
                                    bottom: 12,
                                  ),
                                  child: Column(
                                    children: [
                                      AnimatedContainer(
                                        duration: tianlaiMotionDuration(
                                          context,
                                        ),
                                        height: 30,
                                        width: 30,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: active
                                              ? tokens.accentText
                                              : tokens.surface,
                                          boxShadow: active
                                              ? [
                                                  BoxShadow(
                                                    color: tokens.accentText
                                                        .withValues(alpha: .15),
                                                    spreadRadius: 5,
                                                  ),
                                                ]
                                              : null,
                                        ),
                                        child: Icon(
                                          switch (hour) {
                                            7 => Icons.wb_twilight_rounded,
                                            10 => Icons.wb_sunny_outlined,
                                            13 => Icons.wb_sunny_rounded,
                                            16 => Icons.cloud_queue_rounded,
                                            19 => Icons.bedtime_outlined,
                                            _ => Icons.nights_stay_rounded,
                                          },
                                          size: 18,
                                          color: active
                                              ? tokens.onAccent
                                              : hour < 17
                                              ? const Color(0xff9a580d)
                                              : const Color(0xff56578c),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        label,
                                        style: numerals(text.bodySmall!)
                                            .copyWith(
                                              color: color,
                                              decoration: active
                                                  ? TextDecoration.underline
                                                  : null,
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
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ArcSky extends CustomPainter {
  const _ArcSky(this.ink);
  final Color ink;
  static double y(double x) => 66 - 41 * math.sin(math.pi * x);
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final span = size.width * 5 / 6;
    final offset = size.width / 12;
    final arc = Path()..moveTo(offset, y(0));
    for (int i = 1; i <= 80; i++) {
      arc.lineTo(offset + span * i / 80, y(i / 80));
    }
    final sky = Path.from(arc)
      ..lineTo(size.width, 98)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, 98)
      ..close();
    canvas.saveLayer(bounds, Paint());
    canvas.drawPath(
      sky,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0x00ffb457),
            Color(0x44ffce87),
            Color(0x30ffd898),
            Color(0x4499d3f3),
            Color(0x45b8a8f4),
            Color(0x00b8a8f4),
          ],
        ).createShader(bounds),
    );
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0, .38, 1],
        ).createShader(bounds),
    );
    canvas.restore();
    canvas.drawPath(
      arc,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ink.withValues(alpha: .4),
    );
  }

  @override
  bool shouldRepaint(_ArcSky old) => ink != old.ink;
}
