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
      return ColoredBox(
        color: Colors.white,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '音乐',
                            style: TextStyle(
                              fontSize: 28,
                              color: Color(0xff182b41),
                              fontWeight: FontWeight.w600,
                            ),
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
                    const SizedBox(height: 18),
                    TextField(
                      controller: _search,
                      onChanged: (value) => setState(() => _query = value),
                      decoration: InputDecoration(
                        hintText: '搜索本地歌曲、艺人',
                        prefixIcon: const Icon(Icons.search, size: 21),
                        filled: true,
                        fillColor: const Color(0xffeff3f8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(30),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xff142f4b), Color(0xff205c66)],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '天籁之声 · 本地音乐',
                            style: TextStyle(color: Color(0xffbfd6e7)),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            '给路上的时间，\n留一首歌。',
                            style: TextStyle(
                              fontSize: 25,
                              height: 1.5,
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  current?.reference.title ?? '从自己的第一首音乐开始',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xffd3e7ed),
                                  ),
                                ),
                              ),
                              if (current != null)
                                IconButton.filledTonal(
                                  tooltip: '打开播放器',
                                  onPressed: _openPlayer,
                                  icon: const Icon(Icons.play_arrow),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    OutlinedButton.icon(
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
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '全部歌曲',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                              color: Color(0xff182b41),
                            ),
                          ),
                        ),
                        Text(
                          '${session.songs.length} 首',
                          style: const TextStyle(color: Colors.blueGrey),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (songs.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.library_music_outlined,
                              size: 48,
                              color: Color(0xff7890aa),
                            ),
                            const SizedBox(height: 16),
                            Text(query.isEmpty ? '还没有本地音乐' : '没有匹配的歌曲'),
                            const SizedBox(height: 8),
                            Text(
                              query.isEmpty
                                  ? '选择手机上的普通音乐文件，校验后保存在本机。'
                                  : '试试其他关键词。',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.blueGrey),
                            ),
                          ],
                        ),
                      ),
                    ...songs.map(
                      (song) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xffedf3f8),
                          child: Icon(
                            song.reference.id == current?.reference.id
                                ? Icons.graphic_eq
                                : Icons.music_note,
                            color: const Color(0xff365a78),
                          ),
                        ),
                        title: Text(
                          song.reference.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${song.reference.artist} · ${formatTime(song.duration)} · 本地副本',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        selected: song.reference.id == current?.reference.id,
                        onTap: session.busy
                            ? null
                            : () async {
                                final index = session.queueSongs.indexWhere(
                                  (queued) =>
                                      queued.reference.id == song.reference.id,
                                );
                                await session.select(index, play: true);
                                if (mounted) _openPlayer();
                              },
                      ),
                    ),
                  ],
                ),
              ),
              if (current != null)
                Material(
                  color: const Color(0xfff5f8fc),
                  child: InkWell(
                    onTap: _openPlayer,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.album_outlined,
                            color: Color(0xff31516d),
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
