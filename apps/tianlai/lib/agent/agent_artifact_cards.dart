import 'dart:io';

import 'package:flutter/material.dart';

import '../ui/app_theme.dart';

/// A saved tool result shown alongside the reply that used it.
class AgentArtifactCard extends StatelessWidget {
  const AgentArtifactCard({
    super.key,
    required this.artifact,
    this.musicSource,
    this.recordDay,
    this.hiddenMusicEntries = const {},
    this.showPhotoNotes = true,
    this.memoryIsCurrent,
  });

  final Map<String, Object?> artifact;
  final String? recordDay;

  String _dated(String label) =>
      recordDay == null ? label : '$recordDay · $label';
  final VoidCallback? Function(String entryId)? musicSource;
  final Set<String> hiddenMusicEntries;
  final bool showPhotoNotes;
  final bool Function(String id, int revision)? memoryIsCurrent;

  @override
  Widget build(BuildContext context) => switch (artifact['kind']) {
    'life_metrics' => _lifeMetrics(context),
    'music_notes' => _musicNotes(context),
    'album_photos' => _albumPhotos(context),
    'active_memories' => _memories(context),
    'connector_results' => _connectorResults(context),
    'draft_preview' || 'weekly_review_preview' => _draft(context),
    // A confirmation uses the workbench's live decision controls.
    _ => const SizedBox.shrink(),
  };

  Widget _section(BuildContext context, String title, List<Widget> children) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TianlaiRule(),
            const SizedBox(height: 10),
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      );

  Widget _connectorResults(BuildContext context) {
    final items = _rows(artifact['items']);
    return _section(context, '外部待核实资料', [
      _detail(context, _text(artifact['connectorName']) ?? '其他应用'),
      if (items.isEmpty) const Text('授权范围内没有找到相关资料。'),
      for (final item in items) ...[
        const SizedBox(height: 8),
        Text(
          _text(item['title']) ?? '外部文档',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (_text(item['excerpt']) case final excerpt?) Text(excerpt),
        if (_text(item['sourceUrl']) case final url?) SelectableText(url),
      ],
    ]);
  }

  Widget _lifeMetrics(BuildContext context) {
    final items = _rows(artifact['items']).toList();
    // The tool emits one row per day. A newer blood pressure reading may
    // omit pulse, so select the latest measured pulse independently.
    final latest = _map(artifact['latest']);
    final pressure = _map(latest['bloodPressure']);
    final weight = _map(latest['weight']);
    final steps = _map(latest['steps']);
    final pulse = items.reversed.firstWhere(
      (item) => _number(item['pulse']) != null,
      orElse: () => pressure,
    );
    final systolic = _number(pressure['systolic']);
    final diastolic = _number(pressure['diastolic']);
    final dietDays = items.where((item) {
      final count = item['dietCount'];
      return count is num && count > 0;
    }).length;
    final days = _number(artifact['days']);
    final totalDietEntries = _number(artifact['totalDietEntries']);
    final readings = [
      if (systolic != null && diastolic != null)
        ('血压', '$systolic/$diastolic mmHg', _date(pressure['date'])),
      if (_number(pulse['pulse']) case final value?)
        ('心率', '$value 次/分', _date(pulse['date'])),
      if (_number(weight['weightKg']) case final value?)
        ('体重', '$value kg', _date(weight['date'])),
      if (_number(steps['steps']) case final value?)
        ('步数', '$value 步', _date(steps['date'])),
    ];
    return _section(
      context,
      recordDay != null
          ? _dated('身体记录')
          : days == null
          ? '近期身体记录'
          : '近 $days 天的身体记录',
      [
        if (readings.isEmpty) const Text('这段时间没有身体数值记录。'),
        for (final (label, value, date) in readings)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text([label, value, ?date].join(' · ')),
          ),
        _detail(
          context,
          '记录饮食 $dietDays 天${totalDietEntries == null ? '' : ' · $totalDietEntries 条'}',
        ),
      ],
    );
  }

  Widget _musicNotes(BuildContext context) {
    final items = <String, Map<String, Object?>>{};
    for (final item in _rows(artifact['items'])) {
      final id = _text(item['entryId']);
      if (id == null || hiddenMusicEntries.contains(id)) continue;
      items[id] = item;
    }
    return _section(context, _dated('音乐随感'), [
      if (items.isEmpty) const Text('没有可用的相关音乐随感。'),
      for (final item in items.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _musicNote(context, item.value, musicSource?.call(item.key)),
        ),
    ]);
  }

  Widget _musicNote(
    BuildContext context,
    Map<String, Object?> item,
    VoidCallback? onTap,
  ) {
    final caption = [
      ?_text(item['songArtist']),
      ?_timestamp(item['positionMs']),
      ?_date(item['occurredDate']),
    ];
    final body = _text(item['body']);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _text(item['songTitle']) ?? _text(item['title']) ?? '音乐随感',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (caption.isNotEmpty) _detail(context, caption.join(' · ')),
          if (body != null) ...[
            const SizedBox(height: 4),
            Text(body, maxLines: 3, overflow: TextOverflow.ellipsis),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: TianlaiRadii.control,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(child: content),
            Icon(Icons.chevron_right_rounded, color: context.tianlai.muted),
          ],
        ),
      ),
    );
  }

  Widget _albumPhotos(BuildContext context) {
    final photos = _rows(artifact['items']);
    return _section(context, _dated('相册照片'), [
      if (photos.isEmpty)
        const Text('没有找到相关照片。')
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final photo in photos)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: SizedBox(width: 156, child: _photo(context, photo)),
                ),
            ],
          ),
        ),
    ]);
  }

  Widget _photo(BuildContext context, Map<String, Object?> photo) {
    final path = _text(photo['mediaPath']);
    final date = _date(photo['capturedDate']);
    final caption = showPhotoNotes ? _text(photo['caption']) : null;
    final excerpt = showPhotoNotes ? _text(photo['noteExcerpt']) : null;
    final note = [if (caption != excerpt) ?caption, ?excerpt].join(' · ');
    final placeholder = ColoredBox(
      color: context.tianlai.surfaceGlass,
      child: Center(
        child: Icon(
          Icons.image_not_supported_outlined,
          color: context.tianlai.muted,
          semanticLabel: '本机照片不可用',
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: TianlaiRadii.control,
          child: SizedBox(
            height: 100,
            width: double.infinity,
            child: path == null
                ? placeholder
                : Image.file(
                    File(path),
                    fit: BoxFit.cover,
                    cacheWidth: (156 * MediaQuery.devicePixelRatioOf(context))
                        .ceil(),
                    semanticLabel: '相册照片',
                    errorBuilder: (_, _, _) => placeholder,
                  ),
          ),
        ),
        const SizedBox(height: 6),
        if (date != null) _detail(context, date),
        if (note.isNotEmpty)
          Text(note, maxLines: 3, overflow: TextOverflow.ellipsis),
      ],
    );
  }

  Widget _draft(BuildContext context) {
    final summary = _map(artifact['summary']);
    final title = _text(artifact['title']);
    final body = _text(artifact['body']);
    final stats = [
      if (_number(summary['entryCount']) case final value?) '手札 $value 条',
      if (_number(summary['musicNoteCount']) case final value?) '音乐随感 $value 条',
      if (_number(summary['recordedLifeDays']) case final value?)
        '生活记录 $value 天',
      if (_number(summary['dietCount']) case final value?) '饮食 $value 条',
    ];
    return _section(context, title ?? '草稿预览', [
      if (stats.isNotEmpty) _detail(context, stats.join(' · ')),
      if (_text(artifact['songTitle']) case final song?)
        _detail(context, '关联歌曲 · $song'),
      if (body != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(body, maxLines: 8, overflow: TextOverflow.ellipsis),
        ),
    ]);
  }

  Widget _memories(BuildContext context) {
    final memories = [
      for (final item in _rows(artifact['items']))
        if (item case {'id': final String id, 'revision': final int revision})
          if (memoryIsCurrent?.call(id, revision) ?? true) _text(item['text']),
    ].nonNulls;
    return _section(context, '相关记忆', [
      if (memories.isEmpty) const Text('没有可用的相关记忆。'),
      for (final text in memories)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
        ),
    ]);
  }

  Widget _detail(BuildContext context, String content) => Text(
    content,
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
  );
}

Map<String, Object?> _map(Object? value) =>
    value is Map<String, Object?> ? value : const {};

Iterable<Map<String, Object?>> _rows(Object? value) =>
    value is List ? value.whereType<Map<String, Object?>>() : const [];

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

String? _number(Object? value) =>
    value is num && value.isFinite ? value.toString() : null;

String? _date(Object? value) =>
    value is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)
    ? value
    : null;

String? _timestamp(Object? value) {
  if (value is! int || value < 0) return null;
  final seconds = value ~/ 1000;
  return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}
