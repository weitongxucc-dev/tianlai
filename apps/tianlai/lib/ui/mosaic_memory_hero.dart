import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Blue Hour 视觉里的小桐记忆形象。
///
/// 图片是预渲染的透明低多边形资产，组件只负责轻微视差、呼吸和触觉反馈。
/// 设备关闭动效时保留静态构图与语义文本。
class MosaicMemoryHero extends StatefulWidget {
  const MosaicMemoryHero({
    super.key,
    required this.title,
    required this.subtitle,
    this.progress,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final double? progress;
  final VoidCallback? onTap;

  @override
  State<MosaicMemoryHero> createState() => _MosaicMemoryHeroState();
}

class _MosaicMemoryHeroState extends State<MosaicMemoryHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  double _dragOffset = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (widget.onTap == null) return;
    HapticFeedback.selectionClick();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final progress = widget.progress?.clamp(0.0, 1.0);

    return Semantics(
      button: widget.onTap != null,
      label: '${widget.title}，${widget.subtitle}',
      child: GestureDetector(
        onTap: widget.onTap == null ? null : _handleTap,
        onHorizontalDragUpdate: reducedMotion
            ? null
            : (details) => setState(() {
                _dragOffset = (_dragOffset + details.delta.dx).clamp(-10, 10);
              }),
        onHorizontalDragEnd: reducedMotion
            ? null
            : (_) => setState(() => _dragOffset = 0),
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stageHeight = constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 238.0;
              return ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xffd8eefd),
                        Color(0xff9ecdf4),
                        Color(0xffeef7fe),
                      ],
                      stops: [0, .55, 1],
                    ),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        left: -40 + (_dragOffset * .3),
                        top: stageHeight * .15,
                        width: 170,
                        height: 170,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [Color(0x8890a7d0), Color(0x00000000)],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: -48 - (_dragOffset * .2),
                        bottom: stageHeight * .08,
                        width: 190,
                        height: 190,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [Color(0x8822a6c7), Color(0x00000000)],
                            ),
                          ),
                        ),
                      ),
                      AnimatedBuilder(
                        animation: _controller,
                        builder: (context, child) {
                          final float = reducedMotion
                              ? 0.0
                              : math.sin(_controller.value * math.pi) * 3;
                          return Transform.translate(
                            offset: Offset(_dragOffset * .45, float),
                            child: child,
                          );
                        },
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: Image.asset(
                              'assets/editorial/xiaotong-mosaic-hero-v1.png',
                              height: stageHeight * .88,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.medium,
                              semanticLabel: '小桐的马赛克成长形象',
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 20,
                        right: 20,
                        bottom: 18,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xff131b2e,
                                  ).withValues(alpha: .78),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    9,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(color: Colors.white),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        widget.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: Colors.white70),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (progress != null) ...[
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 64,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${(progress * 18).round()} 岁',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(color: Colors.white),
                                    ),
                                    const SizedBox(height: 6),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: LinearProgressIndicator(
                                        value: progress,
                                        minHeight: 4,
                                        backgroundColor: Colors.white24,
                                        valueColor:
                                            const AlwaysStoppedAnimation(
                                              Colors.white,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
