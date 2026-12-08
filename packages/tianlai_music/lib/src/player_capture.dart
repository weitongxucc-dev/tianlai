part of 'player_screen.dart';

/// 宿主打开书写、原音录制或照片入口时使用的捕捉方式。
enum SongCaptureMode { text, voice, photo }

/// 点击菜单项时的歌曲与播放位置。进度不可用时，位置为 null。
typedef SongCaptureCallback =
    void Function(SongReference song, SongCaptureMode mode, Duration? position);

class _CaptureButton extends StatelessWidget {
  const _CaptureButton({
    required this.animation,
    required this.open,
    required this.onPressed,
  });

  final Animation<double> animation;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final progress = Curves.easeOutCubic.transform(animation.value);
        return Semantics(
          expanded: open,
          child: IconButton(
            tooltip: open ? '关闭捕捉菜单' : '为这首歌记一笔',
            onPressed: onPressed,
            style: _actionStyle.copyWith(
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24 - 10 * progress),
                  side: BorderSide.none,
                ),
              ),
              backgroundColor: WidgetStatePropertyAll(
                scheme.onSurface.withValues(alpha: .92 * progress),
              ),
            ),
            icon: Transform.rotate(
              angle: progress * math.pi / 2,
              child: SizedBox.square(
                dimension: 24,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (progress < 1)
                      Opacity(
                        opacity: 1 - progress,
                        child: CustomPaint(
                          size: const Size.square(24),
                          painter: _FeatherPainter(scheme.onSurface),
                        ),
                      ),
                    if (progress > 0)
                      Opacity(
                        opacity: progress,
                        child: Icon(
                          Icons.close_rounded,
                          color: Color.lerp(
                            scheme.onSurface,
                            scheme.surface,
                            progress,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CaptureMenu extends StatelessWidget {
  const _CaptureMenu({
    required this.animation,
    required this.open,
    required this.onCapture,
  });

  final Animation<double> animation;
  final bool open;
  final ValueChanged<SongCaptureMode> onCapture;

  static const _actions = [
    (SongCaptureMode.text, '写一句'),
    (SongCaptureMode.voice, '录原音'),
    (SongCaptureMode.photo, '加照片'),
  ];
  static const _spring = Cubic(.34, 1.48, .64, 1);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        if (animation.isDismissed) return const SizedBox.shrink();
        return ExcludeFocus(
          excluding: !open,
          child: IgnorePointer(
            ignoring: !open,
            child: ExcludeSemantics(
              excluding: !open,
              child: Align(
                alignment: Alignment.bottomRight,
                child: SingleChildScrollView(
                  reverse: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final (index, action) in _actions.indexed)
                        Padding(
                          padding: EdgeInsets.only(
                            right: (_actions.length - 1 - index) * 10,
                            bottom: index < _actions.length - 1 ? 8 : 0,
                          ),
                          child: _pill(scheme, index, action.$1, action.$2),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _pill(
    ColorScheme scheme,
    int index,
    SongCaptureMode mode,
    String label,
  ) {
    // 340 ms for each pill, starting 30 ms apart on the 400 ms timeline.
    final delay = index * .075;
    final progress = Interval(delay, delay + .85).transform(animation.value);
    final spring = _spring.transform(progress);
    final (background, foreground) = switch (mode) {
      SongCaptureMode.text => (scheme.onSurface, scheme.surface),
      SongCaptureMode.voice => (scheme.primary, scheme.onPrimary),
      SongCaptureMode.photo => (scheme.primaryContainer, scheme.onSurface),
    };
    return Visibility(
      visible: progress > 0,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Opacity(
        opacity: progress,
        child: Transform.translate(
          offset: Offset((1 - spring) * 10, (1 - spring) * 18),
          transformHitTests: false,
          child: Transform.scale(
            alignment: Alignment.bottomRight,
            scale: .88 + .12 * spring,
            transformHitTests: false,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: background,
                foregroundColor: foreground,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                shape: const StadiumBorder(),
                elevation: 0,
                side: BorderSide.none,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => onCapture(mode),
              child: Text(label),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatherPainter extends CustomPainter {
  const _FeatherPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(6, 17)
        ..cubicTo(5, 13, 7, 10, 11, 6)
        ..cubicTo(14, 3, 17, 3, 21, 3)
        ..cubicTo(21, 7, 21, 10, 17, 14)
        ..cubicTo(13, 18, 10, 19, 6, 17)
        ..close()
        ..moveTo(3, 21)
        ..lineTo(15, 9)
        ..moveTo(8, 16)
        ..lineTo(14, 16),
      paint,
    );
  }

  @override
  bool shouldRepaint(_FeatherPainter oldDelegate) => color != oldDelegate.color;
}
