import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tianlai_music/tianlai_music.dart';

import 'app_theme.dart';

/// 全局迷你播放条：页面底部浮在当前标签之上，切到记录、生活、相册时
/// 仍能看见并控制播放。样式对齐主流播放器：封面 + 单行标题/歌手 +
/// 播放键 + 队列，不再写任何说明文字。
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.session,
    required this.onOpen,
  });

  final MusicSession session;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) {
      final current = session.current;
      if (current == null) return const SizedBox.shrink();
      final tokens = context.tianlai;
      final text = Theme.of(context).textTheme;
      final playing = session.playback.playing;
      final file = current.coverFileName == null
          ? null
          : session.library.coverFileFor(current);
      final duration = session.playback.duration ?? current.duration;
      final progress = duration.inMilliseconds <= 0
          ? 0.0
          : (session.playback.position.inMilliseconds /
                    duration.inMilliseconds)
                .clamp(0.0, 1.0);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Material(
          color: tokens.surfaceRaised,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpen,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 7, 2, 7),
                    child: Row(
                      children: [
                        _Cover(file: file, playing: playing),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                current.reference.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelLarge?.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                current.reference.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: playing ? '暂停' : '播放',
                          visualDensity: VisualDensity.compact,
                          onPressed: session.busy
                              ? null
                              : () {
                                  session.toggle();
                                },
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 28,
                          ),
                        ),
                        IconButton(
                          tooltip: '播放队列',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => showMusicQueue(context, session),
                          icon: const Icon(Icons.queue_music_rounded, size: 22),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 2,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress,
                        child: ColoredBox(color: tokens.accent),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Cover extends StatelessWidget {
  const _Cover({required this.file, required this.playing});

  final File? file;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final fallback = Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: tokens.surfaceSunken,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        playing ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
        color: playing ? tokens.accent : tokens.muted,
        size: 22,
      ),
    );
    final image = file == null
        ? fallback
        : Image.file(
            file!,
            width: 46,
            height: 46,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          );
    return ClipRRect(borderRadius: BorderRadius.circular(12), child: image);
  }
}
