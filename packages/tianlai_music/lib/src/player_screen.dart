import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'lyrics.dart';
import 'music_widgets.dart';
import 'music_session.dart';
import 'song.dart';

ThemeData _playerTheme(BuildContext context) {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xffa9bbff),
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xff0b1119),
        surfaceContainer: const Color(0xff111b27),
        surfaceContainerHighest: const Color(0xff1b2938),
        primary: const Color(0xffb1c2ff),
        onPrimary: const Color(0xff17264e),
        primaryContainer: const Color(0xff263867),
        onPrimaryContainer: const Color(0xffdce3ff),
        onSurface: const Color(0xfff5f7fc),
        onSurfaceVariant: const Color(0xffb9c5d6),
        outline: const Color(0xff344453),
        outlineVariant: const Color(0xff263541),
      );
  final parent = Theme.of(context);
  return ThemeData.dark(useMaterial3: true).copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    textTheme: parent.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.primary.withValues(alpha: .25),
      thumbColor: scheme.onPrimaryContainer,
      overlayColor: scheme.primary.withValues(alpha: .16),
      trackHeight: 3,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xff111b27),
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
  );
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
  double? _drag;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _lyrics(String songId) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['lrc'],
        withData: false,
      );
      if (result == null) {
        widget.session.inform('已取消选择歌词');
        return;
      }
      final path = result.files.single.path;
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
    data: _playerTheme(context),
    child: Scaffold(
      backgroundColor: const Color(0xff0b1119),
      body: ColoredBox(
        color: Color(0xff0b1119),
        child: SafeArea(
          child: AnimatedBuilder(
            animation: widget.session,
            builder: (context, _) {
              final session = widget.session;
              final current = session.current;
              if (current == null) return const Center(child: Text('请先导入音乐'));
              final playback = session.playback;
              final duration = playback.duration ?? current.duration;
              final maximum = duration.inMilliseconds.toDouble().clamp(
                1.0,
                double.maxFinite,
              );
              final progress =
                  (_drag ?? playback.position.inMilliseconds.toDouble())
                      .clamp(0.0, maximum)
                      .toDouble();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '收起播放器',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.keyboard_arrow_down),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                '正在播放',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                              Text(
                                '本地音乐',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '播放队列',
                          onPressed: () => showMusicQueue(context, session),
                          icon: const Icon(Icons.queue_music),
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
                              onPressed: () => _pages.animateToPage(
                                index,
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: _page == index
                                    ? Theme.of(context).colorScheme.onSurface
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(const ['记录', '播放', '歌词'][index]),
                                  const SizedBox(height: 5),
                                  AnimatedContainer(
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    height: 2,
                                    width: _page == index ? 24 : 8,
                                    decoration: BoxDecoration(
                                      color: _page == index
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primary
                                          : Theme.of(
                                              context,
                                            ).colorScheme.outlineVariant,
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
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '左滑歌词 · 右滑歌曲记录',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _pages,
                      onPageChanged: (value) => setState(() => _page = value),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                          child: ClipRRect(
                            key: ValueKey(current.reference.id),
                            borderRadius: BorderRadius.circular(24),
                            child: Theme(
                              data: ThemeData.light(useMaterial3: true),
                              child: ColoredBox(
                                color: const Color(0xfff6f7fa),
                                child: Builder(
                                  builder: (context) => widget.recordsBuilder(
                                    context,
                                    current.reference,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: VinylDisc(
                                playing: playback.playing,
                                cover: current.coverFileName == null
                                    ? null
                                    : session.library.coverFileFor(current),
                              ),
                            ),
                          ),
                        ),
                        LyricsPane(
                          key: ValueKey(current.reference.id),
                          source: current.lyrics,
                          position: playback.position,
                          onSeek: session.seek,
                          onImport: session.busy
                              ? null
                              : () => _lyrics(current.reference.id),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 26),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.reference.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            current.reference.artist,
                            if (current.album?.isNotEmpty == true)
                              current.album!,
                            if (current.trackNumber != null)
                              '第 ${current.trackNumber} 首',
                            '本地文件',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        if (session.failure != null ||
                            playback.error != null ||
                            session.message != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 72),
                            child: SingleChildScrollView(
                              child: MusicStatus(session: session, dark: true),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Slider(
                      label: formatTime(
                        Duration(milliseconds: progress.toInt()),
                      ),
                      semanticFormatterCallback: (value) =>
                          formatTime(Duration(milliseconds: value.toInt())),
                      min: 0,
                      max: maximum,
                      value: progress,
                      onChanged: session.busy
                          ? null
                          : (value) => setState(() => _drag = value),
                      onChangeEnd: (value) async {
                        await session.seek(
                          Duration(milliseconds: value.toInt()),
                        );
                        if (mounted) setState(() => _drag = null);
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Row(
                      children: [
                        Text(
                          formatTime(Duration(milliseconds: progress.toInt())),
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        const Spacer(),
                        Text(
                          formatTime(duration),
                          style: Theme.of(context).textTheme.labelSmall,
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
                        onPressed: session.busy ? null : session.setRepeat,
                        icon: Icon(
                          playback.repeat ? Icons.repeat_on : Icons.repeat,
                        ),
                      ),
                      IconButton(
                        tooltip: '上一首',
                        onPressed: session.busy || playback.index <= 0
                            ? null
                            : () => session.select(playback.index - 1),
                        icon: const Icon(Icons.skip_previous),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: SizedBox(
                          width: 64,
                          height: 64,
                          child: IconButton.filled(
                            tooltip: playback.playing ? '暂停' : '播放',
                            onPressed: session.busy ? null : session.toggle,
                            icon: playback.loading
                                ? SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onPrimary,
                                    ),
                                  )
                                : Icon(
                                    playback.playing
                                        ? Icons.pause
                                        : Icons.play_arrow,
                                    size: 32,
                                  ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '下一首',
                        onPressed:
                            session.busy ||
                                playback.index >= session.queueSongs.length - 1
                            ? null
                            : () => session.select(playback.index + 1),
                        icon: const Icon(Icons.skip_next),
                      ),
                      IconButton(
                        tooltip: '播放队列',
                        onPressed: () => showMusicQueue(context, session),
                        icon: const Icon(Icons.queue_music),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextButton.icon(
                      onPressed: () {
                        final captured = session.current?.reference;
                        if (captured != null) widget.onCreateRecord(captured);
                      },
                      icon: const Icon(Icons.edit_note),
                      label: const Text('为这首歌记一笔'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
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
      child: RotationTransition(
        turns: _rotation,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _VinylPainter(
                base: scheme.surfaceContainerHighest,
                groove: scheme.outlineVariant,
                label: scheme.primaryContainer,
                centerColor: scheme.onPrimaryContainer,
              ),
            ),
            if (widget.cover != null)
              Padding(
                padding: const EdgeInsets.all(72),
                child: ClipOval(
                  child: Image.file(
                    widget.cover!,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => const SizedBox(),
                  ),
                ),
              ),
          ],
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
  });

  final Color base;
  final Color groove;
  final Color label;
  final Color centerColor;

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
    canvas.drawCircle(center, radius * .48, Paint()..color = label);
    final note = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(Icons.music_note.codePoint),
        style: TextStyle(
          fontFamily: Icons.music_note.fontFamily,
          fontSize: radius * .5,
          color: centerColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    note.paint(canvas, center - Offset(note.width / 2, note.height / 2));
    canvas.drawCircle(center, radius * .045, Paint()..color = base);
  }

  @override
  bool shouldRepaint(_VinylPainter oldDelegate) =>
      base != oldDelegate.base ||
      groove != oldDelegate.groove ||
      label != oldDelegate.label ||
      centerColor != oldDelegate.centerColor;
}

class LyricsPane extends StatefulWidget {
  const LyricsPane({
    super.key,
    required this.source,
    required this.position,
    required this.onSeek,
    required this.onImport,
  });
  final String? source;
  final Duration position;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onImport;
  @override
  State<LyricsPane> createState() => _LyricsPaneState();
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
    _active = _lyrics.activeIndex(widget.position);
  }

  @override
  void didUpdateWidget(LyricsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _parse();
    }
    final next = _lyrics.activeIndex(widget.position);
    if (next != _active) {
      _active = next;
      if (next >= 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || next >= _keys.length) return;
          final target = _keys[next].currentContext;
          if (target != null) {
            Scrollable.ensureVisible(
              target,
              alignment: .4,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
            );
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ColoredBox(
      color: scheme.surface,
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
                          Text('给这首歌添加歌词', style: text.titleMedium),
                          const SizedBox(height: 8),
                          Text(
                            '选择本地 LRC，歌词会跟随播放时间。',
                            textAlign: TextAlign.center,
                            style: text.bodySmall,
                          ),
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
                          InkWell(
                            key: _keys[index],
                            onTap: () =>
                                widget.onSeek(_lyrics.lines[index].time),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                _lyrics.lines[index].text,
                                style: TextStyle(
                                  fontSize: index == _active ? 23 : 19,
                                  fontWeight: index == _active
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  height: 1.5,
                                  color: index == _active
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          TextButton.icon(
            onPressed: widget.onImport,
            icon: const Icon(Icons.upload_file),
            label: Text(widget.source == null ? '选择 LRC 歌词' : '更换 LRC 歌词'),
          ),
        ],
      ),
    );
  }
}
