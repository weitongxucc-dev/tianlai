import 'dart:io';
import 'dart:ui' as ui;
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
import '../ui/dialog_actions.dart';
import '../ui/empty_state.dart';
import '../ui/mosaic_memory_hero.dart';
import 'album_importer.dart';
import 'album_store.dart';
import 'album_stories.dart';
import 'story_screen.dart';
import 'photo_comparison.dart';
import 'album_share_store.dart';

const _blueHourTop = Color(0xffdae2fc);
const _blueHourSurface = Color(0xfff1f3ff);
const _blueHourDusk = Color(0xffd7c3d3);
const _blueHourPrimary = Color(0xff1e2a5a);
const _blueHourPrimaryContainer = Color(0xff3e5a9a);
const _blueHourRaised = Color(0xeaffffff);
const _blueHourSunken = Color(0xffdae2fc);
const _blueHourInk = Color(0xff131b2e);
const _blueHourMuted = Color(0xff45464f);
const _blueHourLine = Color(0xffc6c5d0);

const _albumTokens = TianlaiThemeTokens(
  surface: _blueHourSurface,
  surfaceRaised: _blueHourRaised,
  surfaceSunken: _blueHourSunken,
  ink: _blueHourInk,
  muted: _blueHourMuted,
  line: _blueHourLine,
  accent: _blueHourPrimary,
  accentSoft: Color(0xffd9e2ff),
  accentText: _blueHourPrimary,
  onAccent: _blueHourSurface,
  memory: _blueHourPrimaryContainer,
  signal: _blueHourPrimaryContainer,
  signalSoft: Color(0xffd9e2ff),
  player: Color(0xff0a1325),
  playerText: _blueHourSurface,
);

ThemeData _albumTheme(ThemeData base) {
  final text = base.textTheme.apply(
    fontFamily: 'Noto Sans SC',
    bodyColor: _blueHourInk,
    displayColor: _blueHourInk,
  );
  return base.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    colorScheme: base.colorScheme.copyWith(
      primary: _blueHourPrimary,
      onPrimary: _blueHourSurface,
      primaryContainer: const Color(0xffd9e2ff),
      onPrimaryContainer: _blueHourPrimary,
      surface: _blueHourSurface,
      onSurface: _blueHourInk,
      surfaceContainerLowest: _blueHourSurface,
      surfaceContainerLow: _blueHourSurface,
      surfaceContainer: _blueHourSunken,
      surfaceContainerHigh: _blueHourRaised,
      surfaceContainerHighest: _blueHourRaised,
      onSurfaceVariant: _blueHourMuted,
      outline: _blueHourLine,
      outlineVariant: _blueHourLine,
    ),
    textTheme: text,
    extensions: const [_albumTokens],
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: _blueHourInk,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      surfaceTintColor: Colors.transparent,
      iconTheme: const IconThemeData(color: _blueHourInk),
      actionsIconTheme: const IconThemeData(color: _blueHourInk),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: _blueHourPrimary,
        foregroundColor: _blueHourSurface,
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: _blueHourPrimary,
      foregroundColor: _blueHourSurface,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      hintStyle: text.bodyMedium?.copyWith(color: _blueHourMuted),
      prefixIconColor: _blueHourMuted,
      suffixIconColor: _blueHourMuted,
      enabledBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _blueHourLine),
      ),
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _blueHourPrimary, width: 1.2),
      ),
    ),
  );
}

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
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  bool _hasPhotos = false;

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
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: _albumTheme(baseTheme),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_blueHourTop, _blueHourSurface, _blueHourDusk],
              stops: [0, .48, 1],
            ),
          ),
          child: Scaffold(
            appBar: AppBar(
              title: const Text('小桐相册'),
              actions: [
                IconButton(
                  tooltip: '成长故事',
                  icon: const Icon(Icons.collections_bookmark_outlined),
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StoryScreen(
                        repository: widget.repository,
                        openPhoto: (context, photo) =>
                            Navigator.of(context).push<void>(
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
            body:
                FutureBuilder<
                  ({AlbumAgeConfig? config, List<AlbumPhoto> photos})
                >(
                  future: _content,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return LoadFailure(
                        error: snapshot.error!,
                        onRetry: _reload,
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final content = snapshot.data!;
                    final config = content.config;
                    if (content.photos.isEmpty) {
                      return config == null ? _unconfigured() : _empty(config);
                    }
                    final groups = <String, List<AlbumPhoto>>{};
                    for (final photo in content.photos) {
                      final label = isPendingAlbumPhoto(photo) || config == null
                          ? '待整理'
                          : widget.repository.album.groupLabel(photo, config);
                      groups.putIfAbsent(label, () => []).add(photo);
                    }
                    return CustomScrollView(
                      slivers: [
                        if (content.photos.length >= 2)
                          SliverToBoxAdapter(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PhotoComparison(
                                      repository: widget.repository,
                                      photos: content.photos,
                                      config: config,
                                    ),
                                  ),
                                ),
                                child: const Text('成长对照'),
                              ),
                            ),
                          ),
                        if (config != null)
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                            sliver: SliverToBoxAdapter(
                              child: _albumHeader(
                                config,
                                content.photos.length,
                              ),
                            ),
                          ),
                        for (final group in groups.entries) ...[
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                            sliver: SliverToBoxAdapter(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      group.key,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                    ),
                                  ),
                                  Text(
                                    '${group.value.length} 张',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  if (config == null)
                                    TextButton(
                                      onPressed: _configureAge,
                                      child: const Text('出生日期'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: SliverList.builder(
                              itemCount: group.value.length,
                              itemBuilder: (context, index) {
                                final photo = group.value[index];
                                return _PhotoCard(
                                  photo: photo,
                                  onTap: () => _openPhoto(photo),
                                );
                              },
                            ),
                          ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 100)),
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
          ),
        ),
      ),
    );
  }

  Widget _unconfigured() => EmptyState(
    icon: Icons.photo_library_outlined,
    title: '还没有相片',
    action: FilledButton.icon(
      onPressed: _addPhoto,
      icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
      label: const Text('添加照片'),
    ),
    secondary: TextButton(
      style: TextButton.styleFrom(foregroundColor: context.tianlai.muted),
      onPressed: _configureAge,
      child: const Text('配置出生日期'),
    ),
  );

  Widget _empty(AlbumAgeConfig config) => EmptyState(
    icon: Icons.photo_library_outlined,
    title: '还没有相片',
    detail: _sourceBanner(config),
    action: FilledButton.icon(
      onPressed: _addPhoto,
      icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
      label: const Text('添加照片'),
    ),
  );

  Widget _albumHeader(AlbumAgeConfig config, int photoCount) {
    final now = DateTime.now();
    final birth = config.birthDate;
    final months =
        (now.year - birth.year) * 12 +
        now.month -
        birth.month -
        (now.day < birth.day ? 1 : 0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 250,
            child: MosaicMemoryHero(
              title: '小桐的成长',
              subtitle: '${dateLabel(birth)} · $photoCount 张',
              progress: (months / 216).clamp(0.0, 1.0),
              onTap: _configureAge,
            ),
          ),
          const SizedBox(height: 18),
          Text('成长归档', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(
            '拖动上方画面，看看这一段成长留下的光。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TianlaiRule(),
        ],
      ),
    );
  }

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
    return Scaffold(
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
  const _PhotoCard({required this.photo, required this.onTap});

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
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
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
              Padding(
                key: const Key('album-photo-caption'),
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(date, style: Theme.of(context).textTheme.bodySmall),
                    if (photo.caption != null)
                      Text(
                        photo.caption!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                  ],
                ),
              ),
            ],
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
          onError: (Object e) {
            if (mounted) setState(() => _error = '$e');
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
    var keep = false;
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
      if (mounted && save == true) {
        keep = true;
        Navigator.pop(context, rendered);
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (!keep && result != null && await result.file.exists()) {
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
          SwitchListTile(
            title: const Text('日期与年龄'),
            value: _showDate,
            onChanged: _rendering ? null : (v) => setState(() => _showDate = v),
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
  bool _darkroom = true;
  late String _selectedPhoto = widget.photoId;
  late final Future<List<AlbumPhoto>> _film = widget.repository.album.list();
  bool _shareBusy = false;
  String? _shareError;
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
      _shareError = null;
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
    setState(() {
      _shareBusy = true;
      _shareError = null;
    });
    try {
      final result = await showDialog<AlbumShareResult>(
        context: context,
        builder: (_) =>
            _QuoteCardDialog(repository: widget.repository, photo: photo),
      );
      if (result == null || !mounted) return;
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
      if (mounted && _selectedPhoto == photo.id) {
        setState(() => _shareError = '$error');
      }
    } finally {
      if (mounted) setState(() => _shareBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: buildTheme(
      brightness: _darkroom ? Brightness.dark : Brightness.light,
    ),
    child: Builder(builder: _gallery),
  );
  Widget _gallery(BuildContext context) => FutureBuilder<_PhotoDetails>(
    future: _content,
    builder: (context, snapshot) {
      final photoId = _selectedPhoto;
      // FutureBuilder 在新请求期间可能保留上一次结果，只使用当前照片的内容。
      final content = snapshot.data?.photo.id == photoId ? snapshot.data : null;
      final photo = content?.photo;
      final error = snapshot.connectionState == ConnectionState.done
          ? snapshot.error
          : null;
      return Scaffold(
        backgroundColor: _darkroom ? playerBlack : context.tianlai.surface,
        appBar: AppBar(
          title: const Text('相片'),
          actions: [
            TextButton(
              onPressed: () => setState(() => _darkroom = !_darkroom),
              child: Text(_darkroom ? '白昼' : '暗房'),
            ),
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
        body: _photoBody(photoId, content, error),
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
            if (content.config != null) ...[
              Text(
                widget.repository.album.groupLabel(
                  content.photo,
                  content.config,
                ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    '拍摄于 ${isPendingAlbumPhoto(content.photo) ? '日期待确认' : dateLabel(content.photo.capturedAt)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
                  subtitle: Text(entry.forXiaotong ? '留给小桐' : '私密'),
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
                          note.forXiaotong ? '留给小桐' : '私密',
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
    final file = File(photo.media.path);
    return GestureDetector(
      key: ValueKey('album-photo-preview:${photo.id}'),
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
      child: AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: TianlaiRadii.surface,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_darkroom)
                Opacity(
                  opacity: .35,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Image.file(
                      file,
                      cacheWidth: 128,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Image.file(
                  file,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      const Center(child: Text('照片原件读取失败')),
                ),
              ),
            ],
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
