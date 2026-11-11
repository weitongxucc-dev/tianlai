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
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: TextStyle(
            color: error != null
                ? (dark ? const Color(0xffffc5b9) : const Color(0xffad3228))
                : (dark ? const Color(0xffb9d6e3) : const Color(0xff45617a)),
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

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
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    '播放队列 · ${session.queueSongs.length} 首',
                    style: const TextStyle(fontSize: 20),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: session.queueSongs.length,
                    itemBuilder: (context, index) {
                      final song = session.queueSongs[index];
                      return ListTile(
                        title: Text(song.reference.title),
                        subtitle: Text(song.reference.artist),
                        selected: session.playback.index == index,
                        leading: Icon(
                          session.playback.index == index
                              ? Icons.graphic_eq
                              : Icons.music_note,
                        ),
                        onTap: session.busy
                            ? null
                            : () => session.select(index, play: true),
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
