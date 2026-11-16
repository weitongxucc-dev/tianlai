import 'package:flutter/material.dart';

import 'music_session.dart';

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

String formatTime(Duration value) {
  final seconds = value.inSeconds.clamp(0, 1 << 31);
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

Future<void> showMusicQueue(BuildContext context, MusicSession session) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .65,
          child: AnimatedBuilder(
            animation: session,
            builder: (context, _) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '播放队列 · ${session.queueSongs.length} 首',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (session.queueSongs.isNotEmpty)
                        TextButton(
                          onPressed: session.busy ? null : session.clearQueue,
                          child: const Text('清空'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: session.queueSongs.isEmpty
                      ? Center(
                          child: Text(
                            '队列为空',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        )
                      : ReorderableListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: session.queueSongs.length,
                          onReorder: (oldIndex, newIndex) {
                            if (!session.busy) {
                              session.reorderQueue(oldIndex, newIndex);
                            }
                          },
                          buildDefaultDragHandles: false,
                          itemBuilder: (context, index) {
                            final song = session.queueSongs[index];
                            final selected = session.playback.index == index;
                            final scheme = Theme.of(context).colorScheme;
                            return Material(
                              key: ValueKey(song.reference.id),
                              color: selected
                                  ? scheme.primaryContainer
                                  : Colors.transparent,
                              child: ListTile(
                                title: Text(song.reference.title),
                                subtitle: song.reference.artist.isEmpty
                                    ? null
                                    : Text(song.reference.artist),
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
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: MusicStatus(session: session),
                ),
              ],
            ),
          ),
        ),
      ),
    );
