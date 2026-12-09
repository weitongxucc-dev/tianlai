import 'dart:async';
import 'dart:math' as math;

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
  idle('', 12000),
  listening('正在听', 5200),
  thinking('正在思考', 6800),
  replying('正在回应', 4200),
  executing('正在处理任务', 6000);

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

class _AgentOrbState extends State<AgentOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(vsync: this);
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce =
        tianlaiReduceMotionOf(context) || !TickerMode.valuesOf(context).enabled;
    _updateMotion();
  }

  @override
  void didUpdateWidget(AgentOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase || oldWidget.size != widget.size) {
      _updateMotion();
    }
  }

  void _updateMotion() {
    _motion.stop();
    if (_reduce || (widget.size <= 24 && widget.phase == AgentOrbPhase.idle)) {
      _motion.value = 0.22;
      return;
    }
    _motion.repeat(period: Duration(milliseconds: widget.phase.period));
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final isStatic =
        _reduce || (widget.size <= 24 && widget.phase == AgentOrbPhase.idle);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: isStatic
              ? CustomPaint(
                  size: Size.square(widget.size),
                  painter: _LiquidAgentOrbPainter(
                    progress: 0.22,
                    phase: widget.phase,
                    accent: tokens.accent,
                    brandCyan: tokens.brandCyan,
                    deepSpace: tokens.space == TianlaiVisualSpace.deepsea,
                  ),
                )
              : AnimatedBuilder(
                  animation: _motion,
                  builder: (context, _) => CustomPaint(
                    size: Size.square(widget.size),
                    painter: _LiquidAgentOrbPainter(
                      progress: _motion.value,
                      phase: widget.phase,
                      accent: tokens.accent,
                      brandCyan: tokens.brandCyan,
                      deepSpace: tokens.space == TianlaiVisualSpace.deepsea,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// 60fps 实时液态流动光球：有机呼吸轮廓 + 多相交融流体光团 + 丝绸流光带 + 玻璃折射高光。
class _LiquidAgentOrbPainter extends CustomPainter {
  const _LiquidAgentOrbPainter({
    required this.progress,
    required this.phase,
    required this.accent,
    required this.brandCyan,
    required this.deepSpace,
  });

  final double progress;
  final AgentOrbPhase phase;
  final Color accent;
  final Color brandCyan;
  final bool deepSpace;

  @override
  void paint(Canvas canvas, Size size) {
    final d = math.min(size.width, size.height);
    if (d <= 0) return;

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
            AgentOrbPhase.idle => -d * 0.028 * math.sin(tau * 2.0),
            AgentOrbPhase.listening => -d * 0.018 * math.sin(tau * 3.0),
            AgentOrbPhase.thinking => -d * 0.020 * math.cos(tau * 2.0),
            AgentOrbPhase.replying => -d * 0.022 * math.sin(tau * 4.0),
            AgentOrbPhase.executing => -d * 0.020 * math.sin(tau * 2.0),
          };

    final center = Offset(size.width / 2, size.height / 2 + floatY);
    final baseRadius = d * (compact ? 0.44 : 0.375) * (1 + breath * scaleAmp);

    // 2. 底部与外围环境呼吸光晕（让光球悬浮发光，消除死边缘）
    if (!compact) {
      final auraAlpha = (deepSpace ? 0.36 : 0.24) + breath01 * 0.16;
      final auraPaint = Paint()
        ..shader = RadialGradient(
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

      // 倾听态：双层错相声波涟漪
      if (phase == AgentOrbPhase.listening) {
        for (var i = 0; i < 2; i++) {
          final wave = (progress * 2 + i * 0.5) % 1.0;
          final ringRadius = baseRadius * (1.02 + wave * 0.42);
          final ringPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.8 - wave * 1.2).clamp(0.6, 2.0)
            ..color = brandCyan.withValues(alpha: (1 - wave) * 0.52);
          canvas.drawCircle(center, ringRadius, ringPaint);
        }
      }

      // 思考 / 任务执行态：外部细柔流光轨道弧
      if (phase == AgentOrbPhase.thinking || phase == AgentOrbPhase.executing) {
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
        radius: 1.12,
        colors: deepSpace
            ? const [
                Color(0xffb8f2ff),
                Color(0xff38b6ec),
                Color(0xff1768c7),
                Color(0xff0b2f6e),
              ]
            : const [
                Color(0xffeaf9ff),
                Color(0xff7ed8f8),
                Color(0xff2790e2),
                Color(0xff134ea8),
              ],
        stops: const [0.0, 0.36, 0.74, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: baseRadius * 1.1));
    canvas.drawPath(orbPath, basePaint);

    // 5. 四团多相交融液态光团（Lissajous 流体轨迹 + 柔焦融合）
    final blurSigma = compact ? d * 0.09 : baseRadius * 0.34;
    void drawBlob({
      required Offset offset,
      required double radius,
      required Color color,
      BlendMode blend = BlendMode.srcOver,
    }) {
      final paint = Paint()
        ..color = color
        ..blendMode = blend
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma);
      canvas.drawCircle(center + offset, radius, paint);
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
      color: Colors.white.withValues(alpha: 0.64 + breath01 * 0.18),
      blend: BlendMode.screen,
    );

    // 6. 两条球腔内蜿蜒流动的丝绸光带（呼应 v3 水润丝带美学）
    if (!compact) {
      _drawFlowRibbon(
        canvas,
        center,
        baseRadius,
        angle: flow * 0.5,
        phaseShift: 0.0,
        color: Colors.white.withValues(alpha: 0.46),
        width: baseRadius * 0.24,
        blur: baseRadius * 0.14,
      );
      _drawFlowRibbon(
        canvas,
        center,
        baseRadius,
        angle: -flow * 0.5 + 1.4,
        phaseShift: 1.7,
        color: const Color(0xff80f2ff).withValues(alpha: 0.42),
        width: baseRadius * 0.20,
        blur: baseRadius * 0.16,
      );
    }

    // 7. 底部次表面散射反光 + 左上玻璃折射月牙高光
    final bottomBounce = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.35, 0.78),
        radius: 0.78,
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
      ..shader = RadialGradient(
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
        Offset(center.dx + r * math.cos(theta), center.dy + r * math.sin(theta)),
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
        path.moveTo(
          (prev.dx + current.dx) * 0.5,
          (prev.dy + current.dy) * 0.5,
        );
      }
      path.quadraticBezierTo(current.dx, current.dy, mid.dx, mid.dy);
    }
    path.close();
    return path;
  }

  void _drawFlowRibbon(
    Canvas canvas,
    Offset center,
    double radius, {
    required double angle,
    required double phaseShift,
    required Color color,
    required double width,
    required double blur,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    final wave = math.sin(angle * 2 + phaseShift) * radius * 0.34;
    final ribbon = Path()
      ..moveTo(-radius * 1.15, wave * 0.5)
      ..cubicTo(
        -radius * 0.45,
        -radius * 0.65 + wave,
        radius * 0.45,
        radius * 0.65 - wave,
        radius * 1.15,
        -wave * 0.5,
      );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = color
      ..blendMode = BlendMode.screen
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    canvas.drawPath(ribbon, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiquidAgentOrbPainter oldDelegate) =>
      oldDelegate.progress != progress ||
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
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final VoidCallback onCapture;
  final VoidCallback onVoice;
  final VoidCallback onSend;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 6, 20, 10),
      child: TianlaiGlassCard(
        padding: const EdgeInsets.all(6),
        borderRadius: TianlaiRadii.pill,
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
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  if (onCancel == null && controller.text.trim().isNotEmpty) {
                    onSend();
                  }
                },
                decoration: const InputDecoration(
                  hintText: '想说些什么？',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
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

Future<void> openAgentCapture(
  BuildContext context,
  RecordRepository repository,
) async {
  final choice = await showModalBottomSheet<AttachmentKind>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('保存到本机手札')),
          for (final (kind, icon, label) in const [
            (AttachmentKind.image, Icons.photo_outlined, '选择照片'),
            (AttachmentKind.audio, Icons.mic_none_rounded, '录原音'),
            (AttachmentKind.file, Icons.attach_file_rounded, '选择文件'),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.pop(context, kind),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == AttachmentKind.audio) {
    await openRecording(context, repository);
    return;
  }
  try {
    final picked = await AttachmentDevice.pick(choice);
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
  String? _transcript;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _listen();
    });
  }

  Future<void> _listen() async {
    try {
      final allowed = await const MethodChannel(
        'app.yanzhen.tianlai/recording',
      ).invokeMethod<bool>('requestPermission');
      if (!mounted) return;
      if (allowed != true) {
        setState(() => _error = '未允许使用麦克风，可以改用键盘。');
        return;
      }
      setState(() => _listening = true);
      final text = (await _speech.invokeMethod<String>('dictate'))?.trim();
      if (!mounted) return;
      setState(() {
        _transcript = text;
        if (text == null || text.isEmpty) _error = '没有识别到文字，可以改用键盘。';
      });
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? '听写未完成，可以改用键盘。');
    } on MissingPluginException {
      if (mounted) setState(() => _error = '此设备未提供离线听写，可以改用键盘。');
    } finally {
      if (mounted) {
        setState(() {
          _waiting = false;
          _listening = false;
        });
      }
    }
  }

  @override
  void dispose() {
    if (_listening) {
      unawaited(_speech.invokeMethod<void>('stop').catchError((Object _) {}));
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
                    _error ??
                        _transcript ??
                        (_listening
                            ? AgentOrbPhase.listening.label
                            : '正在打开麦克风'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _waiting
                      ? null
                      : () => Navigator.pop(
                          context,
                          _error == null ? _transcript : '',
                        ),
                  child: Text(_error == null ? '完成' : '改用键盘'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
