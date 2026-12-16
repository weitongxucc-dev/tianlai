import 'dart:io';

import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'life_editors.dart';
import 'life_models.dart';
import 'life_related_photos.dart';
import 'life_store.dart';
import 'life_timeline.dart';

/// 单日详情：改当天数值、写一句备注、增删饮食条目，并列出当天的修订记录。
class LifeDayScreen extends StatefulWidget {
  const LifeDayScreen({super.key, required this.repository, required this.day});

  final RecordRepository repository;
  final DateTime day;

  @override
  State<LifeDayScreen> createState() => _LifeDayScreenState();
}

class _DayContent {
  const _DayContent({
    required this.metrics,
    required this.diet,
    required this.photos,
    required this.revisions,
    required this.dietRevisions,
  });

  final LifeDailyMetrics metrics;
  final List<LifeDietEntry> diet;
  final List<LifeRelatedPhoto> photos;
  final List<LifeMetricRevision> revisions;

  /// 每条饮食记录最近一次修订，用来说明「确认后仍可改，且留了旧值」。
  final Map<String, LifeDietRevision> dietRevisions;
}

class _LifeDayScreenState extends State<LifeDayScreen> {
  late final LifeStore _store = LifeStore.of(widget.repository);
  late final DateTime _day = lifeDay(widget.day);
  late Future<_DayContent> _content;

  @override
  void initState() {
    super.initState();
    _content = _load();
  }

  Future<_DayContent> _load() async {
    final (metrics, diet, dietRevisions, photos) = await (
      _store.day(_day),
      _store.dietFor(_day),
      _store.dietRevisions(day: _day, limit: 40),
      loadLifeRelatedPhotos(widget.repository, _day),
    ).wait;
    final latestByEntry = <String, LifeDietRevision>{};
    for (final revision in dietRevisions) {
      latestByEntry.putIfAbsent(revision.entryId, () => revision);
    }
    return _DayContent(
      metrics: metrics ?? LifeDailyMetrics(day: _day),
      diet: diet,
      photos: photos,
      revisions: await _store.revisions(day: _day, limit: 20),
      dietRevisions: latestByEntry,
    );
  }

  void _refresh() {
    final next = _load();
    setState(() {
      _content = next;
    });
  }

  Future<void> _saveNote(String note) async {
    try {
      await _store.saveNote(_day, note);
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('备注已保存。')));
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _editWeight(LifeDailyMetrics metrics) async {
    final outcome = await lifeEditWeight(
      context,
      _store,
      _day,
      initial: metrics.weight?.value,
    );
    if (outcome != null && mounted) _refresh();
  }

  Future<void> _editSteps(LifeDailyMetrics metrics) async {
    final outcome = await lifeEditSteps(
      context,
      _store,
      _day,
      initial: metrics.steps?.value,
    );
    if (outcome != null && mounted) _refresh();
  }

  Future<void> _editBloodPressure(LifeDailyMetrics metrics) async {
    final outcome = await lifeEditBloodPressure(
      context,
      _store,
      _day,
      initial: metrics.bloodPressure?.value,
    );
    if (outcome != null && mounted) _refresh();
  }

  Future<void> _addDiet() async {
    final entry = await lifeAddDiet(
      context,
      _store,
      eatenAt: _day.add(Duration(hours: DateTime.now().hour)),
    );
    if (entry != null && mounted) _refresh();
  }

  Future<void> _editDiet(LifeDietEntry entry) async {
    final updated = await lifeEditDiet(context, _store, entry);
    if (updated != null && mounted) _refresh();
  }

  Future<void> _confirmDiet(LifeDietEntry entry) async {
    try {
      await _store.confirmDiet(entry.id);
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已确认，这一条计入今日汇总。')));
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _deleteDiet(LifeDietEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条饮食记录？'),
        content: const Text('只删除这一条记录，照片原件仍留在本机。'),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _store.deleteDiet(entry.id);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.daylight,
    appBar: AppBar(
      title: Text(
        '${lifeDayLabel(_day)} · ${dateLabel(_day)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
    body: FutureBuilder<_DayContent>(
      future: _content,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _refresh);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final content = snapshot.data!;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
          children: [
            TianlaiSectionHeader(
              title: '当天数值',
              subtitle: '改数值会保留修订：时间、旧值与来源都会留下。',
            ),
            const SizedBox(height: 10),
            TianlaiSurface(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Column(
                children: [
                  _MetricRow(
                    icon: Icons.monitor_weight_outlined,
                    label: LifeMetricKind.weight.label,
                    value: content.metrics.weight == null
                        ? '未记录'
                        : lifeWeightLabel(content.metrics.weight!.value),
                    detail: _readingDetail(
                      content.metrics.weight?.source,
                      content.metrics.weight?.updatedAt,
                    ),
                    onEdit: () => _editWeight(content.metrics),
                  ),
                  const Divider(height: 1),
                  _MetricRow(
                    icon: Icons.directions_walk_outlined,
                    label: LifeMetricKind.steps.label,
                    value: content.metrics.steps == null
                        ? '未记录'
                        : lifeStepsLabel(content.metrics.steps!.value),
                    detail: _readingDetail(
                      content.metrics.steps?.source,
                      content.metrics.steps?.updatedAt,
                    ),
                    onEdit: () => _editSteps(content.metrics),
                  ),
                  const Divider(height: 1),
                  _MetricRow(
                    icon: Icons.favorite_border,
                    label: LifeMetricKind.bloodPressure.label,
                    value: content.metrics.bloodPressure == null
                        ? '未记录'
                        : content.metrics.bloodPressure!.value.label,
                    detail: _readingDetail(
                      content.metrics.bloodPressure?.source,
                      content.metrics.bloodPressure?.updatedAt,
                    ),
                    onEdit: () => _editBloodPressure(content.metrics),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            TianlaiSectionHeader(title: '备注', subtitle: '一句话就够，长内容请用记录模块。'),
            const SizedBox(height: 10),
            _NoteEditor(
              key: ValueKey('note-${content.metrics.note}'),
              initial: content.metrics.note,
              onSave: _saveNote,
            ),
            const SizedBox(height: 22),
            TianlaiSectionHeader(
              title: '饮食',
              subtitle: content.diet.isEmpty
                  ? '这一天还没有饮食记录'
                  : '共 ${content.diet.length} 条',
              action: TextButton.icon(
                onPressed: _addDiet,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('新增'),
              ),
            ),
            const SizedBox(height: 10),
            if (content.diet.isEmpty)
              TianlaiSurface(
                child: Text(
                  '拍一张照片，或者只写下菜名也可以；AI 识别尚未接入。',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              )
            else
              TianlaiSurface(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Column(
                  children: [
                    for (
                      var index = 0;
                      index < content.diet.length;
                      index++
                    ) ...[
                      if (index > 0) const Divider(height: 1),
                      _DietRow(
                        entry: content.diet[index],
                        revision: content.dietRevisions[content.diet[index].id],
                        onEdit: () => _editDiet(content.diet[index]),
                        onConfirm: () => _confirmDiet(content.diet[index]),
                        onDelete: () => _deleteDiet(content.diet[index]),
                      ),
                    ],
                  ],
                ),
              ),
            if (content.photos.isNotEmpty) ...[
              const SizedBox(height: 22),
              const TianlaiSectionHeader(title: '同日相册'),
              for (final photo in content.photos)
                LifeRelatedPhotoTile(
                  key: ValueKey(photo.id),
                  repository: widget.repository,
                  photo: photo,
                  onChanged: _refresh,
                ),
            ],
            const SizedBox(height: 22),
            TianlaiSectionHeader(
              title: '修订记录',
              subtitle: content.revisions.isEmpty
                  ? '还没有修订'
                  : '最近 ${content.revisions.length} 条',
            ),
            const SizedBox(height: 10),
            if (content.revisions.isEmpty)
              TianlaiSurface(
                child: Text(
                  '第一次录入或修改数值后，这里会留下时间和旧值。',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              )
            else
              TianlaiSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final revision in content.revisions) ...[
                      _RevisionLine(revision: revision),
                      if (revision != content.revisions.last)
                        const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );

  String? _readingDetail(LifeMetricSource? source, DateTime? at) {
    if (source == null || at == null) return null;
    return '${source.label} · ${lifeTimeLabel(at)}';
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.onEdit,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? detail;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, size: 20),
    title: Text(label, style: Theme.of(context).textTheme.labelLarge),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: Theme.of(context).textTheme.bodyMedium),
        if (detail != null)
          Text(detail!, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
    trailing: TextButton(
      onPressed: onEdit,
      child: Text(value == '未记录' ? '录入' : '修改'),
    ),
  );
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({super.key, required this.initial, required this.onSave});

  final String initial;
  final Future<void> Function(String note) onSave;

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await widget.onSave(_controller.text);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) => TianlaiSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('life-note-input'),
          controller: _controller,
          maxLines: 2,
          maxLength: 120,
          decoration: const InputDecoration(
            labelText: '一句备注（可选）',
            hintText: '例如：今天起得早，走了很久。',
          ),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? '正在保存…' : '保存备注'),
          ),
        ),
      ],
    ),
  );
}

class _DietRow extends StatelessWidget {
  const _DietRow({
    required this.entry,
    required this.onEdit,
    required this.onConfirm,
    required this.onDelete,
    this.revision,
  });

  final LifeDietEntry entry;
  final LifeDietRevision? revision;
  final VoidCallback onEdit;
  final VoidCallback onConfirm;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final path = entry.media?.path;
    final muted =
        Theme.of(context).extension<TianlaiThemeTokens>()?.muted ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      onTap: onEdit,
      isThreeLine: true,
      leading: SizedBox(
        width: 48,
        height: 48,
        child: path == null
            ? Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: TianlaiRadii.small,
                ),
                child: const Icon(Icons.restaurant_outlined, size: 20),
              )
            : ClipRRect(
                borderRadius: TianlaiRadii.small,
                child: Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    alignment: Alignment.center,
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Icon(Icons.broken_image_outlined, size: 20),
                  ),
                ),
              ),
      ),
      title: Text(entry.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.detailLabel, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (entry.status == DietRecognitionStatus.pending)
            Text(
              '识别候选还没确认，暂时不计入汇总。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          if (entry.status == DietRecognitionStatus.unrecognized)
            Text(
              '未识别：补上菜名后点「确认」才计入汇总。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (revision != null)
            Text(
              '修订：${revision!.changeLabel} · ${lifeTimeLabel(revision!.changedAt)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: muted),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (entry.status != DietRecognitionStatus.confirmed)
            TextButton(onPressed: onConfirm, child: const Text('确认')),
          IconButton(
            tooltip: '删除这条饮食记录',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }
}

class _RevisionLine extends StatelessWidget {
  const _RevisionLine({required this.revision});

  final LifeMetricRevision revision;

  @override
  Widget build(BuildContext context) {
    final change = revision.oldValue == null
        ? '录入 ${revision.newValue}'
        : '${revision.oldValue} → ${revision.newValue}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${revision.metric.label} · $change',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            Text(
              lifeTimeLabel(revision.revisedAt),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          revision.oldSource == null
              ? '来源：${revision.source.label}'
              : '来源：${revision.oldSource!.label} → ${revision.source.label}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
