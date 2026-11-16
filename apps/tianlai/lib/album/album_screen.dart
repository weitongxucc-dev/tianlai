import 'dart:io';

import 'package:flutter/material.dart';

import '../media/attachment_device.dart';
import '../media/attachment_store.dart';
import '../media/original_audio_player.dart';
import '../export/backup_device.dart';
import '../records/record_detail.dart';
import '../records/record_editor.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import '../recording/recording_screen.dart';
import '../ui/app_theme.dart';
import 'album_importer.dart';
import 'album_store.dart';
import 'album_share_store.dart';

class AlbumScreen extends StatefulWidget {
  const AlbumScreen({super.key, required this.repository});

  final RecordRepository repository;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  late Future<({AlbumAgeConfig? config, List<AlbumPhoto> photos})> _content;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  bool _hasPhotos = false;

  Future<({AlbumAgeConfig? config, List<AlbumPhoto> photos})> _load() async {
    final config = await widget.repository.album.ageConfig();
    final photos = await widget.repository.album.list();
    _hasPhotos = photos.isNotEmpty;
    return (config: config, photos: photos);
  }

  void _reload() {
    _content = _load();
    if (mounted) setState(() {});
  }

  Future<void> _configureAge() async {
    final current = await widget.repository.album.ageConfig();
    if (!mounted) return;
    final selected = await showDatePicker(
      context: context,
      initialDate: current?.birthDate ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      helpText: '配置年龄来源',
    );
    if (selected == null || !mounted) return;
    try {
      await widget.repository.album.configureBirthDate(selected);
      _reload();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _addPhoto() async {
    final capturedAt = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      helpText: '照片拍摄日期',
    );
    if (capturedAt == null || !mounted) return;
    try {
      final selection = await AttachmentDevice.pickMany(AttachmentKind.image);
      if (!mounted) return;
      if (selection.items.isEmpty && selection.failed == 0) return;
      final outcome = await AlbumImporter(
        widget.repository.album,
        widget.repository.attachments,
      ).importAll(selection.items, capturedAt: capturedAt);
      if (!mounted) return;
      _reload();
      final failed = selection.failed + outcome.failed;
      if (outcome.imported == 0) {
        showFailure(
          context,
          outcome.failure ?? const RecordConflict('照片没有导入，原照片没有被改动。'),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failed == 0
                ? '已导入 ${outcome.imported} 张照片'
                : '已导入 ${outcome.imported} 张，$failed 张未导入',
          ),
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('小桐相册'),
      actions: [
        IconButton(
          tooltip: '出生日期',
          onPressed: () async {
            await _configureAge();
            if (mounted) _reload();
          },
          icon: const Icon(Icons.cake_outlined),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: FutureBuilder<({AlbumAgeConfig? config, List<AlbumPhoto> photos})>(
      future: _content,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _reload);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final content = snapshot.data!;
        if (content.config == null) {
          return content.photos.isEmpty
              ? _unconfigured()
              : _unsorted(content.photos);
        }
        if (content.photos.isEmpty) {
          return _empty(content.config!);
        }
        final groups = <String, List<AlbumPhoto>>{};
        for (final photo in content.photos) {
          groups
              .putIfAbsent(
                widget.repository.album.groupLabel(photo, content.config),
                () => [],
              )
              .add(photo);
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
          children: [
            _albumHeader(content.config!, content.photos.length),
            for (final group in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        group.key,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Text(
                      '${group.value.length} 张',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: group.value.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 1,
                ),
                itemBuilder: (context, index) => _PhotoCard(
                  photo: group.value[index],
                  onTap: () => _openPhoto(group.value[index]),
                ),
              ),
            ],
          ],
        );
      },
    ),
    // 空相册的居中按钮已经是入口，再叠 FAB 会出现两个「添加照片」。
    floatingActionButton: _hasPhotos
        ? FloatingActionButton.extended(
            key: const Key('album-add-photo'),
            onPressed: _addPhoto,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('添加照片'),
          )
        : null,
  );

  Widget _unconfigured() => Center(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 72),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              color: context.tianlai.surfaceRaised,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Icon(
              Icons.photo_library_outlined,
              color: context.tianlai.muted,
              size: 40,
            ),
          ),
          const SizedBox(height: 26),
          Text('还没有相片', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _addPhoto,
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
            label: const Text('添加照片'),
          ),
          const SizedBox(height: 4),
          TextButton(onPressed: _configureAge, child: const Text('配置出生日期')),
        ],
      ),
    ),
  );

  /// 还没配置出生日期时，照片仍可查看，只是暂时不按年龄分组。
  Widget _unsorted(List<AlbumPhoto> photos) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
    children: [
      Row(
        children: [
          Expanded(
            child: Text('待整理', style: Theme.of(context).textTheme.titleLarge),
          ),
          Text(
            '${photos.length} 张',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          TextButton.icon(
            onPressed: _configureAge,
            icon: const Icon(Icons.cake_outlined, size: 16),
            label: const Text('出生日期'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: photos.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1,
        ),
        itemBuilder: (context, index) => _PhotoCard(
          photo: photos[index],
          onTap: () => _openPhoto(photos[index]),
        ),
      ),
    ],
  );

  Widget _empty(AlbumAgeConfig config) => Center(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 72),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              color: context.tianlai.surfaceRaised,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Icon(
              Icons.photo_library_outlined,
              color: context.tianlai.muted,
              size: 40,
            ),
          ),
          const SizedBox(height: 26),
          Text('还没有相片', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 10),
          _sourceBanner(config),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _addPhoto,
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
            label: const Text('添加照片'),
          ),
        ],
      ),
    ),
  );

  Widget _albumHeader(AlbumAgeConfig config, int photoCount) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
    child: InkWell(
      onTap: _configureAge,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              Icons.cake_outlined,
              size: 17,
              color: Theme.of(context).colorScheme.secondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                dateLabel(config.birthDate),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Text(
              '$photoCount 张',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: context.tianlai.muted,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _sourceBanner(AlbumAgeConfig config) => Row(
    children: [
      Icon(
        Icons.cake_outlined,
        size: 17,
        color: Theme.of(context).colorScheme.secondary,
      ),
      const SizedBox(width: 8),
      Text(
        dateLabel(config.birthDate),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({required this.photo, required this.onTap});

  final AlbumPhoto photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final date = dateLabel(photo.capturedAt);
    final tokens = context.tianlai;
    return Semantics(
      button: true,
      label: '照片，拍摄于 $date',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          color: tokens.surfaceRaised,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  File(photo.media.path),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: tokens.surfaceSunken,
                    child: Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: tokens.muted,
                        size: 22,
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(11, 22, 11, 9),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0xb3000000)],
                      ),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        date,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: const Color(0xffe8eaee),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareRequest {
  const _ShareRequest(this.quote, this.signature, this.template, this.ratio);
  final String quote;
  final String signature;
  final AlbumShareTemplate template;
  final AlbumShareRatio ratio;
}

class AlbumPhotoDetail extends StatefulWidget {
  const AlbumPhotoDetail({
    super.key,
    required this.repository,
    required this.photoId,
  });

  final RecordRepository repository;
  final String photoId;

  @override
  State<AlbumPhotoDetail> createState() => _AlbumPhotoDetailState();
}

class _AlbumPhotoDetailState extends State<AlbumPhotoDetail> {
  late Future<
    ({
      AlbumPhoto photo,
      AlbumAgeConfig? config,
      List<RecordEntry> notes,
      List<RecordEntry> links,
    })
  >
  _content;
  bool _shareBusy = false;
  String? _shareError;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _content = () async {
      final photo = await widget.repository.album.get(widget.photoId);
      return (
        photo: photo,
        config: await widget.repository.album.ageConfig(),
        notes: await widget.repository.albumNotes(widget.photoId),
        links: await widget.repository.album.linkedEntries(widget.photoId),
      );
    }();
    if (mounted) setState(() {});
  }

  Future<void> _textNote() async {
    final result = await openRecordEditor(
      context,
      widget.repository,
      albumPhotoId: widget.photoId,
    );
    if (result != null && mounted) _reload();
  }

  Future<void> _voiceNote() async {
    final result = await openRecording(
      context,
      widget.repository,
      albumPhotoId: widget.photoId,
    );
    if (result != null && mounted) _reload();
  }

  Future<void> _editCapturedDate(AlbumPhoto photo) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: photo.capturedAt,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      helpText: '修改拍摄日期',
    );
    if (selected == null || !mounted) return;
    try {
      await widget.repository.album.updateCapturedDate(
        photoId: photo.id,
        capturedAt: selected,
      );
      if (mounted) _reload();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _makeShare(AlbumPhoto photo) async {
    final quoteController = TextEditingController();
    final signatureController = TextEditingController();
    var template = AlbumShareTemplate.clear;
    var ratio = AlbumShareRatio.portrait;
    final request = await showDialog<_ShareRequest>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('制作金句卡'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: quoteController,
                  minLines: 2,
                  maxLines: 5,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: '金句'),
                ),
                TextField(
                  controller: signatureController,
                  decoration: const InputDecoration(labelText: '署名（可选）'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AlbumShareTemplate>(
                  initialValue: template,
                  decoration: const InputDecoration(labelText: '模板'),
                  items: const [
                    DropdownMenuItem(
                      value: AlbumShareTemplate.clear,
                      child: Text('清透'),
                    ),
                    DropdownMenuItem(
                      value: AlbumShareTemplate.dark,
                      child: Text('深墨'),
                    ),
                    DropdownMenuItem(
                      value: AlbumShareTemplate.filmPaper,
                      child: Text('胶片纸感'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => template = value ?? template),
                ),
                DropdownButtonFormField<AlbumShareRatio>(
                  initialValue: ratio,
                  decoration: const InputDecoration(labelText: '比例'),
                  items: [
                    for (final value in AlbumShareRatio.values)
                      DropdownMenuItem(value: value, child: Text(value.label)),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => ratio = value ?? ratio),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                _ShareRequest(
                  quoteController.text,
                  signatureController.text,
                  template,
                  ratio,
                ),
              ),
              child: const Text('生成 PNG'),
            ),
          ],
        ),
      ),
    );
    quoteController.dispose();
    signatureController.dispose();
    if (request == null || !mounted) return;
    setState(() {
      _shareBusy = true;
      _shareError = null;
    });
    try {
      final result = await AlbumShareStore(widget.repository).create(
        photoId: photo.id,
        quote: request.quote,
        signature: request.signature,
        date: null,
        template: request.template,
        ratio: request.ratio,
      );
      final saved = await BackupDevice.saveFile(
        result.file.path,
        result.file.uri.pathSegments.last,
        'image/png',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(saved ? '金句卡已保存到手机' : 'PNG 已生成：${result.file.path}'),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _shareError = '$error');
    } finally {
      if (mounted) setState(() => _shareBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('相片')),
    body:
        FutureBuilder<
          ({
            AlbumPhoto photo,
            AlbumAgeConfig? config,
            List<RecordEntry> notes,
            List<RecordEntry> links,
          })
        >(
          future: _content,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return LoadFailure(error: snapshot.error!, onRetry: _reload);
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final content = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ColoredBox(
                    // 大图解码前的占位底色。
                    color: context.tianlai.surfaceSunken,
                    child: Image.file(
                      File(content.photo.media.path),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          '照片原件读取失败',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.repository.album.groupLabel(
                    content.photo,
                    content.config,
                  ),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '拍摄于 ${dateLabel(content.photo.capturedAt)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      key: const Key('album-edit-captured-date'),
                      onPressed: () => _editCapturedDate(content.photo),
                      child: const Text('修改拍摄日期'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                FilledButton.tonalIcon(
                  key: const Key('make-quote-card'),
                  onPressed: _shareBusy
                      ? null
                      : () => _makeShare(content.photo),
                  icon: _shareBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_outlined),
                  label: const Text('制作金句卡'),
                ),
                if (_shareError != null)
                  Text(
                    '金句卡生成失败：$_shareError',
                    style: TextStyle(color: context.tianlai.muted),
                  ),
                if (content.links.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Text('关联记录'),
                  for (final entry in content.links)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.displayTitle),
                      subtitle: Text(entry.forXiaotong ? '留给小桐' : '私密 · 仅自己'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RecordDetail(
                            repository: widget.repository,
                            entryId: entry.id,
                          ),
                        ),
                      ),
                    ),
                ],
                const Divider(height: 32),
                Row(
                  children: [
                    Text(
                      '照片下的补充',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const Spacer(),
                    Text(
                      '${content.notes.length}',
                      style: TextStyle(color: context.tianlai.muted),
                    ),
                  ],
                ),
                if (content.notes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text('还没有补充'),
                  ),
                for (final note in content.notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RecordDetail(
                            repository: widget.repository,
                            entryId: note.id,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dateLabel(note.createdAt, time: true),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (note.body.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(note.body),
                            ),
                          EntryOriginalAudio(
                            store: widget.repository.recordings,
                            entryId: note.id,
                          ),
                          Text(
                            note.forXiaotong ? '留给小桐' : '私密 · 仅自己',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const Divider(height: 24),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('album-text-note'),
                onPressed: _textNote,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('文字补充'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                key: const Key('album-voice-note'),
                onPressed: _voiceNote,
                icon: const Icon(Icons.mic_none),
                label: const Text('语音补充'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
