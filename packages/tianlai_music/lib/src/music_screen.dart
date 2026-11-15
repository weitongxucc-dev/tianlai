import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'music_session.dart';
import 'music_widgets.dart';
import 'player_screen.dart';
import 'song.dart';

class MusicScreen extends StatefulWidget {
  const MusicScreen({
    super.key,
    required this.storageDirectory,
    required this.onCreateRecord,
    required this.recordsBuilder,
  });

  final Directory storageDirectory;
  final ValueChanged<SongReference> onCreateRecord;
  final Widget Function(BuildContext, SongReference) recordsBuilder;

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
  });

  final MusicSession session;
  final ValueChanged<SongReference> onCreateRecord;
  final Widget Function(BuildContext, SongReference) recordsBuilder;

  @override
  State<MusicLibraryView> createState() => _MusicLibraryViewState();
}

class _MusicLibraryViewState extends State<MusicLibraryView> {
  String _query = '';
  final TextEditingController _search = TextEditingController();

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
    } on PlatformException catch (error) {
      widget.session.reportFailure(
        '无法打开系统文件选择器：${error.message ?? error.code}',
      );
    }
  }

  void _openPlayer() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicPlayerScreen(
          session: widget.session,
          onCreateRecord: widget.onCreateRecord,
          recordsBuilder: widget.recordsBuilder,
        ),
      ),
    );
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
      return ColoredBox(
        color: scheme.surface,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('音乐', style: text.headlineLarge),
                              const SizedBox(height: 4),
                              Text(
                                current == null
                                    ? '从一首歌开始，留下今天。'
                                    : '正在听 · ${current.reference.artist}',
                                style: text.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '导入本地音乐',
                          onPressed: session.busy || session.importing
                              ? null
                              : _import,
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _search,
                      onChanged: (value) => setState(() => _query = value),
                      decoration: InputDecoration(
                        hintText: '搜索本地歌曲、艺人',
                        prefixIcon: const Icon(Icons.search, size: 21),
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (current == null)
                      Container(
                        padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.library_music_outlined,
                              color: scheme.primary,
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
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: _openPlayer,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                            child: Row(
                              children: [
                                _SongCover(
                                  file: current.coverFileName == null
                                      ? null
                                      : widget.session.library.coverFileFor(
                                          current,
                                        ),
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
                                        '正在播放',
                                        style: text.labelMedium?.copyWith(
                                          color: scheme.primary,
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
                    const SizedBox(height: 26),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: Text('全部歌曲', style: text.titleLarge)),
                        Text(
                          '${session.songs.length} 首',
                          style: text.bodySmall,
                        ),
                      ],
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
                              file: song.coverFileName == null
                                  ? null
                                  : widget.session.library.coverFileFor(song),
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
                            onTap: session.busy
                                ? null
                                : () async {
                                    final index = session.queueSongs.indexWhere(
                                      (queued) =>
                                          queued.reference.id ==
                                          song.reference.id,
                                    );
                                    await session.select(index, play: true);
                                    if (mounted) _openPlayer();
                                  },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (current != null)
                Material(
                  color: scheme.surfaceContainerHighest,
                  child: InkWell(
                    onTap: _openPlayer,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
                      child: Row(
                        children: [
                          _SongCover(
                            file: current.coverFileName == null
                                ? null
                                : widget.session.library.coverFileFor(current),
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
            color: Theme.of(context).colorScheme.primary,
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
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: active
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(
        active ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
        color: active
            ? Colors.white
            : Theme.of(context).colorScheme.onSurfaceVariant,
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
