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
  idle('', 3800),
  listening('正在听', 1500),
  thinking('正在思考', 4500),
  replying('正在回应', 1100),
  executing('正在处理任务', 2200);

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
    _motion.value = 0;
    if (!_reduce && (widget.size > 24 || widget.phase != AgentOrbPhase.idle)) {
      _motion.repeat(period: Duration(milliseconds: widget.phase.period));
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(colors: [tokens.brandCyan, tokens.accent]),
      ),
      child: SizedBox.square(dimension: widget.size),
    );
    final image = ClipOval(
      child: Transform.scale(
        scale: 2.02,
        child: Image.asset(
          TianlaiVisualAssets.agentOrb,
          fit: BoxFit.cover,
          width: widget.size,
          height: widget.size,
          excludeFromSemantics: true,
          frameBuilder: (_, child, frame, _) =>
              frame == null ? placeholder : child,
          errorBuilder: (_, _, _) => placeholder,
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child:
            _reduce || (widget.size <= 24 && widget.phase == AgentOrbPhase.idle)
            ? image
            : AnimatedBuilder(
                animation: _motion,
                child: image,
                builder: (context, child) {
                  final t = _motion.value;
                  final wave = (1 - math.cos(t * math.pi * 2)) / 2;
                  return switch (widget.phase) {
                    AgentOrbPhase.idle => Transform.translate(
                      offset: Offset(0, -4 * wave),
                      child: child,
                    ),
                    AgentOrbPhase.thinking => Transform.rotate(
                      angle: t * math.pi * 2,
                      child: child,
                    ),
                    AgentOrbPhase.replying => Transform.scale(
                      scale: 1 + wave * .055,
                      child: child,
                    ),
                    AgentOrbPhase.executing => Transform.scale(
                      scale: 1 + wave * .035,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: tokens.brandCyan.withValues(
                                alpha: .12 + .22 * wave,
                              ),
                              blurRadius: 20,
                              spreadRadius: 5 * wave,
                            ),
                          ],
                        ),
                        child: child,
                      ),
                    ),
                    AgentOrbPhase.listening => Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        Transform.scale(
                          scale: 1 + t * .18,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: tokens.brandCyan.withValues(
                                  alpha: .65 * (1 - t),
                                ),
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                        child!,
                      ],
                    ),
                  };
                },
              ),
      ),
    );
  }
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
