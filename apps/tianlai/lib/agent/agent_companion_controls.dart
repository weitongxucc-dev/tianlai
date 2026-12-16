import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show kLongPressTimeout, kPrimaryButton, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../media/attachment_device.dart';
import '../media/attachment_store.dart';
import '../recording/recording_screen.dart';
import '../records/record.dart';
import '../records/record_editor.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';

enum AgentOrbPhase {
  idle('', 11400),
  listening('正在听', 4500),
  thinking('正在思考', 9000),
  replying('正在回应', 4400),
  executing('正在处理任务', 6600);

  const AgentOrbPhase(this.label, this.period);
  final String label;
  final int period;
}

class AgentOrb extends StatefulWidget {
  const AgentOrb({super.key, this.phase = AgentOrbPhase.idle, this.size = 160});

  final AgentOrbPhase phase;
  final double size;

  @override
  State<AgentOrb> createState() => _AgentOrbState();
}

class _AgentOrbState extends State<AgentOrb> with TickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(vsync: this);
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  late final Listenable _repaint = Listenable.merge([_motion, _pulse]);
  PointerDownEvent? _contact;
  bool _reduce = false;

  @override
  void initState() {
    super.initState();
    tianlaiReduceMotionOverride.addListener(_onMotionPreference);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(AgentOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase || oldWidget.size != widget.size) {
      _updateMotion();
    }
  }

  void _onMotionPreference() => setState(_updateMotion);

  void _updateMotion() {
    _reduce =
        tianlaiReduceMotionOf(context) || !TickerMode.valuesOf(context).enabled;
    if (_reduce || widget.size < 48) {
      _contact = null;
      _pulse.reset();
    }
    if (_reduce || (widget.size <= 24 && widget.phase == AgentOrbPhase.idle)) {
      _motion.value = 0.22;
    } else {
      _motion.repeat(period: Duration(milliseconds: widget.phase.period));
    }
  }

  void _endContact(PointerUpEvent event) {
    final down = _contact;
    if (down == null || down.pointer != event.pointer) return;
    _contact = null;
    if (event.timeStamp - down.timeStamp < kLongPressTimeout &&
        (event.position - down.position).distance <= kTouchSlop) {
      _pulse.forward(from: 0);
    }
  }

  @override
  void dispose() {
    tianlaiReduceMotionOverride.removeListener(_onMotionPreference);
    _pulse.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final orb = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _LiquidAgentOrbPainter(
          motion: _motion,
          pulse: _pulse,
          repaint: _repaint,
          phase: widget.phase,
          accent: tokens.accent,
          brandCyan: tokens.brandCyan,
          deepSpace: tokens.space == TianlaiVisualSpace.deepsea,
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: _reduce || widget.size < 48
            ? orb
            : Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  if (event.buttons == kPrimaryButton) _contact = event;
                },
                onPointerMove: (event) {
                  final down = _contact;
                  if (down != null &&
                      down.pointer == event.pointer &&
                      (event.position - down.position).distance > kTouchSlop) {
                    _contact = null;
                  }
                },
                onPointerCancel: (event) {
                  if (_contact?.pointer == event.pointer) _contact = null;
                },
                onPointerUp: _endContact,
                child: orb,
              ),
      ),
    );
  }
}

class _LiquidAgentOrbPainter extends CustomPainter {
  _LiquidAgentOrbPainter({
    required this.motion,
    required this.pulse,
    required Listenable repaint,
    required this.phase,
    required this.accent,
    required this.brandCyan,
    required this.deepSpace,
  }) : super(repaint: repaint);

  final Animation<double> motion;
  final Animation<double> pulse;
  final AgentOrbPhase phase;
  final Color accent;
  final Color brandCyan;
  final bool deepSpace;

  @override
  void paint(Canvas canvas, Size size) {
    final d = math.min(size.width, size.height);
    if (d <= 0) return;

    final progress = motion.value;
    final tau = progress * math.pi * 2;
    final compact = d <= 36;

    // 1. 呼吸节律（多谐波有机起伏，消除机械匀速感）
    final breathCycles = switch (phase) {
      AgentOrbPhase.idle => 3.0,
      AgentOrbPhase.listening => 3.0,
      AgentOrbPhase.thinking => 2.0,
      AgentOrbPhase.replying => 4.0,
      AgentOrbPhase.executing => 3.0,
    };
    final breathRaw = math.sin(tau * breathCycles);
    final breathSecondary = math.sin(tau * (breathCycles * 2) + 0.9) * 0.25;
    final breath = (breathRaw + breathSecondary).clamp(-1.0, 1.0);
    final breath01 = (breath + 1) * 0.5;

    final scaleAmp = switch (phase) {
      AgentOrbPhase.idle => 0.042,
      AgentOrbPhase.listening => 0.058,
      AgentOrbPhase.thinking => 0.036,
      AgentOrbPhase.replying => 0.072,
      AgentOrbPhase.executing => 0.045,
    };
    final floatY = compact
        ? 0.0
        : switch (phase) {
            AgentOrbPhase.idle => -d * 0.028 * math.sin(tau * 3.0),
            AgentOrbPhase.listening => -d * 0.018 * math.sin(tau * 3.0),
            AgentOrbPhase.thinking => -d * 0.020 * math.cos(tau * 2.0),
            AgentOrbPhase.replying => -d * 0.022 * math.sin(tau * 4.0),
            AgentOrbPhase.executing => -d * 0.020 * math.sin(tau * 2.0),
          };

    final center = Offset(size.width / 2, size.height / 2 + floatY);
    final tap = pulse.value;
    final rebound = math.sin(2 * math.pi * tap) * (1 - tap) * (1 - tap);
    final baseRadius =
        d * (compact ? 0.44 : 0.375) * (1 + breath * scaleAmp + .085 * rebound);

    // 2. 底部与外围环境呼吸光晕（让光球悬浮发光，消除死边缘）
    if (!compact) {
      final auraAlpha = (deepSpace ? 0.36 : 0.24) + breath01 * 0.16;
      final auraPaint = Paint()
        ..shader =
            RadialGradient(
              colors: [
                brandCyan.withValues(alpha: auraAlpha),
                accent.withValues(alpha: auraAlpha * 0.52),
                accent.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.56, 1.0],
            ).createShader(
              Rect.fromCircle(
                center: center.translate(0, d * 0.035),
                radius: baseRadius * 1.48,
              ),
            );
      canvas.drawCircle(
        center.translate(0, d * 0.035),
        baseRadius * 1.48,
        auraPaint,
      );

      if (tap > 0 && tap < 1) {
        canvas.drawCircle(
          center,
          baseRadius * (1.0 + .32 * Curves.easeOut.transform(tap)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 - tap
            ..color = brandCyan.withValues(
              alpha: .55 * math.sin(math.pi * tap) * (1 - tap),
            ),
        );
      }

      // 倾听态：双层错相声波涟漪
      if (phase == AgentOrbPhase.listening) {
        for (var i = 0; i < 2; i++) {
          final wave = (progress * 3 + i * 0.5) % 1.0;
          final ringRadius = baseRadius * (1.02 + wave * 0.42);
          final ringPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.8 - wave * 1.2).clamp(0.6, 2.0)
            ..color = brandCyan.withValues(alpha: (1 - wave) * 0.52);
          canvas.drawCircle(center, ringRadius, ringPaint);
        }
      }

      // 思考态：外部细柔流光轨道弧
      if (phase == AgentOrbPhase.thinking) {
        final orbitRect = Rect.fromCircle(
          center: center,
          radius: baseRadius * 1.15,
        );
        final orbitPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            startAngle: 0,
            endAngle: math.pi * 2,
            transform: GradientRotation(tau * 2),
            colors: [
              brandCyan.withValues(alpha: 0.0),
              brandCyan.withValues(alpha: 0.65),
              Colors.white.withValues(alpha: 0.85),
              accent.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.28, 0.42, 0.62],
          ).createShader(orbitRect);
        canvas.drawArc(orbitRect, 0, math.pi * 2, false, orbitPaint);
      }
    }

    if (!compact && phase == AgentOrbPhase.executing) {
      final ring = Rect.fromCircle(
        center: center,
        radius: baseRadius * (1.09 + .06 * breath01),
      );
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: .42 + .24 * breath01);
      for (var i = 0; i < 3; i++) {
        canvas.drawArc(
          ring,
          tau + i * 2 * math.pi / 3,
          math.pi * .39,
          false,
          paint,
        );
      }
    }
    // 3. 有机液态球壳轮廓（多谐波微幅波动，呈水滴般活体弹性）
    final morphAmp = compact
        ? 0.0
        : switch (phase) {
            AgentOrbPhase.idle => 0.024,
            AgentOrbPhase.listening => 0.038,
            AgentOrbPhase.thinking => 0.032,
            AgentOrbPhase.replying => 0.044,
            AgentOrbPhase.executing => 0.026,
          };
    final orbPath = _organicOrbPath(center, baseRadius, tau, morphAmp);

    canvas.save();
    canvas.clipPath(orbPath);

    // 4. 体积感基础球腔渐变（光心随流场缓慢漂移）
    final coreLightOffset = Alignment(
      -0.36 + 0.16 * math.cos(tau),
      -0.42 + 0.14 * math.sin(tau * 2),
    );
    final basePaint = Paint()
      ..shader = RadialGradient(
        center: coreLightOffset,
        radius: 0.66,
        colors: deepSpace
            ? const [
                Color(0xffb8f2ff),
                Color(0xff38b6ec),
                Color(0xff1768c7),
                Color(0xff0b2f6e),
              ]
            : const [
                Color(0xffeaf9ff),
                Color(0xff63c9ed),
                Color(0xff237cc2),
                Color(0xff132e66),
              ],
        stops: const [0.0, 0.36, 0.74, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: baseRadius));
    canvas.drawPath(orbPath, basePaint);

    // 5. 四团多相交融液态光团（Lissajous 流体轨迹 + 柔焦融合）

    void drawBlob({
      required Offset offset,
      required double radius,
      required Color color,
      BlendMode blend = BlendMode.srcOver,
    }) {
      final bounds = Rect.fromCircle(
        center: center + offset,
        radius: radius * 1.35,
      );
      final paint = Paint()
        ..blendMode = blend
        ..shader = RadialGradient(
          colors: [
            color,
            color.withValues(alpha: color.a * .74),
            color.withValues(alpha: 0),
          ],
          stops: const [0, .42, 1],
        ).createShader(bounds);
      canvas.drawOval(bounds, paint);
    }

    final flowSpeed = switch (phase) {
      AgentOrbPhase.idle => 1.0,
      AgentOrbPhase.listening => 2.0,
      AgentOrbPhase.thinking => 3.0,
      AgentOrbPhase.replying => 2.0,
      AgentOrbPhase.executing => 2.0,
    };
    final flow = tau * flowSpeed;

    // 深海蓝流体团（沉稳底流）
    drawBlob(
      offset: Offset(
        baseRadius * 0.44 * math.cos(flow + 0.4),
        baseRadius * 0.40 * math.sin(flow * 2 - 0.5),
      ),
      radius: baseRadius * 0.72,
      color: const Color(0xff0d459e).withValues(alpha: 0.68),
    );
    // 莹亮冰青流体团（核心灵动光流）
    drawBlob(
      offset: Offset(
        baseRadius * 0.42 * math.sin(flow * 2 + 1.1),
        baseRadius * 0.38 * math.cos(flow - 0.6),
      ),
      radius: baseRadius * (0.64 + breath01 * 0.12),
      color: const Color(0xff5ce6f2).withValues(alpha: 0.78),
      blend: BlendMode.screen,
    );
    // 天蓝漩涡流体团
    drawBlob(
      offset: Offset(
        baseRadius * 0.36 * math.cos(flow * 2 + 2.5),
        baseRadius * 0.42 * math.sin(flow + 1.8),
      ),
      radius: baseRadius * 0.66,
      color: const Color(0xff2084e6).withValues(alpha: 0.62),
    );
    // 乳白透亮光心（呼吸明暗核心）
    drawBlob(
      offset: Offset(
        -baseRadius * 0.22 + baseRadius * 0.24 * math.sin(flow + 0.3),
        -baseRadius * 0.24 + baseRadius * 0.20 * math.cos(flow * 2),
      ),
      radius: baseRadius * (0.48 + breath01 * 0.14),
      color: Colors.white.withValues(alpha: 0.46 + breath01 * 0.16),
      blend: BlendMode.screen,
    );

    // 两层丝带沿球面共用光向，背面的靛蓝折痕在交会处衬出前缘。
    final tilt = switch (phase) {
      AgentOrbPhase.idle => -.38,
      AgentOrbPhase.listening => -.08,
      AgentOrbPhase.thinking => tau * 2,
      AgentOrbPhase.replying => .55,
      AgentOrbPhase.executing => -.82,
    };
    if (!compact) {
      _drawFold(
        canvas,
        center,
        baseRadius,
        tilt - .85 + .18 * math.cos(flow),
        math.cos(flow),
        const [
          Color(0x00152e69),
          Color(0xf0133779),
          Color(0xb949a4ed),
          Color(0xb8b0edff),
          Color(0x002877aa),
        ],
      );
    }
    _drawFold(
      canvas,
      center,
      baseRadius,
      tilt + .24 * math.sin(flow),
      math.sin(flow + .7),
      const [
        Color(0x00216bbb),
        Color(0xb12981cd),
        Color(0xe17adfe6),
        Color(0xf1effcfc),
        Color(0x004ebdd7),
      ],
    );

    final sphere = Rect.fromCircle(center: center, radius: baseRadius);
    canvas.drawPath(
      orbPath,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.32, -.42),
          radius: .69,
          colors: [
            Color(0x000a234d),
            Color(0x000a234d),
            Color(0x33082356),
            Color(0xad102e65),
          ],
          stops: [0, .42, .73, 1],
        ).createShader(sphere),
    );

    // 7. 底部次表面散射反光 + 左上玻璃折射月牙高光
    final bottomBounce = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.19, 0.92),
        radius: 0.38,
        colors: [
          const Color(0xffa9f3ff).withValues(alpha: 0.42 + breath01 * 0.14),
          const Color(0xffa9f3ff).withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: baseRadius));
    canvas.drawPath(orbPath, bottomBounce);

    final specularCenter = Offset(
      center.dx - baseRadius * 0.34,
      center.dy - baseRadius * 0.36,
    );
    canvas.save();
    canvas.translate(specularCenter.dx, specularCenter.dy);
    canvas.rotate(-0.62);
    final specularPaint = Paint()
      ..shader =
          RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.86),
              Colors.white.withValues(alpha: 0.24),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(
            Rect.fromCenter(
              center: Offset.zero,
              width: baseRadius * 0.92,
              height: baseRadius * 0.44,
            ),
          );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: baseRadius * 0.92,
        height: baseRadius * 0.44,
      ),
      specularPaint,
    );
    canvas.restore();

    // 8. 柔光内菲涅尔环（通透玻璃球壳质感，避免生硬切边）
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = compact ? 1.2 : baseRadius * 0.075
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        compact ? 0.8 : baseRadius * 0.055,
      )
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.82),
          brandCyan.withValues(alpha: 0.42),
          Colors.white.withValues(alpha: 0.56),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: baseRadius));
    canvas.drawPath(orbPath, rimPaint);

    canvas.restore();
  }

  Path _organicOrbPath(
    Offset center,
    double radius,
    double tau,
    double morphAmp,
  ) {
    if (morphAmp <= 0) {
      return Path()..addOval(Rect.fromCircle(center: center, radius: radius));
    }
    const samples = 48;
    final points = <Offset>[];
    for (var i = 0; i < samples; i++) {
      final theta = (i / samples) * math.pi * 2;
      final wobble =
          math.sin(theta * 2 + tau * 2) * 0.52 +
          math.cos(theta * 3 - tau * 3) * 0.30 +
          math.sin(theta * 4 + tau) * 0.18;
      final r = radius * (1 + wobble * morphAmp);
      points.add(
        Offset(
          center.dx + r * math.cos(theta),
          center.dy + r * math.sin(theta),
        ),
      );
    }
    final path = Path();
    for (var i = 0; i < samples; i++) {
      final current = points[i];
      final next = points[(i + 1) % samples];
      final mid = Offset(
        (current.dx + next.dx) * 0.5,
        (current.dy + next.dy) * 0.5,
      );
      if (i == 0) {
        final prev = points[samples - 1];
        path.moveTo((prev.dx + current.dx) * 0.5, (prev.dy + current.dy) * 0.5);
      }
      path.quadraticBezierTo(current.dx, current.dy, mid.dx, mid.dy);
    }
    path.close();
    return path;
  }

  void _drawFold(
    Canvas canvas,
    Offset center,
    double radius,
    double tilt,
    double tide,
    List<Color> colors,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);
    canvas.scale(radius, radius);
    // 不同曲率的上下缘在腰部收窄，亮缘随波峰翻折并在球壳两端隐去。
    final crest = -.82 + .23 * tide;
    final trough = .92 + .19 * tide;
    final fold = Path()
      ..moveTo(-1.08, .14)
      ..cubicTo(-.48, crest, .27, trough, 1.08, -.18)
      ..cubicTo(.42, trough + .50, -.26, crest + .06, -1.08, .35)
      ..close();
    canvas.drawPath(
      fold,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
          stops: const [0, .22, .53, .71, 1],
        ).createShader(const Rect.fromLTRB(-1, -.42, 1, .52)),
    );
    // 在弯折表面形成窄的折射亮缘，端部和丝带背光面渐隐。
    if (radius > 18) {
      final lip = Path()
        ..moveTo(-1.08, .14)
        ..cubicTo(-.48, crest, .27, trough, 1.08, -.18)
        ..cubicTo(.27, trough + .11, -.48, crest + .02, -1.08, .14)
        ..close();
      canvas.drawPath(
        lip,
        Paint()
          ..shader = const LinearGradient(
            colors: [
              Color(0x009bdef3),
              Color(0x88baf3ff),
              Color(0xd6f1fbff),
              Color(0x00b8edff),
            ],
            stops: [0, .34, .63, 1],
          ).createShader(const Rect.fromLTRB(-1, -.5, 1, .5)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiquidAgentOrbPainter oldDelegate) =>
      oldDelegate.motion != motion ||
      oldDelegate.pulse != pulse ||
      oldDelegate.phase != phase ||
      oldDelegate.accent != accent ||
      oldDelegate.brandCyan != brandCyan ||
      oldDelegate.deepSpace != deepSpace;
}

class AgentDecisionStatus extends StatelessWidget {
  const AgentDecisionStatus({
    super.key,
    required this.label,
    this.success = false,
    this.actionLabel,
    this.onAction,
  });

  final String label;
  final bool success;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final foreground = success ? tokens.success : tokens.muted;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: success ? tokens.successSurface : tokens.surfaceGlass,
        borderRadius: TianlaiRadii.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              if (success) ...[
                Icon(Icons.check_rounded, size: 18, color: foreground),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(label, style: TextStyle(color: foreground)),
                ),
              ),
              if (onAction != null)
                TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ),
        ),
      ),
    );
  }
}

class AgentComposer extends StatelessWidget {
  const AgentComposer({
    super.key,
    required this.controller,
    required this.onCapture,
    required this.onVoice,
    required this.onSend,
    this.onCancel,
    this.focusNode,
    this.onChanged,
    this.hint = '想说些什么？',
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final VoidCallback onCapture;
  final VoidCallback onVoice;
  final VoidCallback onSend;
  final VoidCallback? onCancel;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 6, 20, 10),
      child: TianlaiGlassCard(
        padding: const EdgeInsets.all(6),
        borderRadius: BorderRadius.circular(28),
        color: tokens.surfaceInput,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: '添加照片、原音或文件',
              onPressed: onCancel == null ? onCapture : null,
              icon: const Icon(Icons.add_rounded),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                enabled: onCancel == null,
                onChanged: onChanged,
                minLines: 1,
                maxLines: MediaQuery.textScalerOf(context).scale(16) > 22
                    ? 2
                    : 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  if (onCancel == null && controller.text.trim().isNotEmpty) {
                    onSend();
                  }
                },
                decoration: InputDecoration(
                  hintText: hint,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder(
              valueListenable: controller,
              builder: (context, value, _) {
                final sending = value.text.trim().isNotEmpty;
                final cancel = onCancel;
                return AnimatedContainer(
                  width: sending && cancel == null ? 56 : 48,
                  height: 48,
                  duration: tianlaiMotionDuration(
                    context,
                    duration: const Duration(milliseconds: 280),
                  ),
                  curve: TianlaiMotion.curve,
                  decoration: BoxDecoration(
                    color: tokens.accent,
                    borderRadius: sending && cancel == null
                        ? TianlaiRadii.control
                        : TianlaiRadii.pill,
                  ),
                  child: IconButton(
                    tooltip: cancel != null
                        ? '取消回复'
                        : sending
                        ? '发送'
                        : '语音输入',
                    onPressed: cancel ?? (sending ? onSend : onVoice),
                    color: tokens.onAccent,
                    icon: Icon(
                      cancel != null
                          ? Icons.stop_rounded
                          : sending
                          ? Icons.arrow_upward_rounded
                          : Icons.mic_none_rounded,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

enum _CaptureChoice { photo, audio, file, audioDrafts }

Future<void> openAgentCapture(
  BuildContext context,
  RecordRepository repository,
) async {
  final pendingCount = repository.recordings.pending().then(
    (drafts) => drafts.length,
    onError: (Object _) => 0,
  );
  final choice = await showModalBottomSheet<_CaptureChoice>(
    context: context,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('保存到本机手札')),
            FutureBuilder<int>(
              future: pendingCount,
              builder: (context, snapshot) {
                final count = snapshot.data ?? 0;
                if (count == 0) return const SizedBox.shrink();
                return ListTile(
                  leading: const Icon(Icons.drafts_outlined),
                  title: const Text('继续原音草稿'),
                  subtitle: Text('$count 份待处理的本机草稿'),
                  onTap: () =>
                      Navigator.pop(context, _CaptureChoice.audioDrafts),
                );
              },
            ),
            for (final (choice, icon, label) in const [
              (_CaptureChoice.photo, Icons.photo_outlined, '选择照片'),
              (_CaptureChoice.audio, Icons.mic_none_rounded, '录原音'),
              (_CaptureChoice.file, Icons.attach_file_rounded, '选择文件'),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(context, choice),
              ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == _CaptureChoice.audioDrafts) {
    await openRecordingDrafts(context, repository);
    return;
  }
  if (choice == _CaptureChoice.audio) {
    await openRecording(context, repository);
    return;
  }
  try {
    final picked = await AttachmentDevice.pick(
      choice == _CaptureChoice.photo
          ? AttachmentKind.image
          : AttachmentKind.file,
    );
    if (picked == null) return;
    final attachment = await repository.attachments.registerCopied(
      id: picked.id,
      filePath: picked.path,
      kind: picked.kind,
      mime: picked.mime,
      displayName: picked.displayName,
      width: picked.width,
      height: picked.height,
      durationMs: picked.durationMs,
    );
    const scope = 'new:independent';
    final existing = await repository.readDraft(scope);
    final draft =
        existing ??
        RecordDraft(
          id: const Uuid().v4(),
          scope: scope,
          kind: DraftKind.create,
          entryId: const Uuid().v4(),
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          allowAi: false,
          forXiaotong: false,
        );
    final updated = draft.withAttachments([
      ...draft.attachmentIds,
      attachment.id,
    ]);
    await repository.saveDraft(updated);
    if (context.mounted) {
      await openRecordEditor(context, repository, recoveredDraft: updated);
    }
  } catch (error) {
    if (context.mounted) showFailure(context, error);
  }
}

Future<String?> openAgentVoice(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _AgentVoiceScreen(),
      ),
    );

class _AgentVoiceScreen extends StatefulWidget {
  const _AgentVoiceScreen();

  @override
  State<_AgentVoiceScreen> createState() => _AgentVoiceScreenState();
}

class _AgentVoiceScreenState extends State<_AgentVoiceScreen> {
  static const _speech = MethodChannel('app.yanzhen.tianlai/local_speech');
  bool _listening = false;
  bool _waiting = true;
  bool _systemAvailable = false;
  bool _offerSystem = false;
  bool get _current => mounted && ModalRoute.of(context)?.isCurrent == true;
  String? _transcript;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _listen();
    });
  }

  void _keyboard() {
    if (_current) Navigator.pop(context, '');
  }

  Future<void> _listen() async {
    try {
      final options = await _speech.invokeMapMethod<String, bool>(
        'dictationOptions',
      );
      if (!_current) return;
      _systemAvailable = options?['system'] == true;
      if (options?['local'] != true) {
        if (!_systemAvailable) return _keyboard();
        setState(() {
          _waiting = false;
          _offerSystem = true;
        });
        return;
      }
      final allowed = await const MethodChannel(
        'app.yanzhen.tianlai/recording',
      ).invokeMethod<bool>('requestPermission');
      if (!_current) return;
      if (allowed != true) return _keyboard();
      await _recognize(system: false);
    } on PlatformException {
      _keyboard();
    } on MissingPluginException {
      _keyboard();
    }
  }

  Future<void> _recognize({required bool system}) async {
    if (!_current || (system && (!_offerSystem || _waiting))) return;
    setState(() {
      _waiting = true;
      _offerSystem = false;
      _listening = !system;
      _error = null;
    });
    try {
      final text = (await _speech.invokeMethod<String>(
        system ? 'systemDictate' : 'dictate',
      ))?.trim();
      if (!_current) return;
      if (text != null && text.isNotEmpty) {
        _transcript = text;
      } else if (system && text == null) {
        return _keyboard();
      } else {
        _error = '没听清，请再说一次';
      }
    } on PlatformException catch (error) {
      if (system && error.code == 'unavailable') return _keyboard();
      _error = '这次没听清，请再试一次';
    } on MissingPluginException {
      return _keyboard();
    } finally {
      if (_current) {
        setState(() {
          _waiting = false;
          _listening = false;
          _offerSystem = _error != null && _systemAvailable;
        });
      }
    }
  }

  @override
  void dispose() {
    if (_listening) {
      unawaited(
        _speech.invokeMethod<void>('stopDictation').catchError((Object error) {
          debugPrint('Unable to end dictation: ${error.runtimeType}');
        }),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.deepsea,
    appBar: AppBar(
      automaticallyImplyLeading: false,
      actions: [
        IconButton(
          tooltip: '关闭语音',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    ),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: (constraints.maxWidth - 48).clamp(0, double.infinity),
              minHeight: (constraints.maxHeight - 40).clamp(0, double.infinity),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                AgentOrb(
                  size: 176,
                  phase: _listening
                      ? AgentOrbPhase.listening
                      : AgentOrbPhase.idle,
                ),
                const SizedBox(height: 24),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _offerSystem
                        ? (_error == null
                              ? '由手机系统识别语音，可能需要联网。'
                              : '这次没听清。可用系统听写，可能需要联网。')
                        : _error ??
                              _transcript ??
                              (_listening
                                  ? AgentOrbPhase.listening.label
                                  : '正在准备听写…'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 24),
                if (_transcript != null)
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _transcript),
                    child: const Text('完成'),
                  )
                else if (!_waiting)
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 16,
                    children: [
                      TextButton(
                        onPressed: _keyboard,
                        child: const Text('改用键盘'),
                      ),
                      FilledButton(
                        onPressed: () => _recognize(system: _offerSystem),
                        child: Text(_offerSystem ? '使用系统听写' : '再说一次'),
                      ),
                    ],
                  )
                else if (_listening)
                  TextButton(onPressed: _keyboard, child: const Text('改用键盘')),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
