import 'dart:io';

import 'package:flutter/material.dart';

import '../album/album_screen.dart';
import '../media/attachment_store.dart';
import '../media/original_audio_player.dart';
import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_repository.dart';
import '../records/records_screen.dart';
import '../ui/app_theme.dart';
import 'health_connect.dart';
import 'life_models.dart';
import 'life_related_photos.dart';
import 'life_sources.dart';

/// The existing journal filters on creation date. The timeline uses occurrence
/// date, so a backdated journal entry appears on the day it describes.
Future<List<LifeTimelineRecord>> loadLifeTimelineRecords(
  RecordRepository repository,
  DateTime day,
) async {
  final nextDay = DateTime(day.year, day.month, day.day + 1);
  final rows = await repository.database.rawQuery(
    '''
    SELECT entry.id,
      EXISTS(SELECT 1 FROM entry_media media
        WHERE media.entry_id = entry.id AND media.recording_id IS NOT NULL)
        AS has_recording
    FROM entries entry
    WHERE entry.album_photo_id IS NULL
      AND entry.occurred_at >= ? AND entry.occurred_at < ?
    ORDER BY entry.occurred_at, entry.id
  ''',
    [day.millisecondsSinceEpoch, nextDay.millisecondsSinceEpoch],
  );
  return Future.wait([
    for (final row in rows)
      repository
          .get(row['id'] as String)
          .then(
            (entry) => (entry: entry, hasRecording: row['has_recording'] == 1),
          ),
  ]);
}

typedef LifeTimelineRecord = ({RecordEntry entry, bool hasRecording});

class LifeTimeline extends StatelessWidget {
  const LifeTimeline({
    super.key,
    required this.repository,
    required this.metrics,
    required this.readings,
    required this.diet,
    required this.records,
    this.photos = const [],
    this.onPhotosChanged,
    required this.confirmingDiet,
    required this.onConfirmDiet,
    required this.onEditDiet,
    required this.onOpenDay,
    required this.onInput,
    required this.onJournal,
    required this.journalOnly,
    required this.today,
  });

  final RecordRepository repository;
  final LifeDailyMetrics metrics;
  final List<LifeSourceReading> readings;
  final List<LifeDietEntry> diet;
  final List<LifeTimelineRecord> records;
  final List<LifeRelatedPhoto> photos;
  final VoidCallback? onPhotosChanged;
  final Set<String> confirmingDiet;
  final ValueChanged<LifeDietEntry> onConfirmDiet;
  final ValueChanged<LifeDietEntry> onEditDiet;
  final VoidCallback onOpenDay, onInput, onJournal;
  final bool journalOnly, today;

  @override
  Widget build(BuildContext context) {
    final automatic = {for (final reading in readings) reading.kind: reading};
    final events = [
      for (final entry in diet)
        _TimelineEvent(
          id: 'diet-${entry.id}',
          time: entry.eatenAt,
          label: entry.meal.label,
          child: _DietEvent(
            entry: entry,
            confirming: confirmingDiet.contains(entry.id),
            onEdit: () => onEditDiet(entry),
            onConfirm: () => onConfirmDiet(entry),
          ),
        ),
      for (final record in records)
        _TimelineEvent(
          id: 'record-${record.entry.id}',
          time: record.entry.occurredAt,
          label: record.entry.song != null
              ? '听歌'
              : record.hasRecording
              ? '原音'
              : '手札',
          child: _JournalEvent(
            key: ValueKey((record.entry.id, record.entry.revision)),
            repository: repository,
            record: record,
          ),
        ),
      if (!journalOnly)
        for (final photo in photos)
          _TimelineEvent(
            id: 'album-photo-${photo.id}',
            label: '相册',
            child: LifeRelatedPhotoTile(
              repository: repository,
              photo: photo,
              onChanged: onPhotosChanged,
            ),
          ),
      for (final metric in const [
        LifeHealthMetric.pressure,
        LifeHealthMetric.weight,
        LifeHealthMetric.steps,
      ])
        if (metric.readingOf(metrics) case final reading?)
          _TimelineEvent(
            id: 'metric-${metric.name}',
            time: _readingTime(reading, automatic[metric.sourceKind]?.sample),
            label: metric.label,
            child: _HealthEvent(
              label: switch (metric) {
                LifeHealthMetric.pressure =>
                  '${metric.valueLabel(metrics)} ${metric.unit}'
                      '${metrics.bloodPressure?.value.pulse == null ? '' : ' · 心率 ${metrics.bloodPressure!.value.pulse} 次/分'}',
                _ => '${metric.valueLabel(metrics)} ${metric.unit}',
              },
              source: lifeDisplaySource(
                reading.source,
                automatic[metric.sourceKind]?.state,
              ),
              onTap: onOpenDay,
            ),
          ),
      if (metrics.note.isNotEmpty)
        _TimelineEvent(
          id: 'day-note',
          label: '备注',
          child: Semantics(
            button: true,
            child: TianlaiSpatialTap(
              onTap: onOpenDay,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Text(metrics.note),
              ),
            ),
          ),
        ),
    ]..sort(_compareEvents);
    if (events.isEmpty) {
      final text = Theme.of(context).textTheme;
      return SliverToBoxAdapter(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Icon(
                Icons.radio_button_unchecked,
                size: 12,
                color: context.tianlai.accentText,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    journalOnly ? '这一天没有手札' : '当天还没有记录',
                    style: text.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    journalOnly ? '按发生日期显示手札。' : '手札、相册照片、饮食和身体指标会排在这里。',
                    style: text.bodyMedium?.copyWith(
                      color: context.tianlai.muted,
                    ),
                  ),
                  Wrap(
                    children: [
                      if (!journalOnly)
                        TextButton.icon(
                          onPressed: onInput,
                          icon: const Icon(Icons.straighten_outlined, size: 18),
                          label: Text(today ? '记身体指标' : '查看当天详情'),
                        ),
                      TextButton.icon(
                        onPressed: onJournal,
                        icon: Icon(
                          today
                              ? Icons.edit_outlined
                              : Icons.calendar_today_outlined,
                          size: 18,
                        ),
                        label: Text(today ? '写手札' : '换一天'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return SliverList.builder(
      itemCount: events.length,
      findChildIndexCallback: (key) {
        final index = events.indexWhere((event) => ValueKey(event.id) == key);
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) {
        final event = events[index];
        return _TimelineNode(
          key: ValueKey(event.id),
          event: event,
          first: index == 0,
          last: index == events.length - 1,
        );
      },
    );
  }

  DateTime? _readingTime(
    LifeMetricReading<Object> reading,
    LifeMetricSample? sample,
  ) {
    // A rejected sample must not give an older stored value a new timestamp.
    final matches =
        sample != null &&
        sample.source == reading.source &&
        switch (sample.kind) {
          LifeMetricKind.weight => switch (sample.weightKg) {
            final weight? when weight.isFinite =>
              (weight * 10).round() / 10 == reading.value,
            _ => false,
          },
          LifeMetricKind.steps => sample.steps == reading.value,
          LifeMetricKind.bloodPressure => switch (reading.value) {
            LifeBloodPressure(
              :final systolic,
              :final diastolic,
              :final pulse,
            ) =>
              systolic == sample.systolic &&
                  diastolic == sample.diastolic &&
                  pulse == sample.pulse,
            _ => false,
          },
        };
    final time = matches ? sample.recordedAt : reading.updatedAt;
    return lifeDay(time.toLocal()) == metrics.day ? time : null;
  }
}

class LifeRelatedPhotoTile extends StatefulWidget {
  const LifeRelatedPhotoTile({
    super.key,
    required this.repository,
    required this.photo,
    this.onChanged,
  });

  final RecordRepository repository;
  final LifeRelatedPhoto photo;
  final VoidCallback? onChanged;

  @override
  State<LifeRelatedPhotoTile> createState() => _LifeRelatedPhotoTileState();
}

class _LifeRelatedPhotoTileState extends State<LifeRelatedPhotoTile> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    final selected = widget.photo;
    final repository = widget.repository;
    try {
      final photo = await repository.album.get(selected.id);
      final sameDay = lifeDay(photo.capturedAt) == selected.capturedDay;
      final available =
          sameDay &&
          photo.media.id == selected.mediaId &&
          await lifePhotoOriginalAvailable(photo.media.path);
      if (!mounted || !_stillShowing(repository, selected)) return;
      if (!available) {
        _unavailable();
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              AlbumPhotoDetail(repository: repository, photoId: photo.id),
        ),
      );
      if (mounted) widget.onChanged?.call();
    } on RecordConflict {
      if (mounted && _stillShowing(repository, selected)) {
        _unavailable();
      }
    } finally {
      _opening = false;
    }
  }

  bool _stillShowing(RecordRepository repository, LifeRelatedPhoto selected) =>
      identical(widget.repository, repository) &&
      widget.photo.id == selected.id &&
      widget.photo.mediaId == selected.mediaId &&
      widget.photo.capturedDay == selected.capturedDay &&
      ModalRoute.of(context)?.isCurrent == true;

  Future<void> _openLinkedRecords() async {
    if (_opening) return;
    _opening = true;
    final photo = widget.photo;
    final repository = widget.repository;
    try {
      final records = await loadLifePhotoRecords(repository, photo);
      if (!mounted || !_stillShowing(repository, photo)) return;
      if (records.isEmpty) {
        _recordUnavailable();
        return;
      }
      final selected = records.length == 1
          ? records.single
          : await showDialog<LifePhotoRecord>(
              context: context,
              builder: (dialog) => SimpleDialog(
                title: const Text('选择关联手札'),
                children: [
                  for (final record in records)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(dialog, record),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(record.title.isEmpty ? '未命名手札' : record.title),
                          Text(
                            '${lifeTimeLabel(record.occurredAt)}'
                            '${record.parentId == null ? '' : ' · 补充'}',
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
      if (!mounted || selected == null || !_stillShowing(repository, photo)) {
        return;
      }
      final current = await loadLifePhotoRecords(
        repository,
        photo,
        recordId: selected.id,
      );
      if (!mounted || !_stillShowing(repository, photo)) return;
      if (current.singleOrNull != selected) {
        _recordUnavailable();
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              RecordDetail(repository: repository, entryId: selected.id),
        ),
      );
      if (mounted) widget.onChanged?.call();
    } finally {
      _opening = false;
    }
  }

  void _recordUnavailable() {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('关联手札已变动，暂时打不开。')));
    widget.onChanged?.call();
  }

  void _unavailable() {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('这张照片已不在当天相册里，或本机暂时找不到原件。')));
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final original = ListTile(
      key: ValueKey('life-photo-${photo.id}'),
      contentPadding: EdgeInsets.zero,
      leading: ClipRRect(
        borderRadius: TianlaiRadii.surface,
        child: SizedBox.square(
          dimension: 54,
          child: photo.available
              ? Image.file(
                  File(photo.path),
                  fit: BoxFit.cover,
                  cacheWidth: 180,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                )
              : const Icon(Icons.image_not_supported_outlined),
        ),
      ),
      title: Text(photo.linkedToDayRecord ? '已关联当天手札' : '同日相册照片'),
      subtitle: Text(photo.available ? '查看相册原件' : '本机原件暂不可用'),
      trailing: photo.available
          ? const Icon(Icons.chevron_right_rounded)
          : null,
      onTap: photo.available ? _open : null,
    );
    if (!photo.linkedToDayRecord) return original;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        original,
        TextButton.icon(
          key: ValueKey('life-photo-records-${photo.id}'),
          onPressed: _openLinkedRecords,
          icon: const Icon(Icons.article_outlined, size: 18),
          label: const Text('查看关联手札'),
        ),
      ],
    );
  }
}

class _TimelineEvent {
  const _TimelineEvent({
    required this.id,
    required this.label,
    required this.child,
    this.time,
  });

  final String id;
  final String label;
  final Widget child;
  final DateTime? time;
}

int _compareEvents(_TimelineEvent a, _TimelineEvent b) {
  final clockA = a.time?.millisecondsSinceEpoch;
  final clockB = b.time?.millisecondsSinceEpoch;
  if (clockA == null && clockB != null) return 1;
  if (clockA != null && clockB == null) return -1;
  final byTime = (clockA ?? 0).compareTo(clockB ?? 0);
  return byTime == 0 ? a.id.compareTo(b.id) : byTime;
}

class _TimelineNode extends StatelessWidget {
  const _TimelineNode({
    super.key,
    required this.event,
    required this.first,
    required this.last,
  });

  final _TimelineEvent event;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final time = event.time?.toLocal();
    final clock = time == null ? null : TimeOfDay.fromDateTime(time);
    final clockLabel = clock == null
        ? '时间未记录'
        : '${clock.hour.toString().padLeft(2, '0')}:${clock.minute.toString().padLeft(2, '0')}';
    return Stack(
      children: [
        PositionedDirectional(
          start: 4.5,
          width: 1,
          top: first ? 8 : 0,
          bottom: last ? null : 0,
          height: last ? (first ? 0 : 8) : null,
          child: ColoredBox(color: tokens.accent.withValues(alpha: .26)),
        ),
        PositionedDirectional(
          start: 1,
          top: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tokens.accent,
            ),
            child: const SizedBox.square(dimension: 8),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 22, bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  Text(
                    clockLabel,
                    style: numerals(text.bodySmall!).copyWith(
                      color: tokens.accentText,
                      fontFamilyFallback: const ['Noto Sans SC'],
                    ),
                  ),
                  Text(
                    event.label,
                    style: text.bodySmall?.copyWith(color: tokens.muted),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              event.child,
            ],
          ),
        ),
      ],
    );
  }
}

class _HealthEvent extends StatelessWidget {
  const _HealthEvent({
    required this.label,
    required this.source,
    required this.onTap,
  });

  final String label;
  final LifeMetricSource source;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      child: TianlaiSpatialTap(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: numerals(
                  text.bodyMedium!,
                ).copyWith(fontFamilyFallback: const ['Noto Sans SC']),
              ),
              Text(source.label, style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _DietEvent extends StatelessWidget {
  const _DietEvent({
    required this.entry,
    required this.confirming,
    required this.onEdit,
    required this.onConfirm,
  });

  final LifeDietEntry entry;
  final bool confirming;
  final VoidCallback onEdit;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tianlai;
    final counted = entry.status.countsInSummary;
    final photo = entry.media;
    final detail = [
      if (entry.portion.trim().isNotEmpty) entry.portion.trim(),
      if (entry.calories case final calories?) '$calories 千卡',
    ];
    final placeholder = Image.asset(
      TianlaiVisualAssets.objectHealthDiet,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    );
    return TianlaiGlassCard(
      color: counted ? tokens.successSurface : null,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            hint: '编辑饮食',
            child: TianlaiSpatialTap(
              onTap: confirming ? null : onEdit,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: TianlaiRadii.small,
                    child: SizedBox.square(
                      dimension: 52,
                      child: photo == null || photo.path.isEmpty
                          ? placeholder
                          : Image.file(
                              File(photo.path),
                              fit: BoxFit.cover,
                              cacheWidth: 156,
                              semanticLabel: '饮食照片',
                              errorBuilder: (_, _, _) => placeholder,
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(entry.label, style: text.titleSmall),
                        if (detail.isNotEmpty)
                          Text(detail.join(' · '), style: text.bodySmall),
                        if (counted)
                          Wrap(
                            spacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Icon(
                                Icons.check,
                                size: 16,
                                color: tokens.success,
                              ),
                              Text('已入账', style: text.bodySmall),
                            ],
                          )
                        else
                          Text(entry.status.label, style: text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!counted)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                onPressed: confirming
                    ? null
                    : entry.name.trim().isEmpty
                    ? onEdit
                    : onConfirm,
                child: Text(
                  confirming
                      ? '确认中'
                      : entry.name.trim().isEmpty
                      ? '补菜名'
                      : '确认',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _JournalEvent extends StatefulWidget {
  const _JournalEvent({
    super.key,
    required this.repository,
    required this.record,
  });

  final RecordRepository repository;
  final LifeTimelineRecord record;

  @override
  State<_JournalEvent> createState() => _JournalEventState();
}

class _JournalEventState extends State<_JournalEvent> {
  late final _attachments = widget.repository.attachments.forEntry(
    widget.record.entry.id,
  );

  void _openRecord() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => RecordDetail(
        repository: widget.repository,
        entryId: widget.record.entry.id,
      ),
    ),
  );

  void _openSong(SongSnapshot song) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => RecordsScreen(repository: widget.repository, song: song),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final entry = widget.record.entry;
    final song = entry.song;
    final text = Theme.of(context).textTheme;
    final body = entry.title.isNotEmpty || entry.body.trim().contains('\n')
        ? entry.body.trim()
        : '';
    final journal = Semantics(
      button: true,
      child: TianlaiSpatialTap(
        onTap: _openRecord,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                entry.displayTitle,
                style: text.titleSmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (body.isNotEmpty)
                Text(body, maxLines: 3, overflow: TextOverflow.ellipsis),
              FutureBuilder<List<MediaAttachment>>(
                future: _attachments,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return const Text('附件读取失败');
                  final photo = snapshot.data
                      ?.where((item) => item.kind == AttachmentKind.image)
                      .firstOrNull;
                  if (photo == null) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ClipRRect(
                      borderRadius: TianlaiRadii.surface,
                      child: Image.file(
                        File(photo.path),
                        height: 132,
                        fit: BoxFit.cover,
                        cacheWidth: 720,
                        semanticLabel: '手札照片',
                        errorBuilder: (_, _, _) => const Text('照片读取失败'),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (!widget.record.hasRecording && song == null) return journal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (song != null) _SongStrip(song: song, onTap: () => _openSong(song)),
        if (widget.record.hasRecording)
          TianlaiGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                journal,
                EntryOriginalAudio(
                  store: widget.repository.recordings,
                  entryId: entry.id,
                ),
              ],
            ),
          )
        else
          journal,
      ],
    );
  }
}

class _SongStrip extends StatelessWidget {
  const _SongStrip({required this.song, required this.onTap});

  final SongSnapshot song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final deepsea = buildTheme(space: TianlaiVisualSpace.deepsea);
    final tokens = deepsea.extension<TianlaiThemeTokens>()!;
    final text = deepsea.textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        hint: '查看歌曲手札',
        child: TianlaiSpatialTap(
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: tokens.canvasGradient,
              borderRadius: TianlaiRadii.surface,
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: tokens.surfaceTint,
                    foregroundColor: tokens.accent,
                    child: const Icon(Icons.music_note_outlined, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(song.label, style: text.titleSmall)),
                  Icon(Icons.chevron_right, color: tokens.accent, size: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
