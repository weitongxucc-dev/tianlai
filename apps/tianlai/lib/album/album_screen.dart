import 'dart:io';
import '../ui/entry_composer.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
import '../ui/user_failure.dart';
import '../ui/dialog_actions.dart';
import 'growth_ruler.dart';
import 'album_importer.dart';
import 'album_store.dart';
import 'album_stories.dart';
import 'story_screen.dart';
import 'photo_comparison.dart';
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
    widget.repository.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _scroll.dispose();
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  final _scroll = ScrollController();
  bool _hasPhotos = false;
  String? _period;
  String? _focusPhoto;

  Future<({AlbumAgeConfig? config, List<AlbumPhoto> photos})> _load() async {
    final config = await widget.repository.album.ageConfig();
    final photos = await widget.repository.album.list();
    if (mounted && _hasPhotos != photos.isNotEmpty) {
      setState(() => _hasPhotos = photos.isNotEmpty);
    }
    return (config: config, photos: photos);
  }

  void _reload() {
    _content = _load();
    if (mounted) setState(() {});
  }

  Future<void> _configureAge() async {
    final current = await widget.repository.album.ageConfig();
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final selected = await showDatePicker(
      context: context,
      initialDate: current?.birthDate ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      helpText: '选择计算年龄的出生日期',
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
    try {
      final selection = await AttachmentDevice.pickMany(AttachmentKind.image);
      if (!mounted || selection.items.isEmpty) {
        if (mounted && selection.failed > 0) showFailure(context, '照片读取失败');
        return;
      }
      final dates = Map<String, DateTime>.of(selection.capturedDates);
      final existing = await widget.repository.album.list();
      if (!mounted) return;
      final known = {for (final photo in existing) photo.media.sha256};
      final duplicateIds = <String>{};
      for (final item in selection.items) {
        if (!known.add(item.sha256)) duplicateIds.add(item.id);
      }
      final review = await Navigator.push<AlbumImportReviewResult>(
        context,
        MaterialPageRoute(
          builder: (page) => AlbumImportReview(
            items: selection.items,
            dates: dates,
            duplicateIds: duplicateIds,
          ),
        ),
      );
      if (review == null || !mounted) return;
      final items = [
        for (final item in review.items)
          if (!review.duplicateIds.contains(item.id)) item,
      ];
      final importDates = {
        for (final item in items)
          item.id: review.dates[item.id] ?? albumPendingDate,
      };
      final outcome =
          await AlbumImporter(
            widget.repository.album,
            widget.repository.attachments,
          ).importAll(
            items,
            capturedAt: importDates.values.firstOrNull ?? albumPendingDate,
            dates: importDates,
          );
      final failed = selection.failed + outcome.failed;
      if (!mounted) return;
      if (items.isEmpty && review.duplicateIds.isNotEmpty) {
        _reload();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已跳过 ${review.duplicateIds.length} 张重复照片，原图没有被改动'),
          ),
        );
        return;
      }
      if (!mounted) return;
      _reload();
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
                ? '已导入 ${outcome.imported} 张'
                : '已导入 ${outcome.imported} 张，$failed 张未导入'
                      '${review.duplicateIds.isNotEmpty ? ' · 跳过 ${review.duplicateIds.length} 张重复照片' : ''}',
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
    if (mounted) {
      _focusPhoto = photo.id;
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.daylight,
    appBar: AppBar(
      titleSpacing: Navigator.canPop(context) ? 0 : 20,
      toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 22 ? 86 : 56,
      title: Text(
        widget.repository.profile.albumTitle,
        style: Theme.of(context).textTheme.titleLarge,
        maxLines: 2,
      ),
      actions: [
        IconButton(
          tooltip: '成长故事',
          icon: const Icon(Icons.collections_bookmark_outlined),
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => StoryScreen(
                repository: widget.repository,
                openPhoto: (context, photo) => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => AlbumPhotoDetail(
                      repository: widget.repository,
                      photoId: photo.id,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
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
        final config = content.config;
        if (content.photos.isEmpty) return _empty(config);
        final groups = <String, List<AlbumPhoto>>{};
        String? focus;
        for (final photo in content.photos) {
          final label = isPendingAlbumPhoto(photo)
              ? '待整理'
              : config == null
              ? '${photo.capturedAt.year} 年'
              : widget.repository.album.groupLabel(photo, config);
          groups.putIfAbsent(label, () => []).add(photo);
          if (photo.id == _focusPhoto) focus = label;
        }
        final selected =
            focus ??
            (groups.containsKey(_period) ? _period! : groups.keys.first);
        final photos = groups[selected]!;
        final labels = groups.keys.toList();
        final text = Theme.of(context).textTheme;
        return CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              sliver: SliverToBoxAdapter(
                child: _albumHeader(config, content.photos),
              ),
            ),
            SliverToBoxAdapter(
              child: GrowthRuler(
                key: ValueKey(labels.join('/')),
                labels: labels,
                selected: selected,
                onSelect: (label) => setState(() {
                  _period = label;
                  _focusPhoto = null;
                }),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
              sliver: SliverToBoxAdapter(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Text(
                      selected == '待整理'
                          ? '按张补日期'
                          : config == null
                          ? '按拍摄日倒序'
                          : '${photos.last.capturedAt.year} 年${photos.first.capturedAt.year == photos.last.capturedAt.year ? '' : ' — ${photos.first.capturedAt.year} 年'}',
                      style: text.bodySmall,
                    ),
                    Text('${photos.length} 张', style: text.bodySmall),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.builder(
                itemCount: photos.length,
                itemBuilder: (context, index) {
                  final photo = photos[index];
                  return _PhotoCard(
                    key: ValueKey(photo.id),
                    photo: photo,
                    onTap: () => _openPhoto(photo),
                  );
                },
              ),
            ),
            if (groups.length > 1)
              SliverToBoxAdapter(child: _otherPeriods(groups, selected)),
            const SliverToBoxAdapter(child: SizedBox(height: 112)),
          ],
        );
      },
    ),
    floatingActionButton: _hasPhotos && !_dockAdd(context)
        ? _addButton()
        : null,
    bottomNavigationBar: _hasPhotos && _dockAdd(context)
        ? SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [_addButton()],
              ),
            ),
          )
        : null,
  );

  bool _dockAdd(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) > 21;

  Widget _addButton() => FloatingActionButton.extended(
    key: const Key('album-add-photo'),
    elevation: 0,
    shape: const StadiumBorder(),
    onPressed: _addPhoto,
    icon: const Icon(Icons.add_photo_alternate_outlined),
    label: const Text('添加照片'),
  );

  Widget _otherPeriods(Map<String, List<AlbumPhoto>> groups, String selected) {
    final text = Theme.of(context).textTheme;
    final labels = groups.keys.where((value) => value != selected).toList();
    final scale = MediaQuery.textScalerOf(context);
    final wide = scale.scale(16) > 21;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
          child: Text('翻到另一页', style: text.titleLarge),
        ),
        SizedBox(
          height: 88 + scale.scale(24),
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: labels.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final label = labels[index];
              final period = groups[label]!;
              final media = period.first.media;
              final description = '$label · ${period.length} 张';
              return Semantics(
                button: true,
                label: description,
                excludeSemantics: true,
                onTap: () => _turnTo(label),
                child: InkWell(
                  key: ValueKey('album-period:$label'),
                  onTap: () => _turnTo(label),
                  child: SizedBox(
                    width: wide ? 196 : 122,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            File(media.path),
                            width: double.infinity,
                            height: 76,
                            fit: BoxFit.cover,
                            cacheWidth: 420,
                            errorBuilder: (_, _, _) => const SizedBox(
                              height: 76,
                              child: Center(
                                child: Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          description,
                          style: text.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _turnTo(String label) {
    setState(() {
      _period = label;
      _focusPhoto = null;
    });
    _scroll.jumpTo(0);
  }

  Widget _empty(AlbumAgeConfig? config) => SafeArea(
    child: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
      children: [
        _illustration(204),
        const SizedBox(height: 24),
        Center(
          child: Text(
            '还没有相片',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: TextButton.icon(
            onPressed: _addPhoto,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('添加照片'),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: _configureAge,
            child: Text(
              config == null ? '设置出生日期' : dateLabel(config.birthDate),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _illustration(double height) => Image.asset(
    'assets/editorial/xiaotong-mosaic-hero-v1.png',
    height: height,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );

  Widget _albumHeader(AlbumAgeConfig? config, List<AlbumPhoto> photos) {
    final text = Theme.of(context).textTheme;
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Stack(
      alignment: Alignment.centerLeft,
      children: [
        if (!large)
          Positioned(right: 0, top: 0, bottom: 0, child: _illustration(112)),
        Padding(
          padding: EdgeInsets.only(right: large ? 0 : 94),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('成长时光', style: text.headlineLarge),
              Text(
                '共 ${photos.length} 张 · ${config == null ? '按拍摄年份' : '按年龄'}',
                style: text.bodySmall,
              ),
              Wrap(
                spacing: 14,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    icon: const Icon(Icons.cake_outlined, size: 17),
                    onPressed: _configureAge,
                    label: Text(
                      config == null ? '出生日期' : dateLabel(config.birthDate),
                    ),
                  ),
                  if (photos.length >= 2)
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PhotoComparison(
                            repository: widget.repository,
                            photos: photos,
                            config: config,
                          ),
                        ),
                      ),
                      child: const Text('成长对照'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AlbumImportReviewResult {
  const AlbumImportReviewResult({
    required this.items,
    required this.dates,
    required this.duplicateIds,
  });

  final List<MediaAttachment> items;
  final Map<String, DateTime> dates;
  final Set<String> duplicateIds;
}

class AlbumImportReview extends StatefulWidget {
  const AlbumImportReview({
    super.key,
    required this.items,
    required this.dates,
    required this.duplicateIds,
  });

  final List<MediaAttachment> items;
  final Map<String, DateTime> dates;
  final Set<String> duplicateIds;

  @override
  State<AlbumImportReview> createState() => _AlbumImportReviewState();
}

class _AlbumImportReviewState extends State<AlbumImportReview> {
  late final Map<String, DateTime> _dates = {...widget.dates};

  Future<void> _pickDate(MediaAttachment item) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _dates[item.id] ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (selected != null && mounted) {
      setState(() => _dates[item.id] = selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.items
        .where((item) => !widget.duplicateIds.contains(item.id))
        .length;
    return TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.daylight,
      appBar: AppBar(title: const Text('导入照片预检')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '本批次 ${widget.items.length} 张 · 可导入 $ready 张 · 重复 ${widget.duplicateIds.length} 张',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text('缺少拍摄日期的照片仍会导入，并进入“待整理”，不会阻断这一批照片。'),
          const SizedBox(height: 12),
          for (final item in widget.items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Image.file(
                File(item.path),
                width: 44,
                height: 48,
                cacheWidth: 128,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(width: 44),
              ),
              title: Text(item.displayName),
              subtitle: _subtitleWidget(item),
              trailing: widget.duplicateIds.contains(item.id)
                  ? const Text('重复 · 跳过')
                  : TextButton(
                      onPressed: () => _pickDate(item),
                      child: Text(_dates[item.id] == null ? '补日期' : '修改'),
                    ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            onPressed: ready == 0
                ? null
                : () => Navigator.pop(
                    context,
                    AlbumImportReviewResult(
                      items: widget.items,
                      dates: _dates,
                      duplicateIds: widget.duplicateIds,
                    ),
                  ),
            child: Text(
              widget.duplicateIds.isEmpty
                  ? '确认导入 $ready 张'
                  : '确认导入 $ready 张，跳过 ${widget.duplicateIds.length} 张重复照片',
            ),
          ),
        ),
      ),
    );
  }

  Widget _subtitleWidget(MediaAttachment item) {
    if (widget.duplicateIds.contains(item.id)) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [Text('重复 · 跳过'), Text('相册中已有相同原图，默认不重复导入')],
      );
    }
    final date = _dates[item.id];
    if (date == null) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [Text('缺少拍摄日期'), Text('将进入待整理，不阻断本批次导入')],
      );
    }
    final source = widget.dates[item.id] == date ? 'EXIF' : '手动';
    return Text('$source · ${dateLabel(date)} · 可归入相应日期');
  }
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({super.key, required this.photo, required this.onTap});

  final AlbumPhoto photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final date = isPendingAlbumPhoto(photo)
        ? '拍摄日期待确认'
        : dateLabel(photo.capturedAt);
    final tokens = context.tianlai;
    final media = photo.media;
    final ratio = media.width > 0 && media.height > 0
        ? media.width / media.height
        : 1.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Semantics(
        button: true,
        child: TianlaiSpatialTap(
          onTap: onTap,
          child: TianlaiGlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(16),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * .58,
                    ),
                    child: AspectRatio(
                      aspectRatio: ratio,
                      child: Image.file(
                        File(media.path),
                        fit: BoxFit.contain,
                        semanticLabel: '照片',
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: tokens.surfaceSunken,
                          child: const Center(child: Text('照片原件读取失败')),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  key: const Key('album-photo-caption'),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        date,
                        style: numerals(
                          Theme.of(context).textTheme.bodySmall!,
                        ).copyWith(fontFamilyFallback: const ['Noto Sans SC']),
                      ),
                      if (photo.caption != null)
                        Text(
                          photo.caption!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                    ],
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

class _QuoteCardDialog extends StatefulWidget {
  const _QuoteCardDialog({required this.repository, required this.photo});
  final RecordRepository repository;
  final AlbumPhoto photo;

  @override
  State<_QuoteCardDialog> createState() => _QuoteCardDialogState();
}

class _QuoteCardDialogState extends State<_QuoteCardDialog> {
  final _quote = TextEditingController();
  final _signature = TextEditingController();
  var _template = AlbumShareTemplate.clear;
  var _ratio = AlbumShareRatio.portrait;

  bool _showDate = false, _waveform = false;
  List<String> _sentences = [];
  int _sentenceIndex = 0;
  @override
  void initState() {
    super.initState();
    widget.repository
        .albumNotes(widget.photo.id)
        .then(
          (notes) {
            if (!mounted) return;
            setState(() {
              _sentences = notes
                  .expand((n) => n.body.split(RegExp(r'[。！？\n]+')))
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toSet()
                  .toList();
              if (_quote.text.isEmpty && _sentences.isNotEmpty) {
                _quote.text = _sentences.first;
              }
            });
          },
          onError: (Object _) {
            if (mounted) setState(() => _error = '暂时没能读到照片留言，你可以直接写一句。');
          },
        );
  }

  bool _rendering = false;
  String? _error;

  Future<void> _preview() async {
    if (_rendering) return;
    setState(() {
      _rendering = true;
      _error = null;
    });
    AlbumShareResult? result;
    try {
      final rendered = await AlbumShareStore(widget.repository).create(
        photoId: widget.photo.id,
        quote: _quote.text,
        signature: _signature.text,
        date: _showDate
            ? [
                dateLabel(widget.photo.capturedAt),
                if (await widget.repository.album.ageConfig()
                    case final config?)
                  widget.repository.album.groupLabel(widget.photo, config),
              ].join(' · ')
            : null,
        waveform: _waveform,
        template: _template,
        ratio: _ratio,
      );
      result = rendered;
      final png = await rendered.file.readAsBytes();
      if (!mounted) return;
      final save = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('金句卡预览'),
          content: Image.memory(png, fit: BoxFit.contain),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('返回编辑'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存 PNG'),
            ),
          ],
        ),
      );
      if (!mounted ||
          save != true ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final saved = await BackupDevice.saveFile(
        rendered.file.path,
        rendered.file.uri.pathSegments.last,
        'image/png',
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (saved) {
        Navigator.pop(context, true);
      } else {
        setState(() => _error = '已取消保存，可以继续编辑。');
      }
    } on PlatformException {
      if (mounted) {
        setState(
          () => _error = result == null ? '金句卡生成失败，请重试。' : '未能保存金句卡，请换个位置重试。',
        );
      }
    } on FileSystemException {
      if (mounted) setState(() => _error = '无法读取或写入图片，请检查存储空间。');
    } on RecordConflict catch (error) {
      if (mounted) {
        setState(
          () => _error = userFailureGuidance(error) ?? '没能保存金句卡，请核对原图后再试。',
        );
      }
    } finally {
      if (result != null && await result.file.exists()) {
        await result.file.delete();
      }
      if (mounted) setState(() => _rendering = false);
    }
  }

  @override
  void dispose() {
    _quote.dispose();
    _signature.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('制作金句卡'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _quote,
            enabled: !_rendering,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: '金句'),
          ),
          TextField(
            controller: _signature,
            enabled: !_rendering,
            decoration: const InputDecoration(labelText: '署名（可选）'),
          ),
          const SizedBox(height: 12),
          const Align(alignment: Alignment.centerLeft, child: Text('模板')),
          Wrap(
            spacing: 6,
            children: [
              for (final value in AlbumShareTemplate.values)
                ChoiceChip(
                  label: Text(switch (value) {
                    AlbumShareTemplate.clear => '画册白边',
                    AlbumShareTemplate.dark => '暗房胶片',
                    AlbumShareTemplate.filmPaper => '拍立得',
                    AlbumShareTemplate.vinyl => '黑胶封套',
                  }),
                  selected: _template == value,
                  onSelected: _rendering
                      ? null
                      : (_) => setState(() => _template = value),
                ),
            ],
          ),
          if (_sentences.length > 1)
            TextButton(
              onPressed: _rendering
                  ? null
                  : () => setState(() {
                      _sentenceIndex = (_sentenceIndex + 1) % _sentences.length;
                      _quote.text = _sentences[_sentenceIndex];
                    }),
              child: Text('换一句 (${_sentenceIndex + 1}/${_sentences.length})'),
            ),
          if (!isPendingAlbumPhoto(widget.photo))
            SwitchListTile(
              title: const Text('日期与年龄'),
              value: _showDate,
              onChanged: _rendering
                  ? null
                  : (v) => setState(() => _showDate = v),
            ),
          SwitchListTile(
            title: const Text('声波印记'),
            value: _waveform,
            onChanged: _rendering ? null : (v) => setState(() => _waveform = v),
          ),
          const Align(alignment: Alignment.centerLeft, child: Text('比例')),
          Wrap(
            spacing: 6,
            children: [
              for (final value in AlbumShareRatio.values)
                ChoiceChip(
                  label: Text(value.label),
                  selected: _ratio == value,
                  onSelected: _rendering
                      ? null
                      : (_) => setState(() => _ratio = value),
                ),
            ],
          ),
          if (_error != null) Text(_error!),
        ],
      ),
    ),
    actions: [
      DialogCancelButton(onPressed: () => Navigator.pop(context)),
      FilledButton(
        onPressed: _rendering ? null : _preview,
        child: Text(_rendering ? '正在生成…' : '预览 PNG'),
      ),
    ],
  );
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

typedef _PhotoDetails = ({
  AlbumPhoto photo,
  AlbumAgeConfig? config,
  List<RecordEntry> notes,
  List<RecordEntry> links,
});

class _AlbumPhotoDetailState extends State<AlbumPhotoDetail> {
  late Future<_PhotoDetails> _content;
  late String _selectedPhoto = widget.photoId;
  late final Future<List<AlbumPhoto>> _film = widget.repository.album.list();
  bool _shareBusy = false;
  double _swipeDistance = 0;

  @override
  void initState() {
    super.initState();
    _content = _load(_selectedPhoto);
  }

  Future<_PhotoDetails> _load(String photoId) {
    final repository = widget.repository;
    final request = () async {
      final photo = await repository.album.get(photoId);
      return (
        photo: photo,
        config: await repository.album.ageConfig(),
        notes: await repository.albumNotes(photoId),
        links: await repository.album.linkedEntries(photoId),
      );
    }();
    // 读取可能在下一帧订阅前失败，仍由 FutureBuilder 展示当前请求的错误。
    request.ignore();
    return request;
  }

  void _reload(String photoId) {
    if (!mounted || photoId != _selectedPhoto) return;
    setState(() {
      _content = _load(photoId);
    });
  }

  void _selectPhoto(String photoId) {
    if (photoId == _selectedPhoto) return;
    setState(() {
      _selectedPhoto = photoId;
      _content = _load(photoId);
    });
  }

  Future<void> _textNote(String photoId) async {
    final result = await openRecordEditor(
      context,
      widget.repository,
      albumPhotoId: photoId,
    );
    if (result != null) _reload(photoId);
  }

  Future<void> _voiceNote(String photoId) async {
    final result = await openRecording(
      context,
      widget.repository,
      albumPhotoId: photoId,
    );
    if (result != null) _reload(photoId);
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
      _reload(photo.id);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _makeShare(AlbumPhoto photo) async {
    setState(() => _shareBusy = true);
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) =>
            _QuoteCardDialog(repository: widget.repository, photo: photo),
      );
      if (mounted && saved == true) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('金句卡已保存到手机')));
      }
    } finally {
      if (mounted) setState(() => _shareBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_PhotoDetails>(
    future: _content,
    builder: (context, snapshot) {
      final photoId = _selectedPhoto;
      // FutureBuilder 在新请求期间可能保留上一次结果，只使用当前照片的内容。
      final content = snapshot.data?.photo.id == photoId ? snapshot.data : null;
      final photo = content?.photo;
      final error = snapshot.connectionState == ConnectionState.done
          ? snapshot.error
          : null;
      return TianlaiSpaceScaffold(
        space: TianlaiVisualSpace.daylight,
        appBar: AppBar(
          title: const Text('相片'),
          actions: [
            IconButton(
              key: const Key('make-quote-card'),
              tooltip: '制作金句卡',
              onPressed: _shareBusy || photo == null
                  ? null
                  : () => _makeShare(photo),
              icon: _shareBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_outlined),
            ),
          ],
        ),
        body: Builder(
          builder: (context) => _photoBody(photoId, content, error),
        ),
        bottomNavigationBar: EntryComposer(
          repository: widget.repository,
          photoId: photoId,
          editorKey: const Key('album-text-note'),
          voiceKey: const Key('album-voice-note'),
          voice: () => _voiceNote(photoId),
          editor: () => _textNote(photoId),
          onSaved: () => _reload(photoId),
        ),
      );
    },
  );

  Widget _photoBody(
    String photoId,
    _PhotoDetails? content,
    Object? error,
  ) => FutureBuilder<List<AlbumPhoto>>(
    future: _film,
    builder: (context, snapshot) {
      final film = snapshot.data ?? const <AlbumPhoto>[];
      final index = film.indexWhere((photo) => photo.id == photoId);
      final preview = content?.photo ?? (index < 0 ? null : film[index]);
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
        children: [
          if (preview != null) _photoPreview(preview, film, index),
          if (film.length > 1) _filmStrip(context, film, photoId),
          if (error != null)
            LoadFailure(error: error, onRetry: () => _reload(photoId))
          else if (content == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            const SizedBox(height: 14),
            if (content.config != null &&
                !isPendingAlbumPhoto(content.photo)) ...[
              Text(
                widget.repository.album.groupLabel(
                  content.photo,
                  content.config,
                ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
            ],
            if (content.photo.caption case final caption?) Text(caption),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  '拍摄于 ${isPendingAlbumPhoto(content.photo) ? '日期待确认' : dateLabel(content.photo.capturedAt)}',
                  style: numerals(
                    Theme.of(context).textTheme.bodySmall!,
                  ).copyWith(fontFamilyFallback: const ['Noto Sans SC']),
                ),
                TextButton(
                  key: const Key('album-edit-captured-date'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.tianlai.muted,
                  ),
                  onPressed: () => _editCapturedDate(content.photo),
                  child: const Text('修改拍摄日期'),
                ),
              ],
            ),
            if (content.links.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text('关联记录'),
              for (final entry in content.links)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.displayTitle),
                  subtitle: Text(
                    entry.forXiaotong
                        ? widget.repository.profile.keepsakeLabel
                        : '私密',
                  ),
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
            if (content.notes.isNotEmpty) ...[
              const Divider(height: 32),
              Row(
                children: [
                  Text('照片下的补充', style: Theme.of(context).textTheme.titleLarge),
                  const Spacer(),
                  Text(
                    '${content.notes.length}',
                    style: TextStyle(color: context.tianlai.muted),
                  ),
                ],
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
                          note.forXiaotong
                              ? widget.repository.profile.keepsakeLabel
                              : '私密',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const Divider(height: 24),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ],
      );
    },
  );

  Widget _photoPreview(AlbumPhoto photo, List<AlbumPhoto> film, int index) {
    final media = photo.media;
    final ratio = media.width > 0 && media.height > 0
        ? media.width / media.height
        : 1.0;
    return GestureDetector(
      key: ValueKey('album-photo-preview:${photo.id}'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _swipeDistance = 0,
      onHorizontalDragUpdate: (details) => _swipeDistance += details.delta.dx,
      onHorizontalDragEnd: (details) {
        if (photo.id != _selectedPhoto || index < 0) return;
        final speed = details.primaryVelocity ?? 0;
        final direction = _swipeDistance.abs() >= 56
            ? _swipeDistance.sign
            : (speed.abs() >= 400 ? speed.sign : 0);
        if (direction == 0) return;
        final next = index + (direction < 0 ? 1 : -1);
        if (next >= 0 && next < film.length) _selectPhoto(film[next].id);
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .62,
        ),
        child: AspectRatio(
          aspectRatio: ratio,
          child: ClipRRect(
            borderRadius: TianlaiRadii.surface,
            child: Image.file(
              File(media.path),
              fit: BoxFit.contain,
              semanticLabel: '照片',
              errorBuilder: (_, _, _) => const Center(child: Text('照片原件读取失败')),
            ),
          ),
        ),
      ),
    );
  }

  Widget _filmStrip(
    BuildContext context,
    List<AlbumPhoto> film,
    String photoId,
  ) => SizedBox(
    height: 68,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: film.length,
      separatorBuilder: (_, _) => const SizedBox(width: 4),
      itemBuilder: (context, index) {
        final photo = film[index];
        final selected = photo.id == photoId;
        return Semantics(
          label: '第 ${index + 1} 张照片',
          selected: selected,
          button: true,
          child: InkWell(
            onTap: () => _selectPhoto(photo.id),
            child: Container(
              width: 56,
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                border: Border.all(
                  color: selected
                      ? context.tianlai.accent
                      : context.tianlai.line,
                  width: 2,
                ),
              ),
              child: Image.file(
                File(photo.media.path),
                cacheWidth: 128,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(),
              ),
            ),
          ),
        );
      },
    ),
  );
}
