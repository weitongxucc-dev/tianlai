import 'package:flutter/material.dart';
import 'package:iconoir_flutter/iconoir_flutter.dart' as iconoir;

/// 天籁之声的图标入口。
///
/// 常规图标采用 Iconoir（MIT，1,671 枚手绘轮廓，24×24、1.5 描边），
/// 不在项目里重复维护一套自绘图标。只有大播放键的「铅印」形状是
/// 天籁之声自己的记号：[TianlaiGlyph.playStamped]。
enum TianlaiGlyph {
  play,
  playStamped,
  pause,
  back,
  collapse,
  more,
  search,
  importFile,
  pen,
  mic,
}

class TianlaiIcon extends StatelessWidget {
  const TianlaiIcon(
    this.glyph, {
    super.key,
    this.size = 24,
    this.color,
    this.semanticLabel,
    this.carveColor,
  });

  final TianlaiGlyph glyph;
  final double size;
  final Color? color;
  final String? semanticLabel;

  /// 铅印图形里刻缝的颜色，默认取当前主题的表面色。
  final Color? carveColor;

  @override
  Widget build(BuildContext context) {
    final resolved =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    final scheme = Theme.of(context).colorScheme;
    final icon = SizedBox(
      width: size,
      height: size,
      child: switch (glyph) {
        TianlaiGlyph.play => iconoir.Play(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.pause => iconoir.Pause(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.back => iconoir.ArrowLeft(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.collapse => iconoir.NavArrowDown(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.more => iconoir.MoreHoriz(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.search => iconoir.Search(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.importFile => iconoir.Download(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.pen => iconoir.EditPencil(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.mic => iconoir.Microphone(
          color: resolved,
          width: size,
          height: size,
        ),
        TianlaiGlyph.playStamped => CustomPaint(
          painter: _StampedPlayPainter(
            color: resolved,
            carveColor: carveColor ?? scheme.surface,
          ),
        ),
      },
    );
    if (semanticLabel == null) return icon;
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(child: icon),
    );
  }
}

/// 实心墨块里刻一道纸色细缝，像盖在纸上的铅印。这是整套图标里唯一的自绘图形。
class _StampedPlayPainter extends CustomPainter {
  const _StampedPlayPainter({required this.color, required this.carveColor});

  final Color color;
  final Color carveColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.shortestSide / 24);
    canvas.drawPath(
      Path()
        ..moveTo(7.3, 4.8)
        ..lineTo(19.5, 11.95)
        ..lineTo(7.3, 19.2)
        ..close(),
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
    canvas.drawLine(
      const Offset(9.9, 7.9),
      const Offset(9.9, 16.0),
      Paint()
        ..color = carveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampedPlayPainter old) =>
      old.color != color || old.carveColor != carveColor;
}
