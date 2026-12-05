import 'dart:io';

import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../records/record_detail.dart';
import '../ui/app_theme.dart';
import 'album_store.dart';
import 'blue_hour.dart';
import 'album_stories.dart';
import 'growth_book_export.dart';
import '../export/backup_device.dart';

class StoryScreen extends StatefulWidget {
  const StoryScreen({
    super.key,
    required this.repository,
    required this.openPhoto,
  });
  final RecordRepository repository;
  final Future<void> Function(BuildContext context, AlbumPhoto photo) openPhoto;
  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen> {
  late final store = AlbumStories(widget.repository.database);
  late Future<({List<AlbumStory> stories, List<AlbumPhoto> photos})> content =
      _load();

  Future<({List<AlbumStory> stories, List<AlbumPhoto> photos})> _load() async =>
      (
        stories: await store.list(),
        photos: await widget.repository.album.list(),
      );

  void reload() => setState(() {
    content = _load();
  });

  Future<void> export(AlbumStory story, bool audio) async {
    final folder = await Directory.systemTemp.createTemp('growth-book-');
    try {
      final exporter = GrowthBookExport(widget.repository);
      final file = audio
          ? await exporter.audio(story, folder)
          : await exporter.pdf(story, folder);
      final saved = await BackupDevice.saveFile(
        file.path,
        file.uri.pathSegments.last,
        audio ? 'application/zip' : 'application/pdf',
      );
      if (mounted && saved) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已保存到所选位置')));
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      await folder.delete(recursive: true);
    }
  }

  Future<void> edit([AlbumStory? story]) async {
    try {
      final photos = await widget.repository.album.list();
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => _StoryEditor(
            store: store,
            repository: widget.repository,
            photos: photos,
            story: story,
          ),
        ),
      );
      if (saved == true && mounted) reload();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => albumBlueHourPage(
    context,
    Scaffold(
      appBar: AppBar(title: const Text('成长故事')),
      body:
          FutureBuilder<({List<AlbumStory> stories, List<AlbumPhoto> photos})>(
            future: content,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return LoadFailure(error: snapshot.error!, onRetry: reload);
              }
              final data = snapshot.data;
              if (data == null) {
                return const Center(child: CircularProgressIndicator());
              }
              final pending = data.photos.where(isPendingAlbumPhoto).toList();
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 88),
                children: [
                  Text(
                    '待整理与成长册',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '原图已保管，缺少拍摄日期的照片先放在这里。确认日期后再归入年龄相册。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 20),
                  Text('待整理照片', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  if (pending.isEmpty)
                    const Text('暂无待整理照片')
                  else
                    for (final photo in pending)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: _photoThumb(photo),
                        title: Text(photo.media.displayName),
                        subtitle: const Text('拍摄日期待确认 · 原图已保管'),
                        onTap: () => _openPhoto(photo),
                      ),
                  const Divider(height: 36),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '成长册草稿',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      TextButton(onPressed: edit, child: const Text('新建')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (data.stories.isEmpty)
                    TextButton.icon(
                      onPressed: edit,
                      icon: const Icon(Icons.auto_stories_outlined),
                      label: const Text('创建第一个成长册'),
                    )
                  else
                    for (final story in data.stories) _storyTile(story),
                ],
              );
            },
          ),
    ),
  );

  Widget _storyTile(AlbumStory story) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(story.title),
    subtitle: Text(
      story.eventDate == null
          ? '${story.pages.length} 张照片'
          : '重要时刻 · ${dateLabel(story.eventDate!)}',
    ),
    onTap: () => edit(story),
    trailing: PopupMenuButton<bool>(
      tooltip: '导出成长册',
      onSelected: (audio) => export(story, audio),
      itemBuilder: (_) => const [
        PopupMenuItem(value: false, child: Text('成长册 PDF')),
        PopupMenuItem(value: true, child: Text('原音资料包')),
      ],
    ),
  );

  Widget _photoThumb(AlbumPhoto photo) => Image.file(
    File(photo.media.path),
    width: 56,
    height: 56,
    cacheWidth: 168,
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
  );

  Future<void> _openPhoto(AlbumPhoto photo) async {
    await widget.openPhoto(context, photo);
    if (mounted) reload();
  }
}

class _StoryEditor extends StatefulWidget {
  const _StoryEditor({
    required this.store,
    required this.repository,
    required this.photos,
    this.story,
  });

  final AlbumStories store;
  final RecordRepository repository;
  final List<AlbumPhoto> photos;
  final AlbumStory? story;

  @override
  State<_StoryEditor> createState() => _StoryEditorState();
}

class _StoryEditorState extends State<_StoryEditor> {
  late final chapters = <String, String>{...?widget.story?.chapters};
  late final pages = [...?widget.story?.pages];
  late final photos = {for (final p in widget.photos) p.id: p};
  late String title = widget.story?.title ?? '';
  bool busy = false;
  late String? entryId = widget.story?.entryId;
  late DateTime? eventDate = widget.story?.eventDate;

  Future<void> pickEntry() async {
    try {
      final entries = await widget.repository.list();
      if (!mounted) return;
      final id = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
          child: entries.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('还没有可关联的日记或原音。'),
                )
              : ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (_, i) => ListTile(
                    title: Text(entries[i].displayTitle),
                    subtitle: Text(dateLabel(entries[i].occurredAt)),
                    onTap: () => Navigator.pop(sheet, entries[i].id),
                  ),
                ),
        ),
      );
      if (mounted && id != null) setState(() => entryId = id);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> pickEvent() async {
    final value = await showDatePicker(
      context: context,
      initialDate: eventDate ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (value != null && mounted) setState(() => eventDate = value);
  }

  Future<void> pickPhoto() async {
    final used = pages.map((p) => p.photoId).toSet();
    final available = widget.photos
        .where((photo) => !used.contains(photo.id))
        .toList();
    final id = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: available.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(20),
                child: Text('所有照片都已在这个故事里。'),
              )
            : ListView.builder(
                itemCount: available.length,
                itemBuilder: (_, i) {
                  final photo = available[i];
                  return ListTile(
                    leading: thumbnail(photo),
                    title: Text(dateLabel(photo.capturedAt)),
                    subtitle: Text(photo.caption ?? photo.media.displayName),
                    onTap: () => Navigator.pop(sheet, photo.id),
                  );
                },
              ),
      ),
    );
    if (id != null && mounted) {
      setState(() => pages.add((photoId: id, caption: '')));
    }
  }

  Widget thumbnail(AlbumPhoto photo) => Image.file(
    File(photo.media.path),
    width: 60,
    height: 60,
    cacheWidth: 180,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
  );

  Future<void> finish({bool dissolve = false}) async {
    if (busy) return;
    if (dissolve) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('解散这个故事？'),
          content: const Text('故事顺序和配文会移除，原照片仍保存在相册。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('解散'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => busy = true);
    try {
      if (dissolve) {
        await widget.store.dissolve(widget.story!);
      } else {
        await widget.store.save(
          original: widget.story,
          title: title,
          pages: pages,
          chapters: chapters,
          entryId: entryId,
          eventDate: eventDate,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => albumBlueHourPage(
    context,
    Scaffold(
      appBar: AppBar(
        title: Text(widget.story == null ? '新建故事' : '编辑故事'),
        actions: [
          TextButton(
            onPressed: busy ? null : () => finish(),
            child: const Text('保存'),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              initialValue: title,
              decoration: const InputDecoration(labelText: '故事标题'),
              onChanged: (v) => title = v,
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: pickEvent,
                  child: Text(
                    eventDate == null
                        ? '标记重要时刻'
                        : '事件日期 · ${dateLabel(eventDate!)}',
                  ),
                ),
                if (eventDate != null)
                  TextButton(
                    onPressed: () => setState(() => eventDate = null),
                    child: const Text('移除事件日期'),
                  ),
              ],
            ),
            if (eventDate != null && widget.story != null)
              Text('建档于 ${dateLabel(widget.story!.createdAt, time: true)}'),
            Wrap(
              children: [
                TextButton(
                  onPressed: pickEntry,
                  child: Text(entryId == null ? '关联日记或原音' : '更换关联记录'),
                ),
                if (entryId != null) ...[
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RecordDetail(
                          repository: widget.repository,
                          entryId: entryId!,
                        ),
                      ),
                    ),
                    child: const Text('打开关联记录'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => entryId = null),
                    child: const Text('移除关联'),
                  ),
                ],
              ],
            ),
            for (var i = 0; i < pages.length; i++)
              Column(
                key: ValueKey(pages[i].photoId),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(),
                  Row(
                    children: [
                      thumbnail(photos[pages[i].photoId]!),
                      const Spacer(),
                      IconButton(
                        tooltip: '上移',
                        onPressed: i == 0
                            ? null
                            : () => setState(
                                () => pages.insert(i - 1, pages.removeAt(i)),
                              ),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: '下移',
                        onPressed: i + 1 == pages.length
                            ? null
                            : () => setState(
                                () => pages.insert(i + 1, pages.removeAt(i)),
                              ),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                      IconButton(
                        tooltip: '从故事移除',
                        onPressed: () => setState(() => pages.removeAt(i)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
                  if (i == 0)
                    Text('成长册封面', style: Theme.of(context).textTheme.bodySmall),
                  TextFormField(
                    initialValue: chapters[pages[i].photoId],
                    decoration: const InputDecoration(labelText: '章节（可选）'),
                    onChanged: (text) => chapters[pages[i].photoId] = text,
                  ),
                  TextFormField(
                    initialValue: pages[i].caption,
                    decoration: const InputDecoration(labelText: '照片配文'),
                    maxLines: null,
                    onChanged: (text) =>
                        pages[i] = (photoId: pages[i].photoId, caption: text),
                  ),
                ],
              ),
            TextButton.icon(
              onPressed: pages.length == photos.length ? null : pickPhoto,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('选入照片'),
            ),
            if (widget.story != null)
              TextButton(
                onPressed: () => finish(dissolve: true),
                child: const Text('解散故事'),
              ),
          ],
        ),
      ),
    ),
  );
}
