import 'package:flutter/material.dart';
import '../ui/app_theme.dart';

/// The stamp is the date control. The landscape depends on the draft date,
/// never on location, a personal photo or a weather request.
class JournalDateline extends StatelessWidget {
  const JournalDateline({
    super.key,
    required this.date,
    required this.onTap,
    required this.status,
  });
  final DateTime date;
  final VoidCallback? onTap;
  final String status;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final scene = const ['lake', 'path', 'dusk'][date.weekday % 3];
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    final stamp = Transform.rotate(
      angle: .065,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Color(0x141f4778),
              blurRadius: 9,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: CustomPaint(
          foregroundPainter: _Postmark(colors.accentText),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Image.asset(
              'assets/visuals/life-$scene.webp',
              width: 78,
              height: 55,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      child: InkWell(
        key: const Key('journal-date'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              if (!large) ...[
                Text(
                  date.day.toString().padLeft(2, '0'),
                  style: numerals(text.displayLarge!).copyWith(
                    fontSize: 54,
                    height: 1,
                    fontWeight: TianlaiType.digits,
                  ),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          large
                              ? dateLabel(date)
                              : '${date.year} 年 ${date.month} 月',
                          style: text.titleMedium,
                        ),
                        if (onTap != null)
                          Icon(
                            Icons.expand_more,
                            color: colors.accentText,
                            size: 18,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '星期${"一二三四五六日"[date.weekday - 1]} · $status',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              if (!large) ...[
                const SizedBox(width: 18),
                stamp,
                const SizedBox(width: 4),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 手札预览和归档共用同一张纸。邮戳跟随发生日，补记时间单独保留。
class JournalLeaf extends StatelessWidget {
  const JournalLeaf({
    super.key,
    required this.date,
    required this.title,
    required this.body,
    this.policy,
  });
  final DateTime date;
  final String title, body;
  final Widget? policy;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        JournalDateline(
          date: date,
          onTap: null,
          status: body.trim().isEmpty ? '手札' : '${body.characters.length} 字',
        ),
        if (policy != null) ...[policy!, const SizedBox(height: 8)],
        if (title.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: SelectableText(
              title,
              style: t.headlineLarge?.copyWith(height: 1.45),
            ),
          ),
        if (body.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: CustomPaint(
              painter: JournalLines(
                MediaQuery.textScalerOf(context).scale(17) * 1.9,
                context.tianlai.accentText.withValues(alpha: .095),
              ),
              child: SelectableText(
                body,
                style: t.bodyLarge?.copyWith(fontSize: 17, height: 1.9),
                strutStyle: const StrutStyle(fontSize: 17, height: 1.9),
              ),
            ),
          ),
      ],
    );
  }
}

class _Postmark extends CustomPainter {
  const _Postmark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: .46);
    const center = Offset(6, 39);
    canvas.drawCircle(center, 16, ink);
    canvas.drawCircle(center, 12, ink);
    for (final y in [32.0, 38.0, 44.0]) {
      final p = Path()
        ..moveTo(12, y)
        ..cubicTo(23, y - 7, 33, y + 5, 47, y - 3);
      canvas.drawPath(p, ink);
    }
    final edge = Paint()..color = const Color(0xffeaf4fc);
    for (double x = 2; x < size.width; x += 6) {
      canvas.drawCircle(Offset(x, 0), 1.4, edge);
      canvas.drawCircle(Offset(x, size.height), 1.4, edge);
    }
    for (double y = 2; y < size.height; y += 6) {
      canvas.drawCircle(Offset(0, y), 1.4, edge);
      canvas.drawCircle(Offset(size.width, y), 1.4, edge);
    }
  }

  @override
  bool shouldRepaint(_Postmark old) => old.color != color;
}

class JournalLines extends CustomPainter {
  const JournalLines(this.spacing, this.color);
  final double spacing;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = .7;
    for (var y = spacing; y <= size.height + .5; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
    }
  }

  @override
  bool shouldRepaint(JournalLines old) =>
      old.spacing != spacing || old.color != color;
}
