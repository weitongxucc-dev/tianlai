import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tianlai_music/tianlai_music.dart';
import 'package:uuid/uuid.dart';

import '../ui/app_theme.dart';
import 'record.dart';
import 'record_repository.dart';

/// 底部工具条请求切换至原音或照片捕捉时的返回值。
enum DeepSeaCaptureHandoff { voice, photo }

/// 打开全屏无框深海书写面：
/// - 零嵌套方框、零括号解释、顶部以迷你活态唱片表达歌曲播放/暂停状态；
/// - 写文字时音乐自然保持播放，输入即实时落本机草稿；
/// - 点底部麦克风/图片时先保留草稿并交给宿主进入原音录制或照片编辑。
Future<({RecordEntry? entry, DeepSeaCaptureHandoff? handoff})>
openDeepSeaSongCapture(
  BuildContext context,
  RecordRepository repository, {
  required SongSnapshot song,
  MusicSession? session,
}) async {
  final scope = 'deepsea:${song.id}';
  try {
    final recovered = await repository.readDraft(scope);
    final draft =
        recovered ??
        RecordDraft(
          id: const Uuid().v4(),
          scope: scope,
          kind: DraftKind.create,
          entryId: const Uuid().v4(),
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          song: song,
        );
    if (!context.mounted) return (entry: null, handoff: null);
    final result = await Navigator.of(context)
        .push<({RecordEntry? entry, DeepSeaCaptureHandoff? handoff})>(
          PageRouteBuilder(
            opaque: false,
            barrierColor: Colors.black.withValues(alpha: 0.45),
            transitionDuration: tianlaiMotionDuration(
              context,
              duration: TianlaiMotion.emphasized,
            ),
            reverseTransitionDuration: tianlaiMotionDuration(
              context,
              duration: TianlaiMotion.standard,
            ),
            pageBuilder: (_, _, _) => DeepSeaSongCaptureSheet(
              repository: repository,
              initial: draft,
              session: session,
            ),
            transitionsBuilder: (context, animation, _, child) {
              if (tianlaiReduceMotionOf(context)) return child;
              final curved = CurvedAnimation(
                parent: animation,
                curve: TianlaiMotion.curve,
              );
              return FadeTransition(
                opacity: curved,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.06),
                    end: Offset.zero,
                  ).animate(curved),
                  child: child,
                ),
              );
            },
          ),
        );
    return result ?? (entry: null, handoff: null);
  } catch (error) {
    if (context.mounted) showFailure(context, error);
    return (entry: null, handoff: null);
  }
}

class DeepSeaSongCaptureSheet extends StatefulWidget {
  const DeepSeaSongCaptureSheet({
    super.key,
    required this.repository,
    required this.initial,
    this.session,
  });

  final RecordRepository repository;
  final RecordDraft initial;
  final MusicSession? session;

  @override
  State<DeepSeaSongCaptureSheet> createState() =>
      _DeepSeaSongCaptureSheetState();
}

class _DeepSeaSongCaptureSheetState extends State<DeepSeaSongCaptureSheet>
    with SingleTickerProviderStateMixin {
  late RecordDraft _draft;
  late final TextEditingController _body;
  late final AnimationController _vinylController;
  Future<void> _draftWrites = Future.value();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    _body = TextEditingController(text: _draft.body)..addListener(_onChanged);
    _vinylController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
    widget.session?.addListener(_syncVinyl);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncVinyl();
  }

  void _syncVinyl() {
    if (!mounted) return;
    final playing = widget.session?.playback.playing == true;
    final reduced = tianlaiReduceMotionOf(context);
    if (playing && !reduced) {
      if (!_vinylController.isAnimating) _vinylController.repeat();
    } else {
      if (_vinylController.isAnimating) _vinylController.stop();
    }
  }

  @override
  void dispose() {
    widget.session?.removeListener(_syncVinyl);
    _vinylController.dispose();
    _body.dispose();
    super.dispose();
  }

  void _onChanged() {
    _draft = _draft.withContent(
      title: _draft.title,
      body: _body.text,
      forXiaotong: _draft.forXiaotong,
      allowAi: _draft.allowAi,
      occurredAt: _draft.occurredAt,
    );
    final snapshot = _draft;
    _draftWrites = _draftWrites.then(
      (_) => widget.repository.saveDraft(snapshot),
    );
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (_saving) return;
    final trimmed = _body.text.trim();
    if (trimmed.isEmpty) {
      Navigator.of(context).pop((entry: null, handoff: null));
      return;
    }
    setState(() => _saving = true);
    try {
      await _draftWrites;
      final saved = await widget.repository.save(_draft);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop((entry: saved, handoff: null));
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showFailure(context, error);
      }
    }
  }

  Future<void> _handoff(DeepSeaCaptureHandoff target) async {
    await _draftWrites;
    if (!mounted) return;
    Navigator.of(context).pop((entry: null, handoff: target));
  }

  Future<void> _togglePlayback() async {
    final session = widget.session;
    if (session == null) return;
    HapticFeedback.selectionClick();
    await session.toggle();
    _syncVinyl();
  }

  String _formatPosition(int? ms) {
    if (ms == null || ms < 0) return '';
    final totalSec = ms ~/ 1000;
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final deepTheme = buildTheme(space: TianlaiVisualSpace.deepsea);
    final tokens = deepTheme.extension<TianlaiThemeTokens>()!;
    final text = deepTheme.textTheme;
    final song = _draft.song;
    final positionText = _formatPosition(song?.positionMs);

    return Theme(
      data: deepTheme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xdb08162a),
                  Color(0xf7050e1c),
                  Color(0xff040c18),
                ],
                stops: [0.0, 0.34, 1.0],
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: TianlaiRadii.pill,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            button: widget.session != null,
                            label: song == null
                                ? '当前歌曲'
                                : '切换 ${song.title} 播放状态',
                            child: InkWell(
                              borderRadius: TianlaiRadii.control,
                              onTap: widget.session == null
                                  ? null
                                  : _togglePlayback,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    AnimatedBuilder(
                                      animation: _vinylController,
                                      builder: (_, child) => Transform.rotate(
                                        angle:
                                            _vinylController.value *
                                            math.pi *
                                            2,
                                        child: child,
                                      ),
                                      child: SizedBox(
                                        width: 38,
                                        height: 38,
                                        child: Image.asset(
                                          TianlaiVisualAssets.musicVinylDisc,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, _, _) => Container(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: tokens.surfaceRaised,
                                            ),
                                            child: Icon(
                                              Icons.album_outlined,
                                              size: 20,
                                              color: tokens.accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            song?.title ?? '听歌记录',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: text.titleMedium?.copyWith(
                                              color: tokens.ink,
                                              fontSize: 15,
                                            ),
                                          ),
                                          if (positionText.isNotEmpty)
                                            Text(
                                              positionText,
                                              style: numerals(
                                                text.bodySmall?.copyWith(
                                                      color: tokens.muted,
                                                      fontSize: 11.5,
                                                    ) ??
                                                    TextStyle(
                                                      fontSize: 11.5,
                                                      color: tokens.muted,
                                                    ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(
                            context,
                          ).pop((entry: null, handoff: null)),
                          icon: Icon(
                            Icons.close_rounded,
                            color: tokens.muted,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: TextField(
                        key: const Key('deepsea-capture-input'),
                        controller: _body,
                        autofocus: true,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        cursorColor: tokens.accent,
                        style: text.bodyLarge?.copyWith(
                          color: tokens.ink,
                          fontSize: 17,
                          height: 1.75,
                        ),
                        decoration: InputDecoration(
                          hintText: '此刻的想法',
                          hintStyle: text.bodyLarge?.copyWith(
                            color: tokens.muted.withValues(alpha: 0.45),
                            fontSize: 17,
                            height: 1.75,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.line),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        IconButton(
                          tooltip: '录原音',
                          onPressed: _saving
                              ? null
                              : () => _handoff(DeepSeaCaptureHandoff.voice),
                          icon: Icon(
                            Icons.mic_none_rounded,
                            color: tokens.ink.withValues(alpha: 0.85),
                            size: 22,
                          ),
                        ),
                        IconButton(
                          tooltip: '加照片',
                          onPressed: _saving
                              ? null
                              : () => _handoff(DeepSeaCaptureHandoff.photo),
                          icon: Icon(
                            Icons.image_outlined,
                            color: tokens.ink.withValues(alpha: 0.85),
                            size: 22,
                          ),
                        ),
                        const Spacer(),
                        TianlaiSpatialTap(
                          onTap: _saving ? null : _save,
                          borderRadius: TianlaiRadii.pill,
                          child: Semantics(
                            button: true,
                            label: '保存记录',
                            child: Tooltip(
                              message: '保存记录',
                              child: Container(
                                key: const Key('deepsea-capture-save'),
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _saving
                                      ? tokens.ink.withValues(alpha: 0.5)
                                      : tokens.ink,
                                ),
                                child: _saving
                                    ? Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: tokens.surface,
                                        ),
                                      )
                                    : Icon(
                                        Icons.check_rounded,
                                        color: tokens.surface,
                                        size: 22,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
