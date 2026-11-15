import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'music_session.dart';
import 'music_widgets.dart';
import 'player_screen.dart';
import 'song.dart';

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
    required this.recordsBuilder,
    this.loadRecordLinks,
  });

  final Directory storageDirectory;
  final ValueChanged<SongReference> onCreateRecord;
  final Widget Function(BuildContext, SongReference) recordsBuilder;

  /// 宿主提供的歌曲—记录关联来源；为空时首页不显示关联区块。
  final Future<List<SongRecordLink>> Function()? loadRecordLinks;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  late Future<MusicSession> _session;

  @override
  void initState() {
    super.initState();
    _session = openMusicSession(widget.storageDirectory);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<MusicSession>(
    future: _session,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Padding(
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
                    _session = openMusicSession(widget.storageDirectory);
                  }),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        );
      }
      final session = snapshot.data;
      if (session == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return MusicLibraryView(
        session: session,
        onCreateRecord: widget.onCreateRecord,
        recordsBuilder: widget.recordsBuilder,
        loadRecordLinks: widget.loadRecordLinks,
      );
    },
  );
}

class MusicLibraryView extends StatefulWidget {
  const MusicLibraryView({
    super.key,
    required this.session,
    required this.onCreateRecord,
    required this.recordsBuilder,
    this.loadRecordLinks,
  });

  final MusicSession session;
  final ValueChanged<SongReference> onCreateRecord;
  final Widget Function(BuildContext, SongReference) recordsBuilder;
  final Future<List<SongRecordLink>> Function()? loadRecordLinks;

  @override
  State<MusicLibraryView> createState() => _MusicLibraryViewState();
}

class _MusicLibraryViewState extends State<MusicLibraryView> {
  String _query = '';
  final TextEditingController _search = TextEditingController();
  late Future<List<SongRecordLink>> _links;
  String? _linksError;

  @override
  void initState() {
    super.initState();
    _links = _loadLinks();
  }

  Future<List<SongRecordLink>> _loadLinks() async {
    final load = widget.loadRecordLinks;
    if (load == null) return const [];
    try {
      final links = await load();
      if (mounted) setState(() => _linksError = null);
      return links;
    } catch (error) {
      if (mounted) setState(() => _linksError = '无法读取歌曲记录关联：$error');
      return const [];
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
      final result = await FilePicker.platform.pickFiles(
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
        allowMultiple: true,
        withData: false,
      );
      if (result == null) {
        widget.session.inform('已取消选择，曲库保持不变');
        return;
      }
      final files = result.files
          .where((file) => file.path != null)
          .map((file) => File(file.path!))
          .toList();
      final unavailable = result.files
          .where((file) => file.path == null)
          .map((file) => file.name)
          .join('、');
      if (files.isNotEmpty) await widget.session.importFiles(files);
      if (unavailable.isNotEmpty) {
        widget.session.reportFailure(
          '以下文件无法取得本机路径：$unavailable；请先下载到本机后重新选择',
          preserveMessage: files.isNotEmpty,
        );
      }
      if (mounted) _reloadLinks();
    } on PlatformException catch (error) {
      widget.session.reportFailure(
        '无法打开系统文件选择器：${error.message ?? error.code}',
      );
    }
  }

  void _openPlayer() => Navigator.of(context).push(
    musicPlayerRoute(
      context,
      (_) => MusicPlayerScreen(
        session: widget.session,
        onCreateRecord: widget.onCreateRecord,
        recordsBuilder: widget.recordsBuilder,
      ),
    ),
  );

  Future<void> _play(LocalSong song) async {
    if (widget.session.busy) return;
    final index = widget.session.queueSongs.indexWhere(
      (queued) => queued.reference.id == song.reference.id,
    );
    if (index < 0) {
      widget.session.reportFailure('这首歌已不在播放队列，请在全部歌曲里重新打开');
      return;
    }
    await widget.session.select(index, play: true);
    if (mounted) _openPlayer();
  }

  File? _cover(LocalSong song) => song.coverFileName == null
      ? null
      : widget.session.library.coverFileFor(song);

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
      return ColoredBox(
        color: scheme.surface,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  children: [
                    Text('我的音乐', style: text.headlineLarge),
                    const SizedBox(height: 4),
                    Text(
                      current == null
                          ? '本地歌曲、最近播放，和那些留下过记录的旋律。'
                          : '正在听 · ${current.reference.artist}',
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _search,
                      onChanged: (value) => setState(() => _query = value),
                      decoration: const InputDecoration(
                        hintText: '搜索本地歌曲、艺人',
                        prefixIcon: Icon(Icons.search, size: 21),
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (current == null)
                      Container(
                        padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.library_music_outlined,
                              color: scheme.onSurfaceVariant,
                              size: 28,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('从第一首歌开始', style: text.titleMedium),
                                  const SizedBox(height: 4),
                                  Text(
                                    '导入本地音乐，之后可以在播放时留下记录。',
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Material(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: _openPlayer,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                            child: Row(
                              children: [
                                _SongCover(
                                  file: _cover(current),
                                  active: session.playback.playing,
                                  size: 48,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        session.playback.playing
                                            ? '正在播放'
                                            : '暂停中',
                                        style: text.labelMedium?.copyWith(
                                          color: session.playback.playing
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        current.reference.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: text.titleMedium,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: '打开播放器',
                                  onPressed: _openPlayer,
                                  icon: const Icon(Icons.open_in_full_rounded),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton.tonalIcon(
                      onPressed: session.busy || session.importing
                          ? null
                          : _import,
                      icon: const Icon(Icons.file_upload_outlined),
                      label: const Text('选择本地音乐'),
                    ),
                    if (session.importing) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],
                    MusicStatus(session: session),
                    if (recent.isNotEmpty) ...[
                      const SizedBox(height: 26),
                      _SectionTitle(
                        title: '最近播放',
                        detail: '${recent.length} 首',
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 160,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: recent.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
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
                    ],
                    FutureBuilder<List<SongRecordLink>>(
                      future: _links,
                      builder: (context, linkSnapshot) {
                        final linked = _linkedSongs(
                          linkSnapshot.data ?? const [],
                        );
                        final linkError = _linksError;
                        if (linked.isEmpty && linkError == null) {
                          return const SizedBox.shrink();
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 26),
                            _SectionTitle(
                              title: '留下过记录的歌',
                              detail: '${linked.length} 首',
                            ),
                            const SizedBox(height: 8),
                            if (linkError != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  linkError,
                                  style: text.bodySmall?.copyWith(
                                    color: scheme.error,
                                  ),
                                ),
                              ),
                            for (final item in linked)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: _SongCover(
                                  file: _cover(item.song),
                                  active: false,
                                  size: 44,
                                ),
                                title: Text(
                                  item.song.reference.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  [
                                    item.song.reference.artist,
                                    '${item.noteCount} 条记录',
                                    if (item.lastAt case final at?)
                                      '最近 ${dateOnlyLabel(at)}',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Icon(
                                  Icons.play_circle_outline_rounded,
                                  color: scheme.onSurfaceVariant,
                                ),
                                onTap: () => _play(item.song),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 26),
                    _SectionTitle(
                      title: '全部歌曲',
                      detail: '${session.songs.length} 首',
                    ),
                    const SizedBox(height: 12),
                    if (songs.isEmpty) TianlaiEmptyMusicState(query: query),
                    ...songs.map(
                      (song) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(
                              10,
                              6,
                              8,
                              6,
                            ),
                            leading: _SongCover(
                              file: _cover(song),
                              active:
                                  song.reference.id == current?.reference.id,
                            ),
                            title: Text(
                              song.reference.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${song.reference.artist} · ${formatTime(song.duration)} · 本地副本',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            selected:
                                song.reference.id == current?.reference.id,
                            onTap: session.busy ? null : () => _play(song),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (current != null)
                Material(
                  color: scheme.surfaceContainerHigh,
                  child: InkWell(
                    onTap: _openPlayer,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
                      child: Row(
                        children: [
                          _SongCover(
                            file: _cover(current),
                            active: session.playback.playing,
                            size: 42,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              current.reference.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: session.playback.playing ? '暂停' : '播放',
                            onPressed: session.busy ? null : session.toggle,
                            icon: Icon(
                              session.playback.playing
                                  ? Icons.pause
                                  : Icons.play_arrow,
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
                            icon: const Icon(Icons.edit_note),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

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

String dateOnlyLabel(DateTime value) {
  final local = value.toLocal();
  return '${local.month}月${local.day}日';
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.detail});
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: Text(title, style: text.titleLarge)),
        Text(detail, style: text.bodySmall),
      ],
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
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '播放 ${song.reference.title}',
      child: SizedBox(
        width: 108,
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _RecentCover(file: cover, active: active),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    song.reference.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelLarge,
                  ),
                  Text(
                    song.reference.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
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
      color: active ? scheme.primary : scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          active ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
          color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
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
    return ClipRRect(borderRadius: BorderRadius.circular(13), child: image);
  }
}

class TianlaiEmptyMusicState extends StatelessWidget {
  const TianlaiEmptyMusicState({super.key, required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
      child: Column(
        children: [
          Icon(
            query.isEmpty
                ? Icons.library_music_outlined
                : Icons.search_off_rounded,
            size: 38,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(query.isEmpty ? '还没有本地音乐' : '没有匹配的歌曲', style: text.titleMedium),
          const SizedBox(height: 8),
          Text(
            query.isEmpty ? '选择普通音乐文件，校验后保存在本机。' : '试试其他关键词。',
            textAlign: TextAlign.center,
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _SongCover extends StatelessWidget {
  const _SongCover({this.file, required this.active, this.size = 50});
  final File? file;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: active ? scheme.primary : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(
        active ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
        color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
      ),
    );
    if (file == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: Image.file(
        file!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
