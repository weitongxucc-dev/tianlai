import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../records/record_repository.dart';
import '../records/record_detail.dart';
import '../ui/app_theme.dart';
import '../ui/editor_scaffold.dart';
import '../records/record.dart';
import 'album_store.dart';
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

  bool _exporting = false;

  Future<void> export(AlbumStory story, bool audio) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    Directory? folder;
    try {
      folder = await Directory.systemTemp.createTemp('growth-book-');
      final exporter = GrowthBookExport(widget.repository);
      final file = audio
          ? await exporter.audio(story, folder)
          : await exporter.pdf(story, folder);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final saved = await BackupDevice.saveFile(
        file.path,
        file.uri.pathSegments.last,
        audio ? 'application/zip' : 'application/pdf',
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(saved ? '已保存到所选位置' : '已取消导出，成长册草稿已保留。')),
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        showFailure(
          context,
          error.code == 'book_pdf' ? '请检查照片原件后重试。' : '请换个保存位置重试。',
        );
      }
    } on FileSystemException {
      if (mounted) showFailure(context, '请检查原件和可用存储空间。');
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _exporting = false);
      if (folder != null) await folder.delete(recursive: true);
    }
  }

  bool _opening = false;

  Future<void> edit([AlbumStory? story]) async {
    if (_opening) return;
    _opening = true;
    try {
      final photos = await widget.repository.album.list();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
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
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.daylight,
    appBar: AppBar(title: const Text('成长故事')),
    body: FutureBuilder<({List<AlbumStory> stories, List<AlbumPhoto> photos})>(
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
            Text('待整理与成长册', style: Theme.of(context).textTheme.headlineSmall),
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
      enabled: !_exporting,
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

  final removedCaptions = <String, String>{};
  bool _choosingEntry = false;
  String? _error;

  bool get _changed {
    final original = widget.story;
    return title != (original?.title ?? '') ||
        entryId != original?.entryId ||
        eventDate != original?.eventDate ||
        !listEquals(pages, original?.pages ?? const <StoryPage>[]) ||
        pages.any(
          (page) =>
              (chapters[page.photoId] ?? '') !=
              (original?.chapters[page.photoId] ?? ''),
        );
  }

  Future<void> pickEntry() async {
    if (_choosingEntry || busy) return;
    _choosingEntry = true;
    try {
      final entries = await widget.repository.list();
      if (!mounted || busy || ModalRoute.of(context)?.isCurrent != true) return;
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
    } finally {
      _choosingEntry = false;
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
                    title: Text(
                      isPendingAlbumPhoto(photo)
                          ? '拍摄日期待确认'
                          : dateLabel(photo.capturedAt),
                    ),
                    subtitle: Text(photo.caption ?? photo.media.displayName),
                    onTap: () => Navigator.pop(sheet, photo.id),
                  );
                },
              ),
      ),
    );
    if (id != null && mounted) {
      setState(() {
        pages.add((photoId: id, caption: removedCaptions.remove(id) ?? ''));
        _error = null;
      });
    }
  }

  Widget thumbnail(AlbumPhoto photo) => Image.file(
    File(photo.media.path),
    width: 60,
    height: 60,
    cacheWidth: 180,
    fit: BoxFit.contain,
    frameBuilder: (context, child, frame, _) => frame != null
        ? child
        : SizedBox.square(
            dimension: 60,
            child: ColoredBox(
              color: context.tianlai.surfaceSunken,
              child: const Icon(Icons.image_outlined),
            ),
          ),
    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
  );

  Future<void> finish({bool dissolve = false}) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (dissolve) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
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
    setState(() {
      busy = true;
      _error = null;
    });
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
      if (mounted) {
        _error = error is RecordConflict ? error.message : '故事未能更新，修改已保留，请重试。';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiEditorScaffold(
    title: widget.story == null ? '新建故事' : '编辑故事',
    saving: busy,
    errorText: _error,
    changed: _changed,
    onSave: finish,
    body: AbsorbPointer(
      absorbing: busy,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    initialValue: title,
                    readOnly: busy,
                    decoration: const InputDecoration(labelText: '故事标题'),
                    onChanged: (v) => setState(() {
                      title = v;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: pickEvent,
                        icon: const Icon(Icons.event_outlined),
                        label: Text(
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
                      TextButton.icon(
                        onPressed: pickEntry,
                        icon: const Icon(Icons.link_rounded),
                        label: Text(entryId == null ? '关联日记或原音' : '更换关联记录'),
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
                  if (eventDate != null && widget.story != null)
                    Text(
                      '建档于 ${dateLabel(widget.story!.createdAt, time: true)}',
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '故事照片 · ${pages.length}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextButton.icon(
                onPressed: pages.length == photos.length ? null : pickPhoto,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('选入照片'),
              ),
            ],
          ),
          if (photos.isEmpty) const Text('请先回到相册添加照片。'),
          for (var i = 0; i < pages.length; i++) _page(i),
          if (widget.story != null)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => finish(dissolve: true),
              child: const Text('解散故事'),
            ),
        ],
      ),
    ),
  );

  Widget _page(int i) {
    final page = pages[i];
    final photo = photos[page.photoId];
    return Padding(
      key: ValueKey(page.photoId),
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (photo != null)
                    ClipRRect(
                      borderRadius: TianlaiRadii.small,
                      child: thumbnail(photo),
                    )
                  else
                    const Text('照片暂不可用'),
                  Wrap(
                    children: [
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
                        onPressed: () => setState(() {
                          removedCaptions[page.photoId] = pages
                              .removeAt(i)
                              .caption;
                        }),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                i == 0 ? '成长册封面' : '第 ${i + 1} 张',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              TextFormField(
                initialValue: chapters[page.photoId],
                readOnly: busy,
                decoration: const InputDecoration(labelText: '章节（可选）'),
                onChanged: (text) =>
                    setState(() => chapters[page.photoId] = text),
              ),
              TextFormField(
                initialValue: page.caption,
                readOnly: busy,
                decoration: const InputDecoration(labelText: '照片配文'),
                maxLines: null,
                onChanged: (text) => setState(
                  () => pages[i] = (photoId: page.photoId, caption: text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
