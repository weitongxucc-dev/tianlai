import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tianlai_ui/tianlai_ui.dart';

import 'lyrics.dart';
import 'music_widgets.dart';
import 'music_session.dart';
import 'song.dart';

/// 进出播放器的统一转场：280–360ms 淡入上滑；减少动效时立即切换。
PageRoute<void> musicPlayerRoute(BuildContext context, WidgetBuilder builder) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  final duration = reduce ? Duration.zero : const Duration(milliseconds: 320);
  return PageRouteBuilder<void>(
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (context, animation, secondary, child) {
      if (reduce) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .035),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// 低饱和矩阵：播放器背景只留封面的气质，不抢主视觉。
List<double> _desaturation(double strength) {
  const lumR = .213;
  const lumG = .715;
  const lumB = .072;
  return <double>[
    lumR * (1 - strength) + strength,
    lumG * (1 - strength),
    lumB * (1 - strength),
    0,
    0,
    lumR * (1 - strength),
    lumG * (1 - strength) + strength,
    lumB * (1 - strength),
    0,
    0,
    lumR * (1 - strength),
    lumG * (1 - strength),
    lumB * (1 - strength) + strength,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
}

const _blueHourBackdrop = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xff1e2a5a), Color(0xff0a1325), Color(0xff060e20)],
    stops: [0, .56, 1],
  ),
);

ThemeData _blueHourPlayerTheme(ThemeData source) {
  final scheme = const ColorScheme.dark().copyWith(
    primary: const Color(0xffb8c4fe),
    onPrimary: const Color(0xff14204b),
    primaryContainer: const Color(0xff1e2a5a),
    onPrimaryContainer: const Color(0xffdae2fc),
    surface: const Color(0xff0a1325),
    onSurface: const Color(0xffdae2fc),
    surfaceContainerLowest: const Color(0xff060e20),
    surfaceContainerLow: const Color(0xff0a1325),
    surfaceContainer: const Color(0xff0f1b32),
    surfaceContainerHigh: const Color(0xff131b2e),
    surfaceContainerHighest: const Color(0xff131b2e),
    onSurfaceVariant: const Color(0xffc6c5d0),
    outline: const Color(0xff45464f),
    outlineVariant: const Color(0xff45464f),
    error: const Color(0xffffb4ab),
    onError: const Color(0xff690005),
    surfaceTint: Colors.transparent,
  );
  return source.copyWith(
    brightness: Brightness.dark,
    colorScheme: scheme,
    iconTheme: source.iconTheme.copyWith(color: scheme.onSurface),
    primaryIconTheme: source.primaryIconTheme.copyWith(color: scheme.onSurface),
    textTheme: source.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    ),
  );
}

/// 封面光晕背景：封面放大模糊 + 去饱和，再压一层 Blue Hour 深色声场。
class CoverBackdrop extends StatefulWidget {
  const CoverBackdrop({super.key, this.cover});
  final File? cover;

  @override
  State<CoverBackdrop> createState() => _CoverBackdropState();
}

class _CoverBackdropState extends State<CoverBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final file = widget.cover;
    if (reducedMotion) {
      return DecoratedBox(
        decoration: _blueHourBackdrop,
        child: file == null
            ? const SizedBox.expand()
            : ColorFiltered(
                colorFilter: ColorFilter.matrix(_desaturation(.45)),
                child: Image.file(
                  file,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
      );
    }
    return DecoratedBox(
      decoration: _blueHourBackdrop,
      child: file == null
          ? const SizedBox.expand()
          : AnimatedBuilder(
              animation: _drift,
              builder: (context, child) {
                final phase = reducedMotion ? 0.0 : _drift.value * math.pi * 2;
                return Transform.scale(
                  scale: reducedMotion ? 1.0 : 1.08,
                  child: Transform.translate(
                    offset: reducedMotion
                        ? Offset.zero
                        : Offset(math.sin(phase) * 7, math.cos(phase) * 4),
                    child: child,
                  ),
                );
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 44, sigmaY: 44),
                    child: ColorFiltered(
                      colorFilter: ColorFilter.matrix(_desaturation(.45)),
                      child: Image.file(
                        file,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x8f1e2a5a),
                          Color(0xd90a1325),
                          Color(0xf5060e20),
                        ],
                        stops: [0, .58, 1],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class MusicPlayerScreen extends StatefulWidget {
  const MusicPlayerScreen({
    super.key,
    required this.session,
    required this.onCreateRecord,
    required this.recordsBuilder,
  });

  final MusicSession session;
  final ValueChanged<SongReference> onCreateRecord;
  final Widget Function(BuildContext, SongReference) recordsBuilder;

  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen> {
  final PageController _pages = PageController(initialPage: 1);
  int _page = 1;
  ({String songId, double value})? _drag;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _lyrics(String songId) async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['lrc', 'txt'],
      );
      if (picked == null) {
        widget.session.inform('已取消选择歌词');
        return;
      }
      final path = picked.path;
      if (path == null) {
        widget.session.reportFailure('无法读取歌词路径，请先保存到本机');
        return;
      }
      await widget.session.addLyrics(songId, File(path));
    } on PlatformException catch (error) {
      widget.session.reportFailure('无法选择歌词：${error.message ?? error.code}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.brightness == Brightness.dark) return _buildPlayer(context);
    return Theme(
      data: _blueHourPlayerTheme(theme),
      child: Builder(builder: _buildPlayer),
    );
  }

  Widget _buildPlayer(BuildContext context) => Scaffold(
    body: AnimatedBuilder(
      animation: widget.session,
      builder: (context, _) {
        final session = widget.session;
        final current = session.current;
        final cover = current == null || current.coverFileName == null
            ? null
            : session.library.coverFileFor(current);
        if (current == null) {
          _drag = null;
          return SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconButton(
                  tooltip: '收起播放器',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const TianlaiIcon(TianlaiGlyph.collapse, size: 24),
                ),
                Expanded(
                  child: Center(
                    child: Text(session.songs.isEmpty ? '请先导入音乐' : '播放队列为空'),
                  ),
                ),
              ],
            ),
          );
        }
        final playback = session.playback;
        final songId = current.reference.id;
        final timeline = musicProgress(session, current);
        final maximum = math.max(
          1.0,
          timeline.duration.inMilliseconds.toDouble(),
        );
        if (_drag?.songId != songId || timeline.position == null) _drag = null;
        final progress =
            (_drag?.value ?? timeline.position?.inMilliseconds.toDouble())
                ?.clamp(0.0, maximum)
                .toDouble();
        final progressLabel = progress == null
            ? '—'
            : formatTime(Duration(milliseconds: progress.toInt()));
        final queueLength = session.queueSongs.length;
        final previous = playback.index > 0
            ? playback.index - 1
            : (playback.repeat && queueLength > 1 ? queueLength - 1 : null);
        final next = playback.index < queueLength - 1
            ? playback.index + 1
            : (playback.repeat && queueLength > 1 ? 0 : null);
        final scheme = Theme.of(context).colorScheme;
        final unplayedTrackColor = Color.lerp(
          scheme.surface,
          scheme.onSurfaceVariant,
          .8,
        )!;
        final unplayedTickColor = progress == null
            ? scheme.outlineVariant
            : unplayedTrackColor;
        final text = Theme.of(context).textTheme;
        return Stack(
          children: [
            Positioned.fill(child: CoverBackdrop(cover: cover)),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '收起播放器',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const TianlaiIcon(
                            TianlaiGlyph.collapse,
                            size: 24,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                current.reference.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: text.labelLarge?.copyWith(
                                  fontSize: 18.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (joinMeta([
                                    current.reference.artist,
                                    current.album,
                                  ])
                                  case final detail when detail.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  detail,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: text.bodySmall?.copyWith(fontSize: 13),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '为这首歌记一笔',
                          onPressed: () {
                            final captured = session.current?.reference;
                            if (captured != null) {
                              widget.onCreateRecord(captured);
                            }
                          },
                          icon: const TianlaiIcon(TianlaiGlyph.pen, size: 24),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var index = 0; index < 3; index++)
                          Semantics(
                            button: true,
                            selected: _page == index,
                            label: '${const ['记录', '播放', '歌词'][index]}页',
                            child: TextButton(
                              onPressed: () {
                                if (MediaQuery.disableAnimationsOf(context)) {
                                  _pages.jumpToPage(index);
                                } else {
                                  _pages.animateToPage(
                                    index,
                                    duration: const Duration(milliseconds: 320),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: _page == index
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 6,
                                ),
                                minimumSize: const Size(48, 48),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    const ['记录', '播放', '歌词'][index],
                                    style: text.labelLarge?.copyWith(
                                      fontSize: 13.5,
                                      fontWeight: _page == index
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  AnimatedContainer(
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 280),
                                    curve: Curves.easeOutCubic,
                                    height: 2,
                                    width: _page == index ? 18 : 0,
                                    decoration: BoxDecoration(
                                      color: scheme.primary,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _pages,
                      onPageChanged: (value) => setState(() => _page = value),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                          child: KeyedSubtree(
                            key: ValueKey(current.reference.id),
                            child: widget.recordsBuilder(
                              context,
                              current.reference,
                            ),
                          ),
                        ),
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fill(
                                    child: VinylDisc(
                                      playing: playback.playing,
                                      cover: cover,
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: AnimatedRotation(
                                        turns: playback.playing ? 0 : -.055,
                                        alignment: const Alignment(0, -.89),
                                        duration:
                                            MediaQuery.disableAnimationsOf(
                                              context,
                                            )
                                            ? Duration.zero
                                            : const Duration(milliseconds: 320),
                                        child: CustomPaint(
                                          painter: _TonearmPainter(
                                            arm: scheme.onSurface.withValues(
                                              alpha: .92,
                                            ),
                                            joint: scheme.surface.withValues(
                                              alpha: .7,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        LyricsPane(
                          key: ValueKey(current.reference.id),
                          source: current.lyrics,
                          position: playback.position,
                          offset: current.lyricsOffset,
                          visible: _page == 2,
                          onSeek: session.seek,
                          onOffsetChanged: session.busy
                              ? null
                              : (value) => session.setLyricsOffset(
                                  current.reference.id,
                                  value,
                                ),
                          onImport: session.busy
                              ? null
                              : () => _lyrics(current.reference.id),
                        ),
                      ],
                    ),
                  ),
                  if (session.failure != null ||
                      playback.error != null ||
                      session.message != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 2, 26, 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 64),
                        child: SingleChildScrollView(
                          child: MusicStatus(session: session, dark: true),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: List.generate(
                              13,
                              (index) => Container(
                                width: 1,
                                height: index % 3 == 0 ? 6 : 3,
                                color:
                                    progress != null &&
                                        index > 0 &&
                                        index / 12 <= progress / maximum
                                    ? scheme.primary
                                    : unplayedTickColor,
                              ),
                            ),
                          ),
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: scheme.primary,
                            thumbColor: scheme.primary,
                            overlayColor: scheme.primary.withValues(alpha: .16),
                            inactiveTrackColor: unplayedTrackColor,
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                          ),
                          child: Semantics(
                            label: '播放进度',
                            child: Slider(
                              key: ValueKey(songId),
                              label: progressLabel,
                              semanticFormatterCallback: (value) =>
                                  progress == null
                                  ? '进度不可用'
                                  : formatTime(
                                      Duration(milliseconds: value.toInt()),
                                    ),
                              max: maximum,
                              value: progress ?? 0,
                              onChanged: session.busy || progress == null
                                  ? null
                                  : (value) => setState(
                                      () => _drag = (
                                        songId: songId,
                                        value: value,
                                      ),
                                    ),
                              onChangeEnd: (value) async {
                                try {
                                  if (session.current?.reference.id == songId) {
                                    await session.seek(
                                      Duration(milliseconds: value.round()),
                                    );
                                  }
                                } finally {
                                  if (mounted && _drag?.songId == songId) {
                                    setState(() => _drag = null);
                                  }
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Row(
                      children: [
                        Text(progressLabel, style: text.labelSmall),
                        const Spacer(),
                        Text(
                          formatTime(timeline.duration),
                          style: text.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        tooltip: playback.repeat
                            ? '列表循环，点击改为顺序播放'
                            : '顺序播放，点击改为列表循环',
                        iconSize: 27,
                        onPressed: session.busy ? null : session.setRepeat,
                        icon: Icon(
                          playback.repeat ? Icons.repeat_on : Icons.repeat,
                        ),
                      ),
                      IconButton(
                        tooltip: '上一首',
                        iconSize: 30,
                        onPressed: session.busy || previous == null
                            ? null
                            : () => session.select(previous),
                        icon: const Icon(Icons.skip_previous),
                      ),
                      SizedBox(
                        width: 76,
                        height: 72,
                        child: IconButton(
                          tooltip: playback.playing ? '暂停' : '播放',
                          iconSize: 46,
                          onPressed: session.busy
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  session.toggle();
                                },
                          icon: playback.loading
                              ? SizedBox(
                                  width: 26,
                                  height: 26,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: scheme.onSurface,
                                  ),
                                )
                              : TianlaiIcon(
                                  playback.playing
                                      ? TianlaiGlyph.pause
                                      : TianlaiGlyph.playStamped,
                                  size: 46,
                                  carveColor: scheme.surface,
                                ),
                        ),
                      ),
                      IconButton(
                        tooltip: '下一首',
                        iconSize: 30,
                        onPressed: session.busy || next == null
                            ? null
                            : () => session.select(next),
                        icon: const Icon(Icons.skip_next),
                      ),
                      IconButton(
                        tooltip: '播放队列',
                        iconSize: 27,
                        onPressed: () => showMusicQueue(context, session),
                        icon: const Icon(Icons.queue_music),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class VinylDisc extends StatefulWidget {
  const VinylDisc({super.key, required this.playing, this.cover});
  final bool playing;
  final File? cover;
  @override
  State<VinylDisc> createState() => _VinylDiscState();
}

class _VinylDiscState extends State<VinylDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 20),
  );

  void _sync() {
    if (widget.playing && !MediaQuery.disableAnimationsOf(context)) {
      if (!_rotation.isAnimating) _rotation.repeat();
    } else {
      _rotation.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(VinylDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.cover == null ? '无专辑封面的本地唱片' : '本地音乐专辑封面唱片',
      child: LayoutBuilder(
        builder: (context, constraints) => RotationTransition(
          turns: _rotation,
          child: CustomPaint(
            painter: _VinylPainter(
              base: scheme.surfaceContainerHighest,
              groove: scheme.outlineVariant,
              label: scheme.surfaceContainerLow,
              centerColor: scheme.onSurfaceVariant,
              playingRing: widget.playing ? scheme.primary : null,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.cover != null)
                  Padding(
                    // 封面占圆盘中央约一半，外圈留出黑胶与纹路。
                    padding: EdgeInsets.all(
                      math.min(constraints.maxWidth, constraints.maxHeight) *
                          .26,
                    ),
                    child: ClipOval(
                      child: Image.file(
                        widget.cover!,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stack) =>
                            const SizedBox.shrink(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VinylPainter extends CustomPainter {
  const _VinylPainter({
    required this.base,
    required this.groove,
    required this.label,
    required this.centerColor,
    this.playingRing,
  });

  final Color base;
  final Color groove;
  final Color label;
  final Color centerColor;

  /// 播放中的红色细环；暂停时为 null。
  final Color? playingRing;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2;
    canvas.drawCircle(center, radius, Paint()..color = base);
    for (var ring = 1; ring < 14; ring++) {
      canvas.drawCircle(
        center,
        radius * (.5 + ring * .034),
        Paint()
          ..color = groove
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7,
      );
    }
    // 中心标签：封面缺失时就是中性封面，不需要额外占位图。
    canvas.drawCircle(center, radius * .22, Paint()..color = label);
    final note = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(Icons.music_note.codePoint),
        style: TextStyle(
          fontFamily: Icons.music_note.fontFamily,
          fontSize: radius * .26,
          color: centerColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    note.paint(canvas, center - Offset(note.width / 2, note.height / 2));
    final ringColor = playingRing;
    if (ringColor != null) {
      canvas.drawCircle(
        center,
        radius - 1.5,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_VinylPainter oldDelegate) =>
      base != oldDelegate.base ||
      groove != oldDelegate.groove ||
      label != oldDelegate.label ||
      centerColor != oldDelegate.centerColor ||
      playingRing != oldDelegate.playingRing;
}

class LyricsPane extends StatefulWidget {
  const LyricsPane({
    super.key,
    required this.source,
    required this.position,
    this.offset = Duration.zero,
    this.visible = true,
    required this.onSeek,
    this.onOffsetChanged,
    required this.onImport,
  });
  final String? source;
  final Duration position;

  /// 歌曲偏移：正数表示歌词延后，负数表示提前。
  final Duration offset;

  /// 歌词页不在前台时不要抢滚动位置。
  final bool visible;
  final ValueChanged<Duration> onSeek;

  /// 为 null 时不提供偏移入口（例如纯文本歌词、正在处理其他操作）。
  final ValueChanged<Duration>? onOffsetChanged;
  final VoidCallback? onImport;
  @override
  State<LyricsPane> createState() => _LyricsPaneState();
}

enum _LyricsOffsetAction { advance, delay, reset }

/// 页内只显示简短数值，例如 `+0.5s`、`-1.5s`。
String _formatLyricsOffset(Duration value) {
  final seconds = value.inMilliseconds.abs() / 1000;
  final digits = seconds == seconds.truncateToDouble() ? 0 : 1;
  return '${value.isNegative ? '-' : '+'}${seconds.toStringAsFixed(digits)}s';
}

class _LyricsPaneState extends State<LyricsPane> {
  Lyrics _lyrics = const Lyrics([]);
  List<GlobalKey> _keys = [];
  int _active = -1;

  @override
  void initState() {
    super.initState();
    _parse();
  }

  void _parse() {
    _lyrics = Lyrics.parse(widget.source ?? '');
    _keys = List.generate(_lyrics.lines.length, (_) => GlobalKey());
    _active = _lyrics.activeIndexAt(widget.position, widget.offset);
  }

  @override
  void didUpdateWidget(LyricsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) _parse();
    // 高亮与自动滚动都按 position - offset 计算。
    final next = _lyrics.synced
        ? _lyrics.activeIndexAt(widget.position, widget.offset)
        : -1;
    final revealed = !oldWidget.visible && widget.visible;
    if (next != _active) {
      _active = next;
      if (widget.visible) _reveal(next);
    } else if (revealed && _active >= 0) {
      // 切到歌词页或刚加入歌词时，把当前这一句带回视野。
      _reveal(_active);
    }
  }

  /// 当前句最亮，上下相邻逐级变暗；未同步歌词时保持统一的次级亮度。
  double _lineOpacity(int index) {
    if (_active < 0) return .72;
    final distance = (index - _active).abs();
    return switch (distance) {
      0 => 1,
      1 => .58,
      2 => .38,
      _ => .24,
    };
  }

  void _applyOffset(_LyricsOffsetAction action) {
    final next = switch (action) {
      _LyricsOffsetAction.advance => widget.offset - lyricsOffsetStep,
      _LyricsOffsetAction.delay => widget.offset + lyricsOffsetStep,
      _LyricsOffsetAction.reset => Duration.zero,
    };
    widget.onOffsetChanged?.call(clampLyricsOffset(next));
  }

  void _seekTo(int index) {
    // 点歌词定位到 lyricTime + offset，与高亮使用的 position - offset 一致；
    // 偏移可能把开头几句推到负时间，播放位置最小为 0。
    final target = _lyrics.seekTimeAt(index, widget.offset);
    widget.onSeek(target < Duration.zero ? Duration.zero : target);
  }

  void _reveal(int index) {
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index >= _keys.length) return;
      final target = _keys[index].currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: .4,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 320),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ColoredBox(
      color: Colors.transparent,
      child: Column(
        children: [
          Expanded(
            child: _lyrics.lines.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lyrics_outlined,
                            size: 44,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 14),
                          Text('还没有歌词', style: text.titleMedium),
                        ],
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 32,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (
                          var index = 0;
                          index < _lyrics.lines.length;
                          index++
                        )
                          Semantics(
                            button: _lyrics.synced,
                            selected: _lyrics.synced && index == _active,
                            container: true,
                            label: _lyrics.synced
                                ? '${_lyrics.lines[index].text}${index == _active ? '，正在播放' : '，点击定位'}'
                                : _lyrics.lines[index].text,
                            child: InkWell(
                              key: _keys[index],
                              onTap: _lyrics.synced
                                  ? () => _seekTo(index)
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                child: AnimatedDefaultTextStyle(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 260),
                                  curve: Curves.easeOut,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: text.bodyLarge?.fontFamily,
                                    fontSize: index == _active ? 21 : 17,
                                    fontWeight: index == _active
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    height: 1.5,
                                    color: scheme.onSurface.withValues(
                                      alpha: _lineOpacity(index),
                                    ),
                                  ),
                                  child: Text(_lyrics.lines[index].text),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: widget.onImport,
                style: widget.source == null
                    ? null
                    : TextButton.styleFrom(
                        foregroundColor: scheme.onSurfaceVariant,
                      ),
                icon: const Icon(Icons.upload_file),
                label: Text(widget.source == null ? '添加歌词' : '更换歌词'),
              ),
              // 纯文本没有时间轴，不显示无意义的偏移入口。
              if (_lyrics.synced && widget.offset != Duration.zero)
                Text(
                  _formatLyricsOffset(widget.offset),
                  style: text.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (_lyrics.synced && widget.onOffsetChanged != null)
                PopupMenuButton<_LyricsOffsetAction>(
                  tooltip: '歌词偏移',
                  icon: const Icon(Icons.tune),
                  onSelected: _applyOffset,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _LyricsOffsetAction.advance,
                      enabled: widget.offset > -lyricsOffsetLimit,
                      child: const Text('提前 0.5 秒'),
                    ),
                    PopupMenuItem(
                      value: _LyricsOffsetAction.delay,
                      enabled: widget.offset < lyricsOffsetLimit,
                      child: const Text('延后 0.5 秒'),
                    ),
                    PopupMenuItem(
                      value: _LyricsOffsetAction.reset,
                      enabled: widget.offset != Duration.zero,
                      child: const Text('重置偏移'),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 唱片上方的唱臂：支点在顶部中央，臂弯向右下，唱头落到唱片外圈。
///
/// 只做视觉参照，不拦截手势；颜色跟随播放器主题，浅色外壳下仍用暗色顶部配色。
class _TonearmPainter extends CustomPainter {
  const _TonearmPainter({required this.arm, required this.joint});

  final Color arm;
  final Color joint;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final pivot = Offset(s * .5, s * .055);
    final end = Offset(s * .70, s * .28);
    final armPaint = Paint()
      ..color = arm
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, s * .011)
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(pivot.dx, pivot.dy)
      ..quadraticBezierTo(s * .53, s * .15, end.dx, end.dy);
    canvas.drawPath(path, armPaint);

    // 支点：外圈留一点底色，读得出转轴。
    canvas.drawCircle(pivot, s * .038, Paint()..color = joint);
    canvas.drawCircle(
      pivot,
      s * .038,
      Paint()
        ..color = arm
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, s * .005),
    );
    canvas.drawCircle(pivot, s * .013, Paint()..color = arm);

    // 唱头沿唱臂方向落到唱片上。
    canvas.save();
    canvas.translate(end.dx, end.dy);
    canvas.rotate(-.78);
    final head = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, s * .032),
        width: s * .05,
        height: s * .11,
      ),
      Radius.circular(s * .018),
    );
    canvas.drawRRect(head, Paint()..color = arm);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TonearmPainter oldDelegate) =>
      oldDelegate.arm != arm || oldDelegate.joint != joint;
}
