import 'dart:io';

import 'package:flutter/material.dart';

import '../album/album_screen.dart';
import '../album/album_store.dart';
import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_editor.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../voice/voice_screen.dart';
import 'companion_controller.dart';

class CompanionScreen extends StatefulWidget {
  const CompanionScreen({super.key, required this.repository, this.now});

  final RecordRepository repository;

  /// 测试可注入固定时间；正常运行时使用本机当前时间。
  final DateTime Function()? now;

  @override
  State<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends State<CompanionScreen> {
  late final CompanionController _controller;
  final TextEditingController _search = TextEditingController();
  late Future<CompanionData> _content;

  @override
  void initState() {
    super.initState();
    _controller = CompanionController(widget.repository, now: widget.now);
    _content = _controller.load();
    widget.repository.addListener(_reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    _content = _controller.load();
    if (mounted) setState(() {});
  }

  void _setQuery(String value) {
    _controller.query = value;
    _reload();
  }

  void _clearQuery() {
    _search.clear();
    _controller.query = '';
    _reload();
  }

  void _setRecordRange(CompanionRecordRange value) {
    _controller.recordRange = value;
    _reload();
  }

  void _setPhotoRange(CompanionPhotoRange value) {
    _controller.photoRange = value;
    _reload();
  }

  Future<void> _openRecord(RecordEntry entry) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            RecordDetail(repository: widget.repository, entryId: entry.id),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openPhoto(AlbumPhoto photo) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            AlbumPhotoDetail(repository: widget.repository, photoId: photo.id),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _createRecord() async {
    final result = await openRecordEditor(context, widget.repository);
    if (result != null && mounted) await _openRecord(result);
  }

  Future<void> _openAlbum() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AlbumScreen(repository: widget.repository),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openVoices() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => VoiceScreen(repository: widget.repository),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('陪伴'),
      actions: [
        IconButton(
          key: const Key('companion-voices'),
          onPressed: _openVoices,
          tooltip: '声音管理',
          icon: const Icon(Icons.record_voice_over_outlined),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<CompanionData>(
        future: _content,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadFailure(error: snapshot.error!, onRetry: _reload);
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return _contentView(snapshot.data!);
        },
      ),
    ),
  );

  Widget _contentView(CompanionData data) {
    final recordTitle = data.hasQuery ? '记录结果' : '最近记录';
    final photoTitle = data.hasQuery ? '照片结果' : '最近照片';
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _greeting(data.greeting),
                const SizedBox(height: 18),
                SizedBox(
                  height: 46,
                  child: TextField(
                    key: const Key('companion-search'),
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onChanged: _setQuery,
                    textAlignVertical: TextAlignVertical.center,
                    decoration: InputDecoration(
                      hintText: '找记录、找照片',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _controller.hasQuery
                          ? IconButton(
                              key: const Key('companion-clear-search'),
                              onPressed: _clearQuery,
                              tooltip: '清除关键词',
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
          sliver: SliverToBoxAdapter(
            child: _sectionHeader(
              recordTitle,
              data.records.length,
              '条',
              trailing: _rangeMenu<CompanionRecordRange>(
                values: CompanionRecordRange.values,
                selected: _controller.recordRange,
                label: (value) => value.label,
                keyPrefix: 'companion-record-range',
                onSelected: _setRecordRange,
              ),
            ),
          ),
        ),
        if (data.records.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverToBoxAdapter(child: _recordEmpty(data)),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.separated(
              itemCount: data.records.length,
              itemBuilder: (context, index) =>
                  _recordCard(data.records[index], data.query),
              separatorBuilder: (_, _) => const SizedBox(height: 10),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          sliver: SliverToBoxAdapter(
            child: _sectionHeader(
              photoTitle,
              data.photos.length,
              '张',
              trailing: _rangeMenu<CompanionPhotoRange>(
                values: CompanionPhotoRange.values,
                selected: _controller.photoRange,
                label: (value) => value.label,
                keyPrefix: 'companion-photo-range',
                onSelected: _setPhotoRange,
              ),
            ),
          ),
        ),
        if (data.photos.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverToBoxAdapter(child: _photoEmpty(data)),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.separated(
              itemCount: data.photos.length,
              itemBuilder: (context, index) => _photoCard(data.photos[index]),
              separatorBuilder: (_, _) => const SizedBox(height: 10),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }

  Widget _greeting(CompanionGreeting greeting) => TianlaiSurface(
    padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          greeting.text,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            height: 1.65,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (greeting.action == CompanionGreetingAction.createRecord) ...[
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('companion-create-record'),
            onPressed: _createRecord,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('写下今天'),
          ),
        ] else if (greeting.action == CompanionGreetingAction.openAlbum) ...[
          const SizedBox(height: 4),
          TextButton(
            key: const Key('companion-open-album'),
            onPressed: _openAlbum,
            child: const Text('去相册添加照片'),
          ),
        ],
      ],
    ),
  );

  Widget _rangeMenu<T extends Enum>({
    required List<T> values,
    required T selected,
    required String Function(T) label,
    required String keyPrefix,
    required ValueChanged<T> onSelected,
  }) => PopupMenuButton<T>(
    key: Key('$keyPrefix-menu'),
    tooltip: '时间范围',
    initialValue: selected,
    onSelected: onSelected,
    itemBuilder: (context) => [
      for (final value in values)
        PopupMenuItem(
          key: Key('$keyPrefix-${value.name}'),
          value: value,
          child: Text(label(value)),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label(selected), style: Theme.of(context).textTheme.bodySmall),
          Icon(
            Icons.arrow_drop_down_rounded,
            size: 18,
            color: context.tianlai.muted,
          ),
        ],
      ),
    ),
  );

  Widget _sectionHeader(
    String title,
    int count,
    String unit, {
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Text(
          '$count $unit',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _recordCard(RecordEntry entry, String query) {
    final term = query.trim().toLowerCase();
    final ownText = '${entry.title}\n${entry.body}'.toLowerCase();
    final matchedInAddition =
        term.isNotEmpty && !ownText.contains(term) && entry.additionCount > 0;
    final summary = entry.body.trim().replaceAll(RegExp(r'\s+'), ' ');
    final showSummary = summary.isNotEmpty && summary != entry.displayTitle;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openRecord(entry),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    dateLabel(entry.createdAt),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (!entry.allowAi)
                    Text(
                      '已排除 AI',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.tianlai.muted,
                      ),
                    ),
                  if (!entry.forXiaotong)
                    Text(
                      '私密',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.tianlai.muted,
                      ),
                    ),
                  if (matchedInAddition)
                    Text(
                      '补充中提到「${query.trim()}」',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.tianlai.muted,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                entry.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (showSummary)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: context.tianlai.muted,
                      height: 1.62,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoCard(AlbumPhotoHit hit) {
    final photo = hit.photo;
    final note = _oneLine(hit.noteMatch);
    final record = _oneLine(hit.recordMatch);
    final contextText = note != null
        ? '补充：$note'
        : record != null
        ? '关联记录：$record'
        : hit.noteCount > 0
        ? '${hit.noteCount} 条文字补充'
        : null;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openPhoto(photo),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: Image.file(
                    File(photo.media.path),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => ColoredBox(
                      color: context.tianlai.surfaceSunken,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: context.tianlai.muted,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dateLabel(photo.capturedAt),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (contextText != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        contextText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recordEmpty(CompanionData data) {
    if (data.hasQuery) {
      return _emptySection(
        icon: Icons.search_off_outlined,
        title: '没有找到相关记录',
        actionLabel: '清除关键词',
        onAction: _clearQuery,
      );
    }
    if (_controller.recordRange != CompanionRecordRange.all) {
      return _emptySection(
        icon: Icons.event_busy_outlined,
        title: '这段时间没有记录',
        actionLabel: '查看全部时间',
        onAction: () => _setRecordRange(CompanionRecordRange.all),
      );
    }
    return _emptySection(
      icon: Icons.notes_outlined,
      title: '还没有记录',
      actionLabel: '写下一条',
      onAction: _createRecord,
    );
  }

  Widget _photoEmpty(CompanionData data) {
    if (data.hasQuery) {
      return _emptySection(
        icon: Icons.search_off_outlined,
        title: '没有找到相关照片',
        actionLabel: '清除关键词',
        onAction: _clearQuery,
      );
    }
    if (_controller.photoRange != CompanionPhotoRange.all) {
      return _emptySection(
        icon: Icons.image_not_supported_outlined,
        title: '这段时间没有照片',
        actionLabel: '查看全部时间',
        onAction: () => _setPhotoRange(CompanionPhotoRange.all),
      );
    }
    return _emptySection(
      icon: Icons.photo_library_outlined,
      title: '相册还没有照片',
      actionLabel: '去相册',
      onAction: _openAlbum,
    );
  }

  Widget _emptySection({
    required IconData icon,
    required String title,
    required String actionLabel,
    required VoidCallback onAction,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: context.tianlai.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.bodyMedium),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onAction,
                  child: Text(actionLabel),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  String? _oneLine(String? value) {
    if (value == null) return null;
    final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? null : text;
  }
}
