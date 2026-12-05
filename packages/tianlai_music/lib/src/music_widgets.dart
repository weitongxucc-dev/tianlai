import 'dart:io';

import 'package:flutter/material.dart';

import 'music_session.dart';
import 'song.dart';

/// 歌曲列表统一的方形封面；缺失或解码失败时回到中性占位。
class MusicCover extends StatelessWidget {
  const MusicCover({
    super.key,
    this.file,
    required this.active,
    this.size = 50,
  });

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
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Icon(
        active ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
        color: active ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
    if (file == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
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

class MusicStatus extends StatelessWidget {
  const MusicStatus({super.key, required this.session, this.dark = false});
  final MusicSession session;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final error = session.failure ?? session.playback.error;
    final text = error ?? session.message;
    if (text == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              error != null
                  ? Icons.error_outline_rounded
                  : Icons.info_outline_rounded,
              size: 18,
              color: error != null ? scheme.error : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: error != null ? scheme.error : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 用「 · 」连接非空片段；缺失的艺人/专辑不会留下前导分隔符。
String joinMeta(Iterable<String?> parts) => parts
    .whereType<String>()
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .join(' · ');

typedef MusicProgress = ({Duration? position, Duration duration});

MusicProgress musicProgress(MusicSession session, LocalSong song) {
  final playback = session.playback;
  final measuredDuration = playback.duration;
  final duration =
      measuredDuration != null &&
          measuredDuration > Duration.zero &&
          !playback.loading &&
          playback.error == null
      ? measuredDuration
      : song.duration;
  final position = playback.position;
  return (
    position: playback.loading || playback.error != null || position.isNegative
        ? null
        : (position > duration ? duration : position),
    duration: duration,
  );
}

String formatTime(Duration value) {
  final seconds = value.inSeconds.clamp(0, 1 << 31);
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

Future<void> showMusicQueue(
  BuildContext context,
  MusicSession session,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .65,
      child: AnimatedBuilder(
        animation: session,
        builder: (context, _) {
          final songs = session.queueSongs;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '播放队列 · ${songs.length} 首',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (songs.isNotEmpty)
                      TextButton(
                        onPressed: session.busy ? null : session.clearQueue,
                        child: const Text('清空'),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: songs.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '队列为空',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 10),
                            Container(
                              height: 1,
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              '从曲库或歌单选择歌曲后，会在这里按顺序播放。',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: songs.length,
                        onReorder: (oldIndex, newIndex) {
                          if (!session.busy) {
                            session.reorderQueue(oldIndex, newIndex);
                          }
                        },
                        buildDefaultDragHandles: false,
                        itemBuilder: (context, index) {
                          final song = songs[index];
                          final selected = session.playback.index == index;
                          final scheme = Theme.of(context).colorScheme;
                          final title = song.reference.title;
                          final detail = joinMeta([
                            song.reference.artist,
                            formatTime(song.duration),
                          ]);
                          return Material(
                            key: ValueKey(song.reference.id),
                            color: Colors.transparent,
                            child: Semantics(
                              container: true,
                              selected: selected,
                              label: [
                                title,
                                if (detail.isNotEmpty) detail,
                                if (selected) '当前播放',
                              ].join(' · '),
                              child: ListTile(
                                title: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: detail.isEmpty
                                    ? null
                                    : Text(
                                        detail,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                selected: selected,
                                selectedColor: scheme.onPrimaryContainer,
                                leading: Icon(
                                  selected
                                      ? Icons.graphic_eq
                                      : Icons.music_note,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: '从队列移除',
                                      onPressed: session.busy
                                          ? null
                                          : () =>
                                                session.removeFromQueue(index),
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                                    ReorderableDragStartListener(
                                      index: index,
                                      child: const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: Icon(Icons.drag_handle_rounded),
                                      ),
                                    ),
                                  ],
                                ),
                                onTap: session.busy
                                    ? null
                                    : () => session.select(index, play: true),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: MusicStatus(session: session),
              ),
            ],
          );
        },
      ),
    ),
  ),
);
