import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'music_library.dart';
import 'music_session.dart';
import 'music_widgets.dart';
import 'song.dart';

/// 单个歌单的详情：按歌单顺序播放、移出歌曲、拖动排序、重命名和删除。
class MusicPlaylistScreen extends StatefulWidget {
  const MusicPlaylistScreen({
    super.key,
    required this.session,
    required this.playlistId,
    required this.onOpenPlayer,
  });

  final MusicSession session;
  final String playlistId;
  final VoidCallback onOpenPlayer;

  @override
  State<MusicPlaylistScreen> createState() => _MusicPlaylistScreenState();
}

class _MusicPlaylistScreenState extends State<MusicPlaylistScreen> {
  bool _queue = false;
  @override
  void initState() {
    super.initState();
    // 整理已退出曲库的索引引用，保留等待重新定位的歌曲。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.session.healPlaylist(widget.playlistId));
    });
  }

  MusicPlaylist? _playlist(MusicSession session) =>
      session.playlistById(widget.playlistId);

  File? _cover(MusicSession session, LocalSong song) =>
      song.coverFileName == null ? null : session.library.coverFileFor(song);

  void _showFailure(MusicSession session) {
    final failure = session.failure;
    if (failure == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(failure)));
  }

  Future<void> _play(MusicSession session, int startIndex) async {
    if (session.busy) return;
    await session.selectPlaylist(
      widget.playlistId,
      play: true,
      startIndex: startIndex,
    );
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (session.failure != null) {
      _showFailure(session);
      return;
    }
    if (session.playback.error == null && session.current != null) {
      widget.onOpenPlayer();
    }
  }

  Future<void> _remove(MusicSession session, LocalSong song) async {
    if (session.busy) return;
    await session.removeSongFromPlaylist(widget.playlistId, song.reference.id);
    if (!mounted) return;
    _showFailure(session);
  }

  Future<void> _rename(MusicSession session, MusicPlaylist playlist) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => PlaylistNameDialog(
        title: '重命名歌单',
        initialName: playlist.name,
        confirmLabel: '保存',
        existingNames: [
          for (final value in session.playlists)
            if (value.id != playlist.id) value.name,
        ],
      ),
    );
    if (name == null || !mounted) return;
    await session.renamePlaylist(playlist.id, name);
    if (!mounted) return;
    _showFailure(session);
  }

  Future<void> _delete(MusicSession session, MusicPlaylist playlist) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除歌单《${playlist.name}》？'),
        content: const Text('不删除歌曲文件，也不影响其他歌单。'),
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
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await session.deletePlaylist(playlist.id);
    if (!mounted) return;
    final failure = session.failure;
    if (failure != null) {
      messenger.showSnackBar(SnackBar(content: Text(failure)));
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.session,
    builder: (context, _) {
      final session = widget.session;
      final scheme = Theme.of(context).colorScheme;
      final text = Theme.of(context).textTheme;
      final playlist = _playlist(session);
      if (playlist == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('歌单')),
          body: Center(child: Text('歌单已不存在', style: text.bodyMedium)),
        );
      }
      final queue = session.queueSongs;
      final entries = <({LocalSong song, String id})>[
        for (final id in playlist.songIds)
          if (session.songs.where((song) => song.reference.id == id).firstOrNull
              case final song?)
            (song: song, id: id),
      ];
      return Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          backgroundColor: scheme.surface,
          title: Text(
            playlist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            PopupMenuButton<_PlaylistAction>(
              tooltip: '歌单操作',
              onSelected: (action) => switch (action) {
                _PlaylistAction.rename => _rename(session, playlist),
                _PlaylistAction.delete => _delete(session, playlist),
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: _PlaylistAction.rename,
                  child: Text('重命名'),
                ),
                PopupMenuItem(
                  value: _PlaylistAction.delete,
                  child: Text(
                    '删除歌单',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('歌单曲目 (${entries.length})'),
                  selected: !_queue,
                  onSelected: (_) => setState(() => _queue = false),
                ),
                ChoiceChip(
                  label: Text('播放队列 (${queue.length})'),
                  selected: _queue,
                  onSelected: (_) => setState(() => _queue = true),
                ),
              ],
            ),
            if (_queue)
              Expanded(
                child: queue.isEmpty
                    ? const Center(child: Text('播放队列为空'))
                    : ListView.builder(
                        itemCount: queue.length,
                        itemBuilder: (context, i) {
                          final song = queue[i];
                          return ListTile(
                            selected: session.playback.index == i,
                            title: Text(song.reference.title),
                            subtitle: Text(song.reference.artist),
                            onTap: session.busy
                                ? null
                                : () => session.select(i, play: true),
                            trailing: IconButton(
                              tooltip: '移出队列',
                              onPressed: session.busy
                                  ? null
                                  : () => session.removeFromQueue(i),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                          );
                        },
                      ),
              )
            else
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.queue_music_rounded,
                                size: 40,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 14),
                              Text('歌单还是空的', style: text.titleMedium),
                            ],
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${entries.length} 首',
                                    style: text.bodyMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                FilledButton.icon(
                                  onPressed: session.busy
                                      ? null
                                      : () => _play(session, 0),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('播放'),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ReorderableListView.builder(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                              itemCount: entries.length,
                              buildDefaultDragHandles: false,
                              onReorder: (oldIndex, newIndex) {
                                if (!session.busy &&
                                    entries.length == playlist.songIds.length) {
                                  unawaited(
                                    session.reorderPlaylist(
                                      playlist.id,
                                      oldIndex,
                                      newIndex,
                                    ),
                                  );
                                }
                              },
                              itemBuilder: (context, index) {
                                final entry = entries[index];
                                final song = entry.song;
                                final playing =
                                    session.activePlaylistId == playlist.id &&
                                    session.current?.reference.id ==
                                        song.reference.id;
                                return Material(
                                  key: ValueKey('${playlist.id}-${entry.id}'),
                                  color: Colors.transparent,
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: MusicCover(
                                      file: _cover(session, song),
                                      active: playing,
                                      size: 46,
                                    ),
                                    title: Text(
                                      song.reference.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.titleMedium?.copyWith(
                                        fontSize: 16.5,
                                        fontWeight: playing
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: playing ? scheme.primary : null,
                                      ),
                                    ),
                                    subtitle: Text(
                                      joinMeta([
                                        song.reference.artist,
                                        formatTime(song.duration),
                                      ]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.bodySmall,
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: '移出歌单',
                                          onPressed: session.busy
                                              ? null
                                              : () => _remove(session, song),
                                          icon: const Icon(
                                            Icons.remove_circle_outline_rounded,
                                          ),
                                        ),
                                        Semantics(
                                          label: '拖动调整顺序',
                                          child: ReorderableDragStartListener(
                                            index: index,
                                            child: Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: Icon(
                                                Icons.drag_handle_rounded,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    onTap: session.busy
                                        ? null
                                        : () => _play(session, index),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: MusicStatus(session: session),
            ),
          ],
        ),
      );
    },
  );
}

enum _PlaylistAction { rename, delete }

/// 新建和重命名共用的名称输入；重名在本地先拦下，不关闭对话框。
class PlaylistNameDialog extends StatefulWidget {
  const PlaylistNameDialog({
    super.key,
    required this.title,
    required this.existingNames,
    this.initialName = '',
    this.confirmLabel = '创建',
  });

  final String title;
  final Iterable<String> existingNames;
  final String initialName;
  final String confirmLabel;

  @override
  State<PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<PlaylistNameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _name.text.trim();
    if (value.isEmpty) {
      setState(() => _error = '歌单名称不能为空');
      return;
    }
    if (value.length > 80) {
      setState(() => _error = '歌单名称不能超过 80 个字符');
      return;
    }
    final folded = value.toLowerCase();
    if (widget.existingNames.any(
      (name) => name.trim().toLowerCase() == folded,
    )) {
      setState(() => _error = '已有同名歌单');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: '歌单名称'),
          ),
          if (_error case final message?) ...[
            const SizedBox(height: 8),
            Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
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
      FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
    ],
  );
}
