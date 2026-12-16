import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tianlai_ui/tianlai_ui.dart';

import 'music_library.dart';
import 'music_session.dart';
import 'music_sources.dart';
import 'music_widgets.dart';
import 'player_screen.dart';
import 'playlist_screen.dart';
import 'song.dart';

const _daylightCanvas = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xffd8eefd),
      Color(0xffecf6fe),
      Color(0xfff6fafd),
      Color(0xfff8fbfd),
    ],
    stops: [0, .32, .68, 1],
  ),
);
const _glass = Color(0xdbffffff);
const _glassShape = BoxDecoration(
  color: _glass,
  borderRadius: BorderRadius.all(Radius.circular(16)),
);

/// 记录库里某首歌的关联摘要，由宿主注入。
///
/// 音乐包不依赖记录库：宿主把自己统计到的关联条数传进来，首页才能显示
/// 「按记录关联的歌」。不注入时不显示该区块，不伪造推荐位。
class SongRecordLink {
  const SongRecordLink({required this.songId, this.noteCount = 0, this.lastAt});

  final String songId;
  final int noteCount;
  final DateTime? lastAt;
}

class MusicScreen extends StatefulWidget {
  const MusicScreen({
    super.key,
    required this.storageDirectory,
    required this.onCreateRecord,
    this.onCapture,
    required this.recordsBuilder,
    this.loadRecordLinks,
    this.momentsBuilder,
    this.sessionOpener,
    this.onSessionReady,
    this.showPlayerBar = true,
    this.playerTheme,
  });

  final Directory storageDirectory;
  final ValueChanged<SongReference> onCreateRecord;
  final SongCaptureCallback? onCapture;
  final SongMomentsBuilder? momentsBuilder;
  final Widget Function(BuildContext, SongReference) recordsBuilder;

  /// 宿主提供的歌曲—记录关联来源；为空时首页不显示关联区块。
  final Future<List<SongRecordLink>> Function()? loadRecordLinks;

  /// 打开音乐会话的方式；仅供测试注入加载中或失败状态。
  final Future<MusicSession> Function(Directory storageDirectory)?
  sessionOpener;

  /// 曲库打开后把会话交给宿主。宿主用它在全局底部显示迷你播放条，
  /// 这样切到记录、相册时仍能看到并控制当前播放。
  final ValueChanged<MusicSession>? onSessionReady;

  /// 宿主已在外部提供播放条时关闭页内播放条，避免同一首歌出现两条。
  final bool showPlayerBar;

  /// 播放器路由使用的主题。浅色外壳下由宿主传入暗色主题，
  /// 让播放页保持沉浸暗底；为空时沿用当前主题。
  final ThemeData? playerTheme;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  late Future<MusicSession> _session;
  MusicSession? _reported;

  Future<MusicSession> _open() =>
      (widget.sessionOpener ?? openMusicSession)(widget.storageDirectory);

  @override
  void initState() {
    super.initState();
    _session = _open();
  }

  void _reportSession(MusicSession session) {
    final ready = widget.onSessionReady;
    if (ready == null || identical(_reported, session)) return;
    _reported = session;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ready(session);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<MusicSession>(
    future: _session,
    builder: (context, snapshot) {
      Widget withBack(Widget body) => Navigator.canPop(context)
          ? Scaffold(
              appBar: AppBar(title: const Text('音乐')),
              body: body,
            )
          : body;
      if (snapshot.hasError) {
        return withBack(
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.library_music_outlined, size: 44),
                  const SizedBox(height: 12),
                  const Text('曲库暂时无法打开'),
                  Text('${snapshot.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => setState(() {
                      _session = _open();
                    }),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      final session = snapshot.data;
      if (session == null) {
        return withBack(
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(height: 16),
                Text('正在打开曲库', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        );
      }
      _reportSession(session);
      return MusicLibraryView(
        session: session,
        onCreateRecord: widget.onCreateRecord,
        onCapture: widget.onCapture,
        recordsBuilder: widget.recordsBuilder,
        momentsBuilder: widget.momentsBuilder,
        loadRecordLinks: widget.loadRecordLinks,
        showPlayerBar: widget.showPlayerBar,
        playerTheme: widget.playerTheme,
      );
    },
  );
}

class MusicLibraryView extends StatefulWidget {
  const MusicLibraryView({
    super.key,
    required this.session,
    required this.onCreateRecord,
    this.onCapture,
    required this.recordsBuilder,
    this.loadRecordLinks,
    this.momentsBuilder,
    this.showPlayerBar = true,
    this.playerTheme,
  });

  final MusicSession session;
  final ValueChanged<SongReference> onCreateRecord;
  final SongCaptureCallback? onCapture;
  final SongMomentsBuilder? momentsBuilder;
  final Widget Function(BuildContext, SongReference) recordsBuilder;
  final Future<List<SongRecordLink>> Function()? loadRecordLinks;
  final bool showPlayerBar;
  final ThemeData? playerTheme;

  @override
  State<MusicLibraryView> createState() => _MusicLibraryViewState();
}

typedef _RecordLinks = ({List<SongRecordLink> values, bool failed});

class _MusicLibraryViewState extends State<MusicLibraryView> {
  String _query = '';
  final TextEditingController _search = TextEditingController();
  late Future<_RecordLinks> _links;

  @override
  void initState() {
    super.initState();
    _links = _loadLinks();
  }

  Future<_RecordLinks> _loadLinks() async {
    try {
      final links = await widget.loadRecordLinks?.call();
      return (values: links ?? const <SongRecordLink>[], failed: false);
    } catch (_) {
      return (values: const <SongRecordLink>[], failed: true);
    }
  }

  void _reloadLinks() {
    setState(() {
      _links = _loadLinks();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
          'mp3',
          'flac',
          'm4a',
          'aac',
          'alac',
          'wav',
          'ogg',
          'opus',
        ],
      );
      if (picked.isEmpty) {
        widget.session.inform('已取消选择，曲库保持不变');
        return;
      }
      final files = picked
          .where((file) => file.path != null)
          .map((file) => File(file.path!))
          .toList();
      final unavailable = picked
          .where((file) => file.path == null)
          .map((file) => file.name)
          .toList();
      if (files.isNotEmpty) await widget.session.importFiles(files);
      if (unavailable.isNotEmpty) {
        widget.session.addImportRejections(
          unavailable,
          '这个文件还没有保存到本机；先下载到手机上，再重新选择',
        );
      }
      if (mounted) _reloadLinks();
    } on PlatformException catch (error) {
      final denied =
          error.code == 'permission_denied' ||
          (error.message?.contains('权限') ?? false) ||
          (error.message?.contains('拒绝') ?? false);
      widget.session.reportFailure(
        denied
            ? '没有打开文件选择器的权限。请在系统设置里允许 Tianlai 访问文件后重试'
            : '无法打开系统文件选择器。请稍后重试，或先确认系统文件应用可以使用',
      );
    }
  }

  Future<void> _openPlayer() async {
    await Navigator.of(context).push(
      musicPlayerRoute(context, (_) {
        final screen = MusicPlayerScreen(
          session: widget.session,
          onCreateRecord: widget.onCreateRecord,
          onCapture: widget.onCapture,
          recordsBuilder: widget.recordsBuilder,
          momentsBuilder: widget.momentsBuilder,
        );
        final theme = widget.playerTheme;
        return theme == null ? screen : Theme(data: theme, child: screen);
      }),
    );
    if (mounted && widget.loadRecordLinks != null) _reloadLinks();
  }

  /// 歌单封面取第一首带封面的歌。没有封面时才退回占位图标，
  /// 避免每个歌单都显示同一个灰色方块。
  File? _playlistCover(MusicSession session, MusicPlaylist playlist) {
    for (final id in playlist.songIds) {
      for (final song in session.library.snapshot.songs) {
        if (song.reference.id != id) continue;
        if (song.coverFileName == null) break;
        return session.library.coverFileFor(song);
      }
    }
    return null;
  }

  void _openPlaylist(String id) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MusicPlaylistScreen(
        session: widget.session,
        playlistId: id,
        onOpenPlayer: _openPlayer,
      ),
    ),
  );

  Future<void> _createPlaylist() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => PlaylistNameDialog(
        title: '新建歌单',
        existingNames: widget.session.playlists.map(
          (playlist) => playlist.name,
        ),
      ),
    );
    if (name == null || !mounted) return;
    await widget.session.createPlaylist(name);
    if (!mounted) return;
    final error = widget.session.failure;
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _addToPlaylist(LocalSong song) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          _AddToPlaylistSheet(session: widget.session, song: song),
    );
    if (choice == null || !mounted) return;
    var playlistId = choice;
    if (choice == _newPlaylistChoice) {
      final name = await showDialog<String>(
        context: context,
        builder: (context) => PlaylistNameDialog(
          title: '新建歌单',
          existingNames: widget.session.playlists.map(
            (playlist) => playlist.name,
          ),
        ),
      );
      if (name == null || !mounted) return;
      final created = await widget.session.createPlaylist(name);
      if (!mounted) return;
      if (created == null) {
        final error = widget.session.failure;
        if (error != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error)));
        }
        return;
      }
      playlistId = created.id;
    }
    await widget.session.addSongToPlaylist(playlistId, song.reference.id);
    if (!mounted) return;
    final error = widget.session.failure;
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _play(LocalSong song) async {
    final session = widget.session;
    if (session.busy) return;
    final songId = song.reference.id;
    final index = session.queueSongs.indexWhere(
      (queued) => queued.reference.id == songId,
    );
    if (index >= 0) {
      await session.select(index, play: true);
    } else {
      final all = session.playlistById(MusicLibrary.systemPlaylistId);
      final libraryIndex = all?.songIds.indexOf(songId) ?? -1;
      if (libraryIndex < 0) {
        session.reportFailure('这首歌已不在曲库');
        return;
      }
      await session.selectPlaylist(
        MusicLibrary.systemPlaylistId,
        play: true,
        startIndex: libraryIndex,
      );
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (session.failure == null &&
        session.playback.error == null &&
        session.current?.reference.id == songId) {
      await _openPlayer();
    }
  }

  File? _cover(LocalSong song) => song.coverFileName == null
      ? null
      : widget.session.library.coverFileFor(song);

  Future<void> _editSong(LocalSong song) async {
    final result =
        await showDialog<({String title, String artist, String album})>(
          context: context,
          builder: (context) => _SongMetadataDialog(song: song),
        );
    if (result == null || !mounted) return;
    await widget.session.updateMetadata(
      song.reference.id,
      title: result.title,
      artist: result.artist,
      album: result.album,
    );
    if (!mounted) return;
    final error = widget.session.failure;
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _pickCover(LocalSong song) async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (picked == null) {
        widget.session.inform('已取消选择封面');
        return;
      }
      final path = picked.path;
      if (path == null) {
        widget.session.reportFailure('无法读取封面，请先将图片保存到手机再试');
        return;
      }
      await widget.session.updateCover(song.reference.id, File(path));
      if (!mounted) return;
      final error = widget.session.failure;
      if (error != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error)));
      }
    } on PlatformException {
      widget.session.reportFailure('没能选取封面，请重新选择图片');
    }
  }

  Future<void> _removeCover(LocalSong song) async {
    await widget.session.updateCover(song.reference.id, null);
    if (!mounted) return;
    final error = widget.session.failure;
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _deleteSong(LocalSong song) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('从曲库移除《${song.reference.title}》？'),
        content: const Text('只移除本机曲库副本和歌单位置；原文件不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final warning = await widget.session.removeSong(song);
    if (!mounted) return;
    final note = warning ?? widget.session.failure ?? '已从曲库移除；手机里的原文件没有动';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.session,
    builder: (context, _) {
      final session = widget.session;
      final current = session.current;
      final query = _query.trim().toLowerCase();
      final songs = session.songs
          .where(
            (song) => '${song.reference.title} ${song.reference.artist}'
                .toLowerCase()
                .contains(query),
          )
          .toList();
      final scheme = Theme.of(context).colorScheme;
      final text = Theme.of(context).textTheme;
      final recent = query.isEmpty ? session.recentSongs : const [];
      // 只有真的听过才摆出「上次听到」；导入后自动选中的第一首不算历史。
      final heroSong = query.isEmpty
          ? (session.playback.playing ? current : recent.firstOrNull)
          : null;
      final empty = session.songs.isEmpty && query.isEmpty;
      void sources() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => MusicSourcesScreen(session: session)),
      );
      return DecoratedBox(
        decoration: _daylightCanvas,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  Navigator.canPop(context) ? 4 : 20,
                  4,
                  8,
                  0,
                ),
                child: Row(
                  children: [
                    if (Navigator.canPop(context)) const BackButton(),
                    Expanded(
                      child: Text(
                        '音乐',
                        style: Navigator.canPop(context)
                            ? text.titleLarge
                            : text.headlineSmall,
                      ),
                    ),
                    if (session.songs.isNotEmpty) ...[
                      IconButton(
                        tooltip: '新建歌单',
                        iconSize: 20,
                        onPressed: session.busy || session.importing
                            ? null
                            : _createPlaylist,
                        icon: const Icon(Icons.playlist_add_rounded),
                      ),
                      const SizedBox(width: 8),
                    ],
                    IconButton(
                      tooltip: '音乐来源与导入',
                      icon: const Icon(Icons.folder_open),
                      onPressed: sources,
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: '导入本地音乐',
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: session.busy || session.importing
                            ? null
                            : _import,
                        child: const Text('导入'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (!empty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                  child: TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value),
                    style: text.bodyMedium,
                    decoration: InputDecoration(
                      hintText: '在曲库里找',
                      filled: true,
                      fillColor: const Color(0xf0ffffff),
                      border: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(28)),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(28)),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(28),
                        ),
                        borderSide: BorderSide(color: scheme.primary),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      prefixIconColor: scheme.onSurfaceVariant,
                      prefixIcon: const Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: TianlaiIcon(TianlaiGlyph.search, size: 18),
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清空搜索',
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                              icon: const Icon(Icons.close_rounded, size: 16),
                            ),
                    ),
                  ),
                ),
              if (session.importing) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: LinearProgressIndicator(
                    value: session.importTotal > 0
                        ? session.importDone / session.importTotal
                        : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      session.message ?? '正在导入',
                      style: text.bodySmall,
                    ),
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ImportReport(session: session),
                    MusicStatus(session: session),
                  ],
                ),
              ),
              Expanded(
                child: empty
                    ? _LibraryEmpty(
                        onSources: sources,
                        onImport: session.busy || session.importing
                            ? null
                            : _import,
                      )
                    : Builder(
                        builder: (context) {
                          final items = <WidgetBuilder>[];
                          void add(WidgetBuilder builder) => items.add(builder);

                          if (heroSong != null) {
                            add((_) => _nowPlayingRecord(session, heroSong));
                            add((_) => const SizedBox(height: 22));
                          }
                          if (query.isEmpty) {
                            add((_) => _weekly(session));
                            add((_) => const SizedBox(height: 16));
                          }
                          if (query.isEmpty &&
                              session.customPlaylists.isNotEmpty) {
                            add(
                              (_) => _SectionTitle(
                                title: '歌单',
                                detail: '${session.customPlaylists.length} 个',
                                action: TextButton(
                                  onPressed: session.busy || session.importing
                                      ? null
                                      : _createPlaylist,
                                  child: const Text('新建'),
                                ),
                              ),
                            );
                            add((_) => const SizedBox(height: 14));
                            add(
                              (_) => LayoutBuilder(
                                builder: (context, constraints) {
                                  final columns = constraints.maxWidth >= 520
                                      ? 3
                                      : 2;
                                  const gap = 14.0;
                                  final width =
                                      (constraints.maxWidth -
                                          (columns - 1) * gap) /
                                      columns;
                                  return Wrap(
                                    spacing: gap,
                                    runSpacing: 22,
                                    children: [
                                      for (final playlist
                                          in session.customPlaylists)
                                        SizedBox(
                                          width: width,
                                          child: _PlaylistCard(
                                            playlist: playlist,
                                            cover: _playlistCover(
                                              session,
                                              playlist,
                                            ),
                                            onTap: () =>
                                                _openPlaylist(playlist.id),
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            );
                            add((_) => const SizedBox(height: 34));
                          }
                          add(
                            (_) => _SectionTitle(
                              title: query.isEmpty ? '曲目' : '搜索结果',
                              detail: '${songs.length} 首',
                            ),
                          );
                          add((_) => const SizedBox(height: 4));
                          if (songs.isEmpty) {
                            add(
                              (_) => TianlaiEmptyMusicState(
                                query: query,
                                onImport: null,
                              ),
                            );
                          } else {
                            for (final song in songs) {
                              add((_) => _songRow(session, song, current));
                            }
                          }
                          if (recent.isNotEmpty) {
                            final scaler = MediaQuery.textScalerOf(context);
                            add((_) => const SizedBox(height: 30));
                            add(
                              (_) => _SectionTitle(
                                title: '最近播放',
                                detail: '${recent.length} 首',
                              ),
                            );
                            add((_) => const SizedBox(height: 14));
                            add(
                              (_) => SizedBox(
                                // 封面和间距固定，歌名与歌手各留一行放大后的高度。
                                height:
                                    140 +
                                    scaler.scale(14) * 1.5 +
                                    scaler.scale(11) * 1.6,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  clipBehavior: Clip.none,
                                  itemCount: recent.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 14),
                                  itemBuilder: (context, index) => _RecentCard(
                                    song: recent[index],
                                    cover: _cover(recent[index]),
                                    active:
                                        recent[index].reference.id ==
                                        current?.reference.id,
                                    onTap: () => _play(recent[index]),
                                  ),
                                ),
                              ),
                            );
                          }
                          add(
                            (_) => FutureBuilder<_RecordLinks>(
                              future: _links,
                              builder: (context, linkSnapshot) {
                                final linked = _linkedSongs(
                                  linkSnapshot.data?.values ?? const [],
                                );
                                final linkError =
                                    linkSnapshot.data?.failed == true
                                    ? '无法读取歌曲记录关联'
                                    : null;
                                if (linked.isEmpty && linkError == null) {
                                  return const SizedBox.shrink();
                                }
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 30),
                                    _SectionTitle(
                                      title: '留下过记录的歌',
                                      detail: '${linked.length} 首',
                                    ),
                                    const SizedBox(height: 4),
                                    if (linkError != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Text(
                                          linkError,
                                          style: text.bodySmall?.copyWith(
                                            color: scheme.error,
                                          ),
                                        ),
                                      ),
                                    for (final item in linked)
                                      _songRow(
                                        session,
                                        item.song,
                                        current,
                                        tag: '${item.noteCount} 条记录',
                                        meta: joinMeta([
                                          item.song.reference.artist,
                                          if (item.lastAt case final at?)
                                            '最近 ${dateOnlyLabel(at)}',
                                        ]),
                                      ),
                                  ],
                                );
                              },
                            ),
                          );

                          return ListView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                            itemCount: items.length,
                            itemBuilder: (context, index) =>
                                items[index](context),
                          );
                        },
                      ),
              ),
              if (widget.showPlayerBar && current != null)
                _inlinePlayerBar(session),
            ],
          ),
        ),
      );
    },
  );

  Widget _weekly(MusicSession session) {
    final listened = session.library.listenedThisWeek(DateTime.now());
    final listeningLabel = listened == null
        ? '—'
        : listened.inMinutes < 1
        ? '不足 1 分钟'
        : listened.inHours == 0
        ? '${listened.inMinutes} 分钟'
        : '${listened.inHours} 小时 ${listened.inMinutes % 60} 分钟';
    final text = Theme.of(context).textTheme;
    final numeral = text.titleMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return FutureBuilder<_RecordLinks>(
      future: _links,
      builder: (context, snapshot) {
        final songIds = session.songs.map((song) => song.reference.id).toSet();
        final data = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        final linked = data?.values
            .where(
              (link) => link.noteCount > 0 && songIds.contains(link.songId),
            )
            .map((link) => link.songId)
            .toSet()
            .length;
        final known =
            widget.loadRecordLinks != null &&
            data?.failed == false &&
            linked != null;
        final linkDetail = known
            ? '$linked / ${songIds.length} 首曲目'
            : widget.loadRecordLinks == null
            ? null
            : data?.failed == true
            ? '无法读取关联数据'
            : '正在读取关联数据';
        return DecoratedBox(
          decoration: _glassShape,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in [
                  (
                    '本周聆听',
                    listeningLabel,
                    session.library.listeningFailure ??
                        (listened == null ? '暂无实测时长' : null),
                  ),
                  if (widget.loadRecordLinks != null)
                    (
                      '已关联记录',
                      known
                          ? '${(linked * 100 / songIds.length).round()}%'
                          : '—',
                      linkDetail,
                    ),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.$1, style: text.bodySmall),
                          Text(item.$2, style: numeral),
                          if (item.$3 case final detail?)
                            Text(detail, style: text.bodySmall),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 当前唱片：封面回到主角位置。列表滚走时，它是页面本身的「正在听」。

  Widget _nowPlayingRecord(MusicSession session, LocalSong song) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isCurrent = session.current?.reference.id == song.reference.id;
    final playing = isCurrent && session.playback.playing;
    final detail = joinMeta([song.reference.artist, song.album]);
    final progress = isCurrent ? musicProgress(session, song) : null;
    return Semantics(
      button: true,
      container: true,
      label: [
        playing ? '正在播放' : '继续播放',
        song.reference.title,
        if (detail.isNotEmpty) detail,
        if (progress != null)
          '${progress.position == null ? '进度不可用' : formatTime(progress.position!)} / ${formatTime(progress.duration)}',
      ].join(' · '),
      child: Material(
        color: _glass,
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // 没在播放这首歌时，点一下就从它开始，而不是打开一个空播放器。
          onTap: isCurrent ? _openPlayer : () => _play(song),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Stack(
                  children: [
                    MusicCover(file: _cover(song), active: playing, size: 88),
                    if (playing)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(height: 3, color: scheme.primary),
                      ),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playing ? '正在播放' : '上次听到',
                        style: text.labelSmall?.copyWith(
                          color: playing ? scheme.primary : null,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        song.reference.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleLarge?.copyWith(
                          fontSize: 21,
                          height: 1.32,
                        ),
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          '${progress.position == null ? '—' : formatTime(progress.position!)} / ${formatTime(progress.duration)}',
                          style: text.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _songRow(
    MusicSession session,
    LocalSong song,
    LocalSong? current, {
    String? meta,
    String? tag,
  }) {
    final playing = song.reference.id == current?.reference.id;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final secondary = joinMeta([
      meta ?? song.reference.artist,
      if (meta == null) song.album,
    ]);
    final numeral = TextStyle(
      fontFamily: 'monospace',
      fontSize: 11.5,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: .7),
          ),
        ),
      ),
      child: InkWell(
        onTap: session.busy ? null : () => _play(song),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              // 封面回到列表里：这是音乐应用，不是书的附录。
              Stack(
                children: [
                  MusicCover(file: _cover(song), active: playing, size: 46),
                  if (playing)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(height: 3, color: scheme.primary),
                    ),
                ],
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.reference.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        fontSize: 16.5,
                        height: 1.3,
                        color: playing ? scheme.primary : null,
                      ),
                    ),
                    if (secondary.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        secondary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (tag != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    tag,
                    style: text.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              Text(formatTime(song.duration), style: numeral),
              PopupMenuButton<_SongAction>(
                tooltip: '歌曲操作',
                padding: EdgeInsets.zero,
                iconSize: 18,
                icon: TianlaiIcon(
                  TianlaiGlyph.more,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                onSelected: (action) => switch (action) {
                  _SongAction.addToPlaylist => _addToPlaylist(song),
                  _SongAction.edit => _editSong(song),
                  _SongAction.cover => _pickCover(song),
                  _SongAction.removeCover => _removeCover(song),
                  _SongAction.remove => _deleteSong(song),
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: _SongAction.cover,
                    child: Text('更换封面'),
                  ),
                  if (song.coverFileName != null)
                    const PopupMenuItem(
                      value: _SongAction.removeCover,
                      child: Text('移除封面'),
                    ),
                  const PopupMenuItem(
                    value: _SongAction.addToPlaylist,
                    child: Text('加入歌单'),
                  ),
                  const PopupMenuItem(
                    value: _SongAction.edit,
                    child: Text('编辑歌曲信息'),
                  ),
                  PopupMenuItem(
                    value: _SongAction.remove,
                    child: Text(
                      '从曲库移除',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 宿主没有提供全局播放条时才使用的页内播放条。
  Widget _inlinePlayerBar(MusicSession session) {
    final current = session.current!;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: InkWell(
          onTap: _openPlayer,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 7, 12, 7),
            child: Row(
              children: [
                MusicCover(
                  file: _cover(current),
                  active: session.playback.playing,
                  size: 42,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        current.reference.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(fontSize: 15.5),
                      ),
                      if (current.reference.artist.isNotEmpty)
                        Text(
                          current.reference.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: session.playback.playing ? '暂停' : '播放',
                  onPressed: session.busy ? null : session.toggle,
                  icon: TianlaiIcon(
                    session.playback.playing
                        ? TianlaiGlyph.pause
                        : TianlaiGlyph.play,
                    size: 20,
                  ),
                ),
                IconButton(
                  tooltip: '播放队列',
                  onPressed: () => showMusicQueue(context, session),
                  icon: const Icon(Icons.queue_music),
                ),
                IconButton(
                  tooltip: '为当前歌曲新建记录',
                  onPressed: () {
                    final captured = session.current?.reference;
                    if (captured != null) {
                      widget.onCreateRecord(captured);
                    }
                  },
                  icon: const TianlaiIcon(TianlaiGlyph.pen, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 只保留曲库里还能播放的歌，避免死链。
  List<({LocalSong song, int noteCount, DateTime? lastAt})> _linkedSongs(
    List<SongRecordLink> links,
  ) {
    final result = <({LocalSong song, int noteCount, DateTime? lastAt})>[];
    for (final link in links) {
      final song = widget.session.songs
          .where((value) => value.reference.id == link.songId)
          .firstOrNull;
      if (song == null) continue;
      result.add((song: song, noteCount: link.noteCount, lastAt: link.lastAt));
    }
    result.sort((a, b) {
      final left = a.lastAt;
      final right = b.lastAt;
      if (left == null && right == null) return 0;
      if (left == null) return 1;
      if (right == null) return -1;
      return right.compareTo(left);
    });
    return result;
  }
}

enum _SongAction { addToPlaylist, edit, cover, removeCover, remove }

const _newPlaylistChoice = '__new_playlist__';

/// 歌曲行「加入歌单」的选择面板；已在歌单里的行不可重复添加。
class _AddToPlaylistSheet extends StatelessWidget {
  const _AddToPlaylistSheet({required this.session, required this.song});

  final MusicSession session;
  final LocalSong song;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('加入歌单', style: text.titleLarge),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  ListTile(
                    leading: const Icon(Icons.add_rounded),
                    title: const Text('新建歌单'),
                    onTap: () => Navigator.pop(context, _newPlaylistChoice),
                  ),
                  for (final playlist in session.customPlaylists)
                    ListTile(
                      leading: Icon(
                        Icons.queue_music_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                      title: Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        playlist.songIds.contains(song.reference.id)
                            ? '已在歌单中'
                            : '${playlist.songIds.length} 首',
                      ),
                      enabled: !playlist.songIds.contains(song.reference.id),
                      onTap: () => Navigator.pop(context, playlist.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String dateOnlyLabel(DateTime value) {
  final local = value.toLocal();
  return '${local.month}月${local.day}日';
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.detail, this.action});

  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: Text(title, style: text.titleLarge)),
        Text(
          detail,
          style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        if (action != null)
          Padding(padding: const EdgeInsets.only(left: 8), child: action),
      ],
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.cover,
    required this.onTap,
  });

  final MusicPlaylist playlist;
  final File? cover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final placeholder = Center(
      child: Icon(
        Icons.queue_music_rounded,
        size: 30,
        color: scheme.onSurfaceVariant,
      ),
    );
    return InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: ColoredBox(
                color: scheme.surfaceContainer,
                child: cover == null
                    ? placeholder
                    : Image.file(
                        cover!,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        errorBuilder: (_, _, _) => placeholder,
                      ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            playlist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 1),
          Text(
            '${playlist.songIds.length} 首',
            style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _LibraryEmpty extends StatelessWidget {
  const _LibraryEmpty({this.onImport, required this.onSources});

  final VoidCallback? onImport;
  final VoidCallback onSources;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final large = MediaQuery.textScalerOf(context).scale(16) > 23;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('还没有本地音乐', style: text.headlineSmall),
                    const SizedBox(height: 8),
                    Text(
                      '选首歌，边听边写下此刻。',
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (!large) ...[
                const SizedBox(width: 10),
                const ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: 104,
                    child: VinylDisc(playing: false),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 24),
          Divider(height: 1, color: scheme.outlineVariant),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const TianlaiIcon(TianlaiGlyph.importFile, size: 22),
            title: const Text('导入本地音乐'),
            subtitle: const Text('从手机中选择音频文件'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onImport,
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.folder_open_outlined),
            title: const Text('从文件夹导入'),
            subtitle: const Text('选择音乐目录或查看其他来源'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onSources,
          ),
        ],
      ),
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({
    required this.song,
    required this.cover,
    required this.active,
    required this.onTap,
  });

  final LocalSong song;
  final File? cover;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '播放 ${song.reference.title}',
      child: SizedBox(
        width: 130,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 130,
                height: 130,
                child: _RecentCover(file: cover, active: active),
              ),
              const SizedBox(height: 9),
              Text(
                song.reference.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(fontSize: 14),
              ),
              if (song.reference.artist.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  song.reference.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class TianlaiEmptyMusicState extends StatelessWidget {
  const TianlaiEmptyMusicState({super.key, required this.query, this.onImport});
  final String query;
  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(query.isEmpty ? '还没有本地音乐' : '没有匹配的歌曲', style: text.titleLarge),
          if (query.isEmpty && onImport != null) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: onImport,
              icon: const TianlaiIcon(TianlaiGlyph.importFile, size: 18),
              label: const Text('导入本地音乐'),
            ),
          ],
        ],
      ),
    );
  }
}

class _SongMetadataDialog extends StatefulWidget {
  const _SongMetadataDialog({required this.song});
  final LocalSong song;

  @override
  State<_SongMetadataDialog> createState() => _SongMetadataDialogState();
}

class _SongMetadataDialogState extends State<_SongMetadataDialog> {
  late final TextEditingController _title;
  late final TextEditingController _artist;
  late final TextEditingController _album;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.song.reference.title);
    _artist = TextEditingController(text: widget.song.reference.artist);
    _album = TextEditingController(text: widget.song.album ?? '');
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _album.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('编辑歌曲信息'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: '歌名'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _artist,
            decoration: const InputDecoration(labelText: '歌手'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _album,
            decoration: const InputDecoration(labelText: '专辑（可留空）'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          title: _title.text,
          artist: _artist.text,
          album: _album.text,
        )),
        child: const Text('保存'),
      ),
    ],
  );
}

class _ImportReport extends StatelessWidget {
  const _ImportReport({required this.session});
  final MusicSession session;

  @override
  Widget build(BuildContext context) {
    final outcomes = session.lastImport;
    if (outcomes.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final failed = outcomes.where((outcome) => !outcome.ok).length;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
      decoration: _glassShape,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  failed == 0
                      ? '导入结果 · ${outcomes.length} 首全部入库'
                      : '导入结果 · $failed 首未入库',
                  style: text.titleMedium,
                ),
              ),
              IconButton(
                tooltip: '收起导入结果',
                onPressed: session.clearImportReport,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          for (final outcome in outcomes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    outcome.ok
                        ? Icons.check_circle_outline_rounded
                        : Icons.error_outline_rounded,
                    size: 16,
                    color: outcome.ok ? scheme.onSurfaceVariant : scheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          outcome.duplicate
                              ? '${outcome.fileName} · 已在曲库'
                              : outcome.fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall,
                        ),
                        if (outcome.failure case final reason?)
                          Text(
                            reason,
                            style: text.bodySmall?.copyWith(
                              color: scheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RecentCover extends StatelessWidget {
  const _RecentCover({this.file, required this.active});

  final File? file;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          active ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
          color: active ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    );
    final image = file == null
        ? fallback
        : Image.file(
            file!,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => fallback,
          );
    return ClipRRect(borderRadius: BorderRadius.circular(2), child: image);
  }
}
