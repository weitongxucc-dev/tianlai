import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../export/archive_actions.dart';
import '../media/attachment_store.dart';
import '../media/original_audio_player.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import '../ui/acoustic_icon.dart';
import '../ui/app_theme.dart';

class ArchiveScreen extends StatefulWidget {
  const ArchiveScreen({super.key, required this.repository});
  final RecordRepository repository;
  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

typedef _ArchiveStats = ({int recordCount, Map<String, int> mediaBytes});

class _ArchiveScreenState extends State<ArchiveScreen> {
  late Future<_ArchiveStats> _stats = _loadStats();
  bool _busy = false;

  Future<_ArchiveStats> _loadStats() => widget.repository.database.transaction((
    txn,
  ) async {
    final counts = await txn.rawQuery('SELECT COUNT(*) AS count FROM entries');
    final rows = await txn.rawQuery(
      "SELECT kind, SUM(bytes) AS bytes FROM media_originals WHERE kind <> 'link' "
      'GROUP BY kind HAVING SUM(bytes) > 0 ORDER BY kind',
    );
    return (
      recordCount: counts.single['count'] as int,
      mediaBytes: {
        for (final row in rows) row['kind'] as String: row['bytes'] as int,
      },
    );
  });

  void _refresh() {
    setState(() {
      _stats = _loadStats();
    });
  }

  Future<void> _run(
    Future<void> Function(BuildContext, RecordRepository) action,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(context, widget.repository);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _stats = _loadStats();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: AppBar(
      toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 21 ? 88 : 64,
      title: const Text('数据、备份与未来交付', maxLines: 2),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        children: [
          TianlaiToolGroup(
            children: [
              ListTile(
                leading: const AcousticIcon(AcousticGlyph.search, size: 20),
                title: const Text('查找记录与照片'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy ? null : () => Navigator.pop(context, true),
              ),
              ListTile(
                title: const Text('留给小桐预览'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy
                    ? null
                    : () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              ReaderPreview(repository: widget.repository),
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TianlaiToolGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '本机归档概览',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    FutureBuilder<_ArchiveStats>(
                      future: _stats,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return LoadFailure(
                            error: snapshot.error!,
                            onRetry: _refresh,
                          );
                        }
                        if (!snapshot.hasData) {
                          return const LinearProgressIndicator();
                        }
                        return _usage(context, snapshot.requireData);
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '带得走的完整归档',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    const Text('生成含记录、相册与本机原件的 ZIP。恢复前会先校验并预览可恢复的资料。'),
                    const SizedBox(height: 12),
                    _archiveButtons(),
                    if (_busy) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(semanticsLabel: '正在处理归档'),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _usage(BuildContext context, _ArchiveStats stats) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tianlai;
    final media = stats.mediaBytes.entries.toList();
    final totalBytes = media.fold(0, (total, entry) => total + entry.value);
    const labels = {
      'audio': '音频',
      'image': '照片',
      'video': '视频',
      'file': '文件',
      'recording': '原音',
    };
    final colors = [tokens.ink, tokens.accent, tokens.signal, tokens.memory];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (media.isNotEmpty) ...[
          ClipRRect(
            borderRadius: TianlaiRadii.control,
            child: Row(
              children: [
                for (final (index, entry) in media.indexed)
                  Expanded(
                    flex: entry.value,
                    child: ColoredBox(
                      color: colors[index % colors.length],
                      child: const SizedBox(height: 10),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final entry in media)
                Text(
                  '${labels[entry.key] ?? entry.key} ${_byteLabel(entry.value)}',
                  style: text.bodySmall,
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        const Divider(),
        const SizedBox(height: 6),
        Text('文字记录与补充 ${stats.recordCount} 条', style: text.bodyMedium),
        Text(
          totalBytes == 0 ? '还没有登记媒体原件' : '已登记媒体原件 ${_byteLabel(totalBytes)}',
          style: text.bodyMedium,
        ),
      ],
    );
  }

  String _byteLabel(int bytes) => switch (bytes) {
    >= 1073741824 => '${(bytes / 1073741824).toStringAsFixed(1)} GB',
    >= 1048576 => '${(bytes / 1048576).toStringAsFixed(1)} MB',
    >= 1024 => '${(bytes / 1024).toStringAsFixed(1)} KB',
    _ => '$bytes B',
  };

  Widget _archiveButtons() {
    final export = FilledButton(
      onPressed: _busy ? null : () => _run(exportArchive),
      child: const Text('生成 ZIP 归档', textAlign: TextAlign.center),
    );
    final restore = OutlinedButton(
      onPressed: _busy ? null : () => _run(restoreArchive),
      child: const Text('从归档恢复', textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
        if (largeText || box.maxWidth < 280) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [export, const SizedBox(height: 8), restore],
          );
        }
        return Row(
          children: [
            Expanded(child: export),
            const SizedBox(width: 12),
            Expanded(child: restore),
          ],
        );
      },
    );
  }
}

class ReaderPreview extends StatefulWidget {
  const ReaderPreview({super.key, required this.repository});
  final RecordRepository repository;
  @override
  State<ReaderPreview> createState() => _ReaderPreviewState();
}

class _ReaderPreviewState extends State<ReaderPreview> {
  late Future<List<RecordEntry>> visible = widget.repository.readerEntries();
  @override
  void initState() {
    super.initState();
    widget.repository.addListener(refresh);
  }

  void refresh() {
    setState(() {
      visible = widget.repository.readerEntries();
    });
  }

  @override
  void dispose() {
    widget.repository.removeListener(refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _previewBanner(),
        Expanded(child: SafeArea(top: false, child: _readerContent())),
      ],
    ),
  );

  Widget _previewBanner() {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final onBanner = tokens.surface;
    final brightness = ThemeData.estimateBrightnessForColor(tokens.ink);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: brightness,
        statusBarIconBrightness: brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: ColoredBox(
        color: tokens.ink,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          '小桐阅读视角预览',
                          style: text.titleMedium?.copyWith(color: onBanner),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '私密内容已隐藏',
                        style: text.bodySmall?.copyWith(color: onBanner),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: onBanner),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text(
                    '退出预览',
                    style: TextStyle(decoration: TextDecoration.underline),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _readerContent() => FutureBuilder<List<RecordEntry>>(
    future: visible,
    builder: (context, s) {
      if (s.hasError) return LoadFailure(error: s.error!, onRetry: refresh);
      if (s.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final entries = s.requireData;
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('声音、照片与写给你的信', style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 16),
          if (entries.isEmpty) const Text('还没有标记为「留给小桐」的内容'),
          for (final e in entries)
            Card(
              key: ValueKey(e.id),
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dateLabel(e.occurredAt),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (e.title.isNotEmpty)
                      Text(
                        e.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    if (e.body.isNotEmpty) SelectableText(e.body),
                    FutureBuilder(
                      future: widget.repository.attachments.forEntry(e.id),
                      builder: (context, media) => Column(
                        children: [
                          for (final m in media.data ?? [])
                            if (m.kind == AttachmentKind.image)
                              Image.file(
                                File(m.path),
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) =>
                                    const Text('照片原件暂不可读'),
                              ),
                        ],
                      ),
                    ),
                    EntryOriginalAudio(
                      key: ValueKey('audio:${e.id}'),
                      store: widget.repository.recordings,
                      entryId: e.id,
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
