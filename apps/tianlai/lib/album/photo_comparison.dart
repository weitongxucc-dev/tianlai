import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../export/backup_device.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'album_store.dart';
import 'blue_hour.dart';

class PhotoComparison extends StatefulWidget {
  const PhotoComparison({
    super.key,
    required this.repository,
    required this.photos,
    required this.config,
  });
  final RecordRepository repository;
  final List<AlbumPhoto> photos;
  final AlbumAgeConfig? config;
  @override
  State<PhotoComparison> createState() => _PhotoComparisonState();
}

class _PhotoComparisonState extends State<PhotoComparison> {
  final frame = GlobalKey();
  final selected = <AlbumPhoto>[];
  final crops = <String, double>{};
  late Future<List<ui.Image>> images;
  List<ui.Image> loaded = [];
  int generation = 0;
  bool saving = false;

  Future<List<ui.Image>> decode(List<AlbumPhoto> photos, int version) async {
    final result = <ui.Image>[];
    try {
      for (final photo in photos) {
        final bytes = await File(photo.media.path).readAsBytes();
        final codec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: photo.media.width >= photo.media.height ? 1200 : null,
          targetHeight: photo.media.width < photo.media.height ? 1200 : null,
          allowUpscaling: false,
        );
        try {
          result.add((await codec.getNextFrame()).image);
        } finally {
          codec.dispose();
        }
      }
      if (!mounted || version != generation) throw StateError('选片已更改');
      loaded = result;
      return result;
    } catch (_) {
      for (final image in result) {
        image.dispose();
      }
      rethrow;
    }
  }

  void updateSelection(VoidCallback change) {
    setState(() {
      change();
      for (final image in loaded) {
        image.dispose();
      }
      loaded = [];
      generation++;
      if (selected.length == 2) images = decode([...selected], generation);
    });
  }

  @override
  void dispose() {
    generation++;
    for (final image in loaded) {
      image.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() => saving = true);
    Directory? dir;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: 2048 / boundary.size.width,
      );
      try {
        final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        dir = await Directory.systemTemp.createTemp('album-comparison-');
        final file = File('${dir.path}/成长对照.png');
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        final saved = await BackupDevice.saveFile(
          file.path,
          '成长对照.png',
          'image/png',
        );
        if (mounted && saved) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('成长对照已保存')));
        }
      } finally {
        image.dispose();
      }
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (dir != null) await dir.delete(recursive: true);
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => albumBlueHourPage(
    context,
    Scaffold(
      appBar: AppBar(title: const Text('成长对照')),
      body: selected.length < 2
          ? ListView.builder(
              itemCount: widget.photos.length,
              itemBuilder: (_, i) {
                final p = widget.photos[i];
                return CheckboxListTile(
                  value: selected.contains(p),
                  title: Text(dateLabel(p.capturedAt)),
                  subtitle: widget.config == null
                      ? null
                      : Text(
                          widget.repository.album.groupLabel(p, widget.config),
                        ),
                  secondary: Image.file(
                    File(p.media.path),
                    width: 48,
                    height: 48,
                    cacheWidth: 128,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                  onChanged: (v) => updateSelection(() {
                    if (v == true) {
                      selected.add(p);
                    } else {
                      selected.remove(p);
                    }
                  }),
                );
              },
            )
          : FutureBuilder<List<ui.Image>>(
              key: ValueKey(generation),
              future: images,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return LoadFailure(
                    error: snapshot.error!,
                    onRetry: () => updateSelection(selected.clear),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    RepaintBoundary(
                      key: frame,
                      child: ColoredBox(
                        color: Theme.of(context).colorScheme.surface,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < 2; i++)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Column(
                                    children: [
                                      AspectRatio(
                                        aspectRatio: .8,
                                        child: RawImage(
                                          image: snapshot.data![i],
                                          fit: BoxFit.cover,
                                          alignment: Alignment(
                                            crops[selected[i].id] ?? 0,
                                            crops[selected[i].id] ?? 0,
                                          ),
                                        ),
                                      ),
                                      Text(dateLabel(selected[i].capturedAt)),
                                      if (widget.config != null)
                                        Text(
                                          widget.repository.album.groupLabel(
                                            selected[i],
                                            widget.config,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    for (final p in selected)
                      Row(
                        children: [
                          Text(p == selected.first ? '左图裁切' : '右图裁切'),
                          Expanded(
                            child: Slider(
                              min: -1,
                              max: 1,
                              value: crops[p.id] ?? 0,
                              onChanged: saving
                                  ? null
                                  : (v) => setState(() => crops[p.id] = v),
                            ),
                          ),
                        ],
                      ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => updateSelection(
                                  () =>
                                      selected.insert(0, selected.removeLast()),
                                ),
                          child: const Text('交换顺序'),
                        ),
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => updateSelection(selected.clear),
                          child: const Text('重新选片'),
                        ),
                        FilledButton(
                          onPressed: saving ? null : save,
                          child: const Text('保存对照图'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
    ),
  );
}
