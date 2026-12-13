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

part 'player_capture.dart';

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

// Standalone players may inherit a generic light or dark Material theme.
const _deepSeaScheme = ColorScheme.dark(
  primary: Color(0xff67ccf2),
  onPrimary: Color(0xff040c18),
  primaryContainer: Color(0xff153152),
  onPrimaryContainer: Color(0xff67ccf2),
  surface: Color(0xff07172c),
  onSurface: Color(0xfff0f7fc),
  surfaceContainerLow: Color(0xff07172c),
  surfaceContainer: Color(0xff040c18),
  surfaceContainerHigh: Color(0xff0e2847),
  surfaceContainerHighest: Color(0xff0e2847),
  onSurfaceVariant: Color(0xff8fb9d9),
  outline: Color(0x1affffff),
  outlineVariant: Color(0x1affffff),
  error: Color(0xffffb4ab),
  surfaceTint: Colors.transparent,
);
const _secondaryInk = Color(0xffc9e2f5);

ThemeData _deepSeaPlayerTheme(ThemeData source) {
  final existing = source.colorScheme;
  if (existing.brightness == Brightness.dark &&
      existing.primary == _deepSeaScheme.primary &&
      existing.surface == _deepSeaScheme.surface &&
      existing.onSurface == _deepSeaScheme.onSurface) {
    return source;
  }
  return source.copyWith(
    brightness: Brightness.dark,
    colorScheme: _deepSeaScheme,
    iconTheme: source.iconTheme.copyWith(color: _deepSeaScheme.onSurface),
    primaryIconTheme: source.primaryIconTheme.copyWith(
      color: _deepSeaScheme.onSurface,
    ),
    textTheme: source.textTheme.apply(
      bodyColor: _deepSeaScheme.onSurface,
      displayColor: _deepSeaScheme.onSurface,
    ),
  );
}

/// 深海画布上只保留轻微的封面色晕；减少动效时用静态渐变。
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

  void _syncDrift() {
    if (widget.cover == null || MediaQuery.disableAnimationsOf(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncDrift();
  }

  @override
  void didUpdateWidget(CoverBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cover != widget.cover) _syncDrift();
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final file = widget.cover;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.surfaceContainerHigh,
            scheme.surface,
            scheme.surfaceContainer,
          ],
          stops: const [0, .52, 1],
        ),
      ),
      child: file == null || MediaQuery.disableAnimationsOf(context)
          ? const SizedBox.expand()
          : ClipRect(
              child: AnimatedBuilder(
                animation: _drift,
                builder: (context, child) {
                  final phase = _drift.value * math.pi * 2;
                  return Transform.scale(
                    scale: 1.08,
                    child: Transform.translate(
                      offset: Offset(math.sin(phase) * 7, math.cos(phase) * 4),
                      child: child,
                    ),
                  );
                },
                child: Opacity(
                  opacity: .12,
                  child: ImageFiltered(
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
                ),
              ),
            ),
    );
  }
}

typedef SongMomentsBuilder =
    Widget Function(
      BuildContext context,
      MusicSession session,
      SongReference song,
      Duration duration,
    );

class MusicPlayerScreen extends StatefulWidget {
  const MusicPlayerScreen({
    super.key,
    required this.session,
    required this.onCreateRecord,
    this.onCapture,
    required this.recordsBuilder,
    this.momentsBuilder,
  });

  final MusicSession session;
  final ValueChanged<SongReference> onCreateRecord;
  final SongCaptureCallback? onCapture;
  final SongMomentsBuilder? momentsBuilder;
  final Widget Function(BuildContext, SongReference) recordsBuilder;

  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen>
    with SingleTickerProviderStateMixin {
  final PageController _pages = PageController(initialPage: 1);
  int _page = 1;
  String? _lineSource;
  Lyrics _lines = const Lyrics([]);
  String? _currentLine(LocalSong song, Duration? at) {
    if (at == null || song.lyrics == null) return null;
    if (_lineSource != song.lyrics) {
      _lineSource = song.lyrics;
      _lines = Lyrics.parse(song.lyrics!);
    }
    final index = _lines.activeIndexAt(at, song.lyricsOffset);
    return index < 0 ? null : _lines.lines[index].text.split('\n').first;
  }

  ({String songId, double value})? _drag;
  String? _captureSongId;
  late final AnimationController _captureAnimation;

  bool get _captureOpen => _captureSongId != null;

  @override
  void initState() {
    super.initState();
    _captureAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      reverseDuration: const Duration(milliseconds: 200),
    );
    widget.session.addListener(_closeCaptureOnSongChange);
  }

  @override
  void didUpdateWidget(MusicPlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session == oldWidget.session) return;
    oldWidget.session.removeListener(_closeCaptureOnSongChange);
    widget.session.addListener(_closeCaptureOnSongChange);
    _captureSongId = null;
    _captureAnimation.value = 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _captureAnimation.value = _captureOpen ? 1 : 0;
    }
  }

  void _closeCaptureOnSongChange() {
    if (_captureOpen &&
        _captureSongId != widget.session.current?.reference.id) {
      _setCapture(null, immediate: true);
    }
  }

  void _setCapture(String? songId, {bool immediate = false}) {
    setState(() => _captureSongId = songId);
    if (immediate || MediaQuery.disableAnimationsOf(context)) {
      _captureAnimation.value = _captureOpen ? 1 : 0;
    } else if (_captureOpen) {
      _captureAnimation.forward();
    } else {
      _captureAnimation.reverse();
    }
  }

  void _capture(SongCaptureMode mode) {
    final current = widget.session.current;
    if (!_captureOpen ||
        current == null ||
        current.reference.id != _captureSongId) {
      return;
    }
    final song = current.reference;
    final position = musicProgress(widget.session, current).position;
    _setCapture(null, immediate: true);
    final callback = widget.onCapture;
    if (callback == null) {
      widget.onCreateRecord(song);
    } else {
      callback(song, mode, position);
    }
  }

  void _showPage(int index) {
    if (_captureOpen) _setCapture(null);
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_closeCaptureOnSongChange);
    _captureAnimation.dispose();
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
  Widget build(BuildContext context) => Theme(
    data: _deepSeaPlayerTheme(Theme.of(context)),
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: PopScope<void>(
        canPop: !_captureOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _captureOpen) _setCapture(null);
        },
        child: Builder(builder: _buildPlayer),
      ),
    ),
  );

  Widget _buildPlayer(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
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
          return Stack(
            fit: StackFit.expand,
            children: [
              const CoverBackdrop(),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _collapseButton(context),
                      Expanded(
                        child: Center(
                          child: Text(
                            session.songs.isEmpty ? '请先导入音乐' : '播放队列为空',
                          ),
                        ),
                      ),
                      MusicStatus(session: session),
                    ],
                  ),
                ),
              ),
            ],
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
        final linePosition = progress == null
            ? null
            : Duration(milliseconds: progress.round());
        final line = _currentLine(current, linePosition);
        final queueLength = session.queueSongs.length;
        final previous = playback.index > 0
            ? playback.index - 1
            : (playback.repeat && queueLength > 1 ? queueLength - 1 : null);
        final next = playback.index < queueLength - 1
            ? playback.index + 1
            : (playback.repeat && queueLength > 1 ? 0 : null);
        final scheme = Theme.of(context).colorScheme;
        final unplayedTrackColor = Color.alphaBlend(
          scheme.onSurfaceVariant.withValues(alpha: .55),
          scheme.surface,
        );
        final text = Theme.of(context).textTheme;
        final timeStyle = text.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        );
        return Stack(
          children: [
            Positioned.fill(child: CoverBackdrop(cover: cover)),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _collapseButton(context),
                        IconButton(
                          tooltip: '歌曲记录',
                          style: _actionStyle,
                          onPressed: () => _showPage(_page == 0 ? 1 : 0),
                          icon: const TianlaiIcon(TianlaiGlyph.more),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PageView(
                          controller: _pages,
                          onPageChanged: (page) {
                            if (_captureOpen) _setCapture(null);
                            setState(() => _page = page);
                          },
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
                            LayoutBuilder(
                              builder: (context, box) {
                                final showLine =
                                    line != null &&
                                    box.maxHeight >= 360 &&
                                    MediaQuery.textScalerOf(context).scale(16) <
                                        24;
                                return Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 240,
                                            maxHeight: 240,
                                          ),
                                          child: AspectRatio(
                                            aspectRatio: 1,
                                            child: Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                if (progress != null &&
                                                    timeline.duration >
                                                        Duration.zero)
                                                  Positioned.fill(
                                                    child: IgnorePointer(
                                                      child: CustomPaint(
                                                        painter: _ListeningArc(
                                                          progress / maximum,
                                                          scheme.primary,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                Positioned.fill(
                                                  child: VinylDisc(
                                                    playing: playback.playing,
                                                    cover: cover,
                                                  ),
                                                ),
                                                Positioned.fill(
                                                  child: IgnorePointer(
                                                    child: AnimatedRotation(
                                                      turns: playback.playing
                                                          ? 0
                                                          : -12 / 360,
                                                      alignment: _TonearmPainter
                                                          .pivotAlignment,
                                                      duration:
                                                          MediaQuery.disableAnimationsOf(
                                                            context,
                                                          )
                                                          ? Duration.zero
                                                          : const Duration(
                                                              milliseconds: 320,
                                                            ),
                                                      child: CustomPaint(
                                                        painter:
                                                            _TonearmPainter(
                                                              arm: scheme
                                                                  .onSurface
                                                                  .withValues(
                                                                    alpha: .92,
                                                                  ),
                                                              joint: scheme
                                                                  .surface
                                                                  .withValues(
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
                                    ),
                                    if (showLine)
                                      Positioned(
                                        left: 28,
                                        right: 28,
                                        bottom: ((box.maxHeight - 280) / 4 - 24)
                                            .clamp(0, 56)
                                            .toDouble(),
                                        child: TextButton(
                                          key: const Key('playing-lyric'),
                                          onPressed: () => _showPage(2),
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(48, 48),
                                            foregroundColor: scheme.onSurface,
                                          ),
                                          child: AnimatedSwitcher(
                                            duration:
                                                MediaQuery.disableAnimationsOf(
                                                      context,
                                                    ) ||
                                                    _drag != null
                                                ? Duration.zero
                                                : const Duration(
                                                    milliseconds: 240,
                                                  ),
                                            child: Row(
                                              key: ValueKey(line),
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.graphic_eq_rounded,
                                                  color: scheme.primary,
                                                  size: 18,
                                                ),
                                                const SizedBox(width: 8),
                                                Flexible(
                                                  child: Text(
                                                    line,
                                                    style: text.bodyLarge
                                                        ?.copyWith(
                                                          color:
                                                              scheme.onSurface,
                                                        ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Icon(
                                                  Icons.chevron_right_rounded,
                                                  size: 16,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                            LyricsPane(
                              key: ValueKey(current.reference.id),
                              source: current.lyrics,
                              position: linePosition ?? playback.position,
                              offset: current.lyricsOffset,
                              visible: _page == 2,
                              onSeek: (at) {
                                if (!session.busy &&
                                    session.current?.reference.id == songId) {
                                  session.seek(at);
                                }
                              },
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
                        Positioned(
                          top: 0,
                          right: 20,
                          bottom: 8,
                          child: _CaptureMenu(
                            animation: _captureAnimation,
                            open: _captureOpen,
                            onCapture: _capture,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _songActions(context, current),
                  ),
                  if (session.failure != null ||
                      playback.error != null ||
                      session.message != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 2, 26, 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 64),
                        child: SingleChildScrollView(
                          child: MusicStatus(session: session),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SliderTheme(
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
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          label: progressLabel,
                          semanticFormatterCallback: (value) => progress == null
                              ? '进度不可用'
                              : formatTime(
                                  Duration(milliseconds: value.toInt()),
                                ),
                          max: maximum,
                          value: progress ?? 0,
                          onChanged: session.busy || progress == null
                              ? null
                              : (value) => setState(
                                  () => _drag = (songId: songId, value: value),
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
                  ),
                  if (widget.momentsBuilder case final builder?)
                    KeyedSubtree(
                      key: ValueKey('moments:$songId'),
                      child: builder(
                        context,
                        session,
                        current.reference,
                        timeline.duration,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Row(
                      children: [
                        Text(progressLabel, style: timeStyle),
                        const Spacer(),
                        Text(formatTime(timeline.duration), style: timeStyle),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        style: _actionStyle,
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
                        style: _actionStyle,
                        tooltip: '上一首',
                        iconSize: 30,
                        onPressed: session.busy || previous == null
                            ? null
                            : () => session.select(previous),
                        icon: const Icon(Icons.skip_previous),
                      ),
                      SizedBox.square(
                        dimension: 64,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.onSurface,
                            foregroundColor: scheme.surfaceContainer,
                            disabledBackgroundColor: scheme.onSurface
                                .withValues(alpha: .7),
                            disabledForegroundColor: scheme.surfaceContainer,
                            shape: const CircleBorder(),
                            padding: EdgeInsets.zero,
                          ),
                          tooltip: playback.playing ? '暂停' : '播放',
                          iconSize: 30,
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
                                    color: scheme.surfaceContainer,
                                  ),
                                )
                              : TianlaiIcon(
                                  playback.playing
                                      ? TianlaiGlyph.pause
                                      : TianlaiGlyph.playStamped,
                                  size: 30,
                                  color: scheme.surfaceContainer,
                                  carveColor: scheme.onSurface,
                                ),
                        ),
                      ),
                      IconButton(
                        style: _actionStyle,
                        tooltip: '下一首',
                        iconSize: 30,
                        onPressed: session.busy || next == null
                            ? null
                            : () => session.select(next),
                        icon: const Icon(Icons.skip_next),
                      ),
                      IconButton(
                        style: _actionStyle,
                        tooltip: '播放队列',
                        iconSize: 27,
                        onPressed: () => showMusicQueue(context, session),
                        icon: const Icon(Icons.queue_music),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _pageSelector(context),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _collapseButton(BuildContext context) => IconButton(
    tooltip: '收起播放器',
    style: _actionStyle,
    onPressed: () {
      if (_captureOpen) {
        _setCapture(null);
      } else {
        Navigator.of(context).maybePop();
      }
    },
    icon: const TianlaiIcon(TianlaiGlyph.collapse),
  );

  Widget _songActions(BuildContext context, LocalSong song) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = widget.session;
    final favorite = session.library.isFavorite(song.reference.id);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.reference.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w200,
                  height: 30 / 22,
                  color: scheme.onSurface,
                ),
              ),
              if (song.reference.artist.isNotEmpty)
                Text(
                  song.reference.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: _secondaryInk,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          style: _actionStyle,
          tooltip: favorite ? '取消收藏' : '收藏',
          isSelected: favorite,
          onPressed: session.busy
              ? null
              : () => session.setFavorite(song.reference.id, !favorite),
          icon: const Icon(Icons.favorite_border_rounded),
          selectedIcon: Icon(Icons.favorite_rounded, color: scheme.primary),
        ),
        const SizedBox(width: 8),
        _CaptureButton(
          animation: _captureAnimation,
          open: _captureOpen,
          onPressed: () => _setCapture(_captureOpen ? null : song.reference.id),
        ),
      ],
    );
  }

  Widget _pageSelector(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const labels = ['记录', '播放', '歌词'];
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        for (var index = 0; index < labels.length; index++)
          Semantics(
            selected: _page == index,
            child: TextButton(
              onPressed: () => _showPage(index),
              style: TextButton.styleFrom(
                foregroundColor: _page == index
                    ? scheme.onSurface
                    : scheme.onSurfaceVariant,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(labels[index]),
                  const SizedBox(height: 3),
                  SizedBox(
                    width: 16,
                    height: 2,
                    child: ColoredBox(
                      color: _page == index
                          ? scheme.primary
                          : Colors.transparent,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

final _actionStyle = IconButton.styleFrom(
  minimumSize: const Size(48, 48),
  visualDensity: VisualDensity.standard,
);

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
    duration: const Duration(seconds: 22),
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
              base: scheme.surfaceContainer,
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

/// A second, non-interactive reading of elapsed time around the record.
class _ListeningArc extends CustomPainter {
  const _ListeningArc(this.fraction, this.tint);
  final double fraction;
  final Color tint;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2 + 13;
    final stroke = Paint()..strokeCap = StrokeCap.round;
    Offset point(double angle, double radius) =>
        center + Offset(math.cos(angle), math.sin(angle)) * radius;
    const origin = -math.pi / 2;
    for (var i = 0; i < 120; i++) {
      final angle = origin + 2 * math.pi * i / 120;
      final major = i % 10 == 0;
      stroke
        ..strokeWidth = major ? 1.5 : 1
        ..color = tint.withValues(alpha: i / 120 <= fraction ? .85 : .27);
      canvas.drawLine(
        point(angle, r),
        point(angle, r + (major ? 6 : 2)),
        stroke,
      );
    }
    final needle = point(origin + 2 * math.pi * fraction, r);
    canvas.drawCircle(needle, 4, Paint()..color = tint);
    canvas.drawCircle(needle, 1.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ListeningArc old) =>
      fraction != old.fraction || tint != old.tint;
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

  /// 播放中的强调色细环；暂停时为 null。
  final Color? playingRing;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2;
    final disc = Rect.fromCircle(center: center, radius: radius);
    final surface = RadialGradient(
      colors: [
        Color.lerp(base, centerColor, .12)!,
        base,
        Color.lerp(base, centerColor, .10)!,
        Color.lerp(base, Colors.black, .32)!,
      ],
      stops: const [0, .44, .68, 1],
    ).createShader(disc);
    canvas.drawShadow(
      Path()..addOval(disc),
      Colors.black.withValues(alpha: .68),
      14,
      false,
    );
    canvas.drawCircle(center, radius, Paint()..shader = surface);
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
    // The etched label stays underneath album art, including during image loading.
    final hub = radius * .46;
    final labelRect = Rect.fromCircle(center: center, radius: hub);
    canvas.save();
    canvas.clipPath(Path()..addOval(labelRect));
    canvas.drawRect(
      labelRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xff4579a2),
            const Color(0xffa7dcea),
            centerColor,
            label,
          ],
          stops: const [0, .42, .5, 1],
        ).createShader(labelRect),
    );
    final moon = center + Offset(hub * .31, -hub * .37);
    canvas.drawCircle(
      moon,
      hub * .18,
      Paint()..color = const Color(0xfffff5d2),
    );
    for (var layer = 0; layer < 3; layer++) {
      final path = Path()..moveTo(labelRect.left, labelRect.bottom);
      for (var i = -60; i <= 60; i++) {
        final x = i / 60;
        final y =
            .13 * layer -
            .08 +
            .11 * math.sin(4 * x + 2 * layer) +
            .035 * math.cos(10 * x + layer);
        path.lineTo(center.dx + hub * x, center.dy + hub * y);
      }
      path.lineTo(labelRect.right, labelRect.bottom);
      canvas.drawPath(
        path..close(),
        Paint()
          ..color = Color.lerp(
            const Color(0xff80b7ca),
            label,
            .32 * layer + .12,
          )!,
      );
    }
    for (var i = 0; i < 10; i++) {
      final y = center.dy + hub * (.36 + i * .058);
      final x = moon.dx + math.sin(i * 2.3) * hub * .08;
      final w = hub * (.06 + .07 * math.sin(i).abs());
      canvas.drawLine(
        Offset(x - w, y),
        Offset(x + w, y),
        Paint()
          ..strokeWidth = 1
          ..color = const Color(0x99fff7d7),
      );
    }
    canvas.drawCircle(center, hub * .075, Paint()..color = base);
    canvas.restore();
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
  bool _browsing = false;
  int _revealId = 0;

  @override
  void initState() {
    super.initState();
    _parse();
    if (widget.visible) _reveal(_active);
  }

  void _parse() {
    _lyrics = Lyrics.parse(widget.source ?? '');
    _keys = List.generate(_lyrics.lines.length, (_) => GlobalKey());
    _active = _lyrics.activeIndexAt(widget.position, widget.offset);
  }

  @override
  void didUpdateWidget(LyricsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.source != widget.source;
    if (changed || !widget.visible) {
      _revealId++;
      _browsing = false;
    }
    if (changed) _parse();
    // 高亮与自动滚动都按 position - offset 计算。
    final next = _lyrics.synced
        ? _lyrics.activeIndexAt(widget.position, widget.offset)
        : -1;
    final revealed = (!oldWidget.visible || changed) && widget.visible;
    if (next != _active) {
      _active = next;
      if (widget.visible && !_browsing) _reveal(next);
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
      1 => .84,
      2 => .7,
      _ => .55,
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
    if (_browsing) setState(() => _browsing = false);
    final target = _lyrics.seekTimeAt(index, widget.offset);
    widget.onSeek(target < Duration.zero ? Duration.zero : target);
  }

  void _reveal(int index) {
    final id = ++_revealId;
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          id != _revealId ||
          !widget.visible ||
          _browsing ||
          index >= _keys.length) {
        return;
      }
      final target = _keys[index].currentContext;
      if (target == null) return;
      // 只滚动歌词本身，不能把外层横向播放器带回歌词页。
      final render = target.findRenderObject();
      if (render == null || !render.attached) return;
      Scrollable.of(target).position.ensureVisible(
        render,
        alignment: .4,
        curve: Curves.easeOutCubic,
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
                : ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.white,
                        Colors.white,
                        Colors.transparent,
                      ],
                      stops: [0, .07, .93, 1],
                    ).createShader(bounds),
                    child: NotificationListener<ScrollStartNotification>(
                      onNotification: (n) {
                        if (n.dragDetails != null &&
                            _lyrics.synced &&
                            !_browsing) {
                          _revealId++;
                          setState(() => _browsing = true);
                        }
                        return false;
                      },
                      child: SingleChildScrollView(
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
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 260),
                                      curve: Curves.easeOut,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: text.bodyLarge?.fontFamily,
                                        fontSize: index == _active ? 22 : 15,
                                        fontWeight: index == _active
                                            ? FontWeight.w200
                                            : text.bodyLarge?.fontWeight,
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
                  ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              if (_browsing && _active >= 0)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _browsing = false);
                    _reveal(_active);
                  },
                  icon: const Icon(Icons.my_location_rounded, size: 18),
                  label: const Text('回到当前句'),
                ),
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

  static const pivotAlignment = Alignment(.83, -.86);
  final Color arm;
  final Color joint;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final pivot = pivotAlignment.alongSize(size);
    final end = Offset(s * .77, s * .49);
    final armPaint = Paint()
      ..color = arm
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, s * .011)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(pivot.dx, pivot.dy)
      ..lineTo(s * .86, s * .36)
      ..lineTo(end.dx, end.dy);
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
    canvas.rotate(.55);
    final head = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, s * .012),
        width: s * .038,
        height: s * .074,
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
