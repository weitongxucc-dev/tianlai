import 'package:flutter/material.dart';

import '../life/life_models.dart';
import '../life/life_screen.dart';
import '../life/life_store.dart';
import '../recording/recording_screen.dart';
import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';

enum CompanionScene {
  voice('整理声音手札', TianlaiVisualAssets.objectVoiceJournal),
  health('查看近期身体变化', TianlaiVisualAssets.objectHealthDiet),
  album('小桐成长相册', TianlaiVisualAssets.objectGrowthAlbum);

  const CompanionScene(this.title, this.asset);
  final String title;
  final String asset;
}

/// User-opened local results. These stay outside the model conversation.
class CompanionSceneResult extends StatefulWidget {
  const CompanionSceneResult({
    super.key,
    required this.repository,
    required this.scene,
    this.endDay,
  });

  final RecordRepository repository;
  final CompanionScene scene;
  final DateTime? endDay;

  @override
  State<CompanionSceneResult> createState() => _CompanionSceneResultState();
}

class _CompanionSceneResultState extends State<CompanionSceneResult> {
  late var _content = _load();

  Future<({List<RecordEntry> recordings, List<LifeDaySummary> days})>
  _load() async {
    final end = widget.endDay ?? DateTime.now();
    if (widget.scene == CompanionScene.voice) {
      final records = await widget.repository.recordsInRange(
        from: DateTime(end.year, end.month, end.day - 29),
        until: DateTime(end.year, end.month, end.day + 1),
      );
      return (
        recordings: records
            .where(
              (entry) =>
                  entry.primaryKind == 'recording' ||
                  entry.primaryKind == 'audio',
            )
            .take(5)
            .toList(),
        days: const <LifeDaySummary>[],
      );
    }
    final days = await LifeStore.of(
      widget.repository,
    ).history(days: 7, endDay: end);
    return (
      recordings: const <RecordEntry>[],
      days: days.where((day) => day.metrics.hasNumbers).toList(),
    );
  }

  void _refresh() {
    final next = _load();
    setState(() {
      _content = next;
    });
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final voice = widget.scene == CompanionScene.voice;
    return TianlaiGlassCard(
      borderRadius: TianlaiRadii.feature,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            voice ? '近 30 天的原音' : '近 7 天的身体记录',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          FutureBuilder(
            future: _content,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return LoadFailure(error: snapshot.error!, onRetry: _refresh);
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final result = snapshot.requireData;
              return voice
                  ? _recordings(result.recordings)
                  : _metrics(result.days);
            },
          ),
        ],
      ),
    );
  }

  Widget _recordings(List<RecordEntry> recordings) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (recordings.isEmpty) const Text('近 30 天没有原音记录。'),
      for (final recording in recordings)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.graphic_eq_rounded),
          title: Text(recording.displayTitle),
          subtitle: Text(
            [
              dateLabel(recording.occurredAt),
              if (recording.primaryDurationMs > 0)
                '${recording.primaryDurationMs ~/ 1000} 秒',
            ].join(' · '),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _open(
            RecordDetail(repository: widget.repository, entryId: recording.id),
          ),
        ),
      TextButton(
        onPressed: () async {
          await openRecording(context, widget.repository);
          if (mounted) _refresh();
        },
        child: const Text('录一段原音'),
      ),
    ],
  );

  Widget _metrics(List<LifeDaySummary> days) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (days.isEmpty) const Text('近 7 天没有步数、体重或血压记录。'),
      for (final day in days.reversed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(dateLabel(day.day)),
          subtitle: Text(
            [
              if (day.metrics.steps case final reading?) '${reading.value} 步',
              if (day.metrics.weight case final reading?) '${reading.value} kg',
              if (day.metrics.bloodPressure case final reading?)
                '${reading.value.valueLabel} mmHg',
            ].join(' · '),
          ),
        ),
      TextButton(
        onPressed: () => _open(LifeScreen(repository: widget.repository)),
        child: const Text('打开生活记录'),
      ),
    ],
  );
}
