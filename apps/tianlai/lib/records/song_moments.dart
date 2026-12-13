import 'package:flutter/material.dart';
import 'package:tianlai_music/tianlai_music.dart';
import '../ui/app_theme.dart';
import 'record.dart';
import 'record_repository.dart';
import 'record_detail.dart';

/// Keeps the record store out of the music package. Playback ticks rebuild
/// the view, but only a song change or a store notification rereads entries.
class SongMoments extends StatefulWidget {
  const SongMoments({
    super.key,
    required this.repository,
    required this.session,
    required this.song,
    required this.duration,
  });
  final RecordRepository repository;
  final MusicSession session;
  final SongReference song;
  final Duration duration;
  @override
  State<SongMoments> createState() => _SongMomentsState();
}

class _SongMomentsState extends State<SongMoments> {
  late Future<List<RecordEntry>> _notes = _load();

  Future<List<RecordEntry>> _load() async {
    final records = await widget.repository.list(songId: widget.song.id);
    final timed = records.where((e) => e.song?.positionMs != null).toList();
    timed.sort((a, b) => a.song!.positionMs!.compareTo(b.song!.positionMs!));
    return timed;
  }

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_reload);
  }

  void _reload() => setState(() {
    _notes = _load();
  });

  @override
  void didUpdateWidget(SongMoments oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository != oldWidget.repository) {
      oldWidget.repository.removeListener(_reload);
      widget.repository.addListener(_reload);
    }
    if (widget.song.id != oldWidget.song.id ||
        widget.repository != oldWidget.repository) {
      _notes = _load();
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  String _time(int ms) {
    final minutes = ms ~/ 60000;
    final seconds = (ms ~/ 1000) % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _preview(List<RecordEntry> entries) async {
    final session = widget.session;
    final song = widget.song;
    final currentNotes = _notes;
    final choice = await showModalBottomSheet<({RecordEntry entry, bool jump})>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheet) {
        final text = Theme.of(sheet).textTheme;
        return SafeArea(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            shrinkWrap: true,
            itemCount: entries.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text('《${song.title}》的随感', style: text.titleLarge),
                );
              }
              final entry = entries[i - 1];
              final position = entry.song!.positionMs!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const TianlaiRule(),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Wrap(
                      spacing: 14,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _time(position),
                          style: numerals(text.titleMedium!).copyWith(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        Text(
                          dateLabel(entry.occurredAt),
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    entry.body.trim().isEmpty ? entry.displayTitle : entry.body,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyLarge,
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () =>
                            Navigator.pop(sheet, (entry: entry, jump: false)),
                        child: const Text('查看记录'),
                      ),
                      ListenableBuilder(
                        listenable: session,
                        builder: (context, _) {
                          final same = session.current?.reference.id == song.id;
                          return TextButton.icon(
                            key: ValueKey('return-to:${entry.id}'),
                            onPressed:
                                same &&
                                    !session.busy &&
                                    !session.playback.loading &&
                                    session.playback.error == null
                                ? () => Navigator.pop(sheet, (
                                    entry: entry,
                                    jump: true,
                                  ))
                                : null,
                            icon: const Icon(Icons.replay_rounded, size: 18),
                            label: Text(same ? '回到这里' : '歌曲已切换'),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
    if (!mounted ||
        choice == null ||
        widget.song.id != song.id ||
        session.current?.reference.id != song.id) {
      return;
    }
    if (currentNotes != _notes) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('记录已更新，请重新选择。')));
      return;
    }
    if (!choice.jump) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => RecordDetail(
            repository: widget.repository,
            entryId: choice.entry.id,
          ),
        ),
      );
      return;
    }
    final time = Duration(milliseconds: choice.entry.song!.positionMs!);
    if (!session.busy &&
        !session.playback.loading &&
        session.playback.error == null &&
        time <= widget.duration) {
      await session.seek(time);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _notes,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(onPressed: _reload, child: const Text('重新读取随感'));
      }
      final total = widget.duration.inMilliseconds;
      if (total <= 0 || snapshot.data == null) return const SizedBox.shrink();
      final entries = snapshot.requireData
          .where(
            (e) =>
                e.song?.id == widget.song.id &&
                e.song!.positionMs! >= 0 &&
                e.song!.positionMs! <= total,
          )
          .toList();
      if (entries.isEmpty) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      return LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final groups = <List<RecordEntry>>[];
          double x(RecordEntry e) =>
              28 + (width - 56) * e.song!.positionMs! / total;
          for (final entry in entries) {
            if (groups.isEmpty || x(entry) - x(groups.last.first) >= 52) {
              groups.add([entry]);
            } else {
              groups.last.add(entry);
            }
          }
          return SizedBox(
            height: 48,
            child: Stack(
              children: [
                for (final group in groups)
                  Positioned(
                    left: x(group.first) - 24,
                    top: 0,
                    child: IconButton(
                      key: ValueKey('song-mark:${group.first.id}'),
                      tooltip:
                          '${_time(group.first.song!.positionMs!)} · ${group.length} 条随感',
                      onPressed: () => _preview(group),
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(48),
                        foregroundColor: colors.primary,
                      ),
                      icon: Icon(
                        group.length == 1
                            ? Icons.bookmark_rounded
                            : Icons.bookmarks_rounded,
                        size: 20,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}
