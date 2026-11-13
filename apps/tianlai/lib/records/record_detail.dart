import 'dart:io';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../ui/app_theme.dart';
import '../media/attachment_device.dart';
import '../media/attachment_store.dart';
import '../ai/ai_services.dart';
import '../ai/ai_config_device.dart';
import '../media/original_audio_player.dart';
import '../recording/recording_screen.dart';
import 'record.dart';
import 'record_editor.dart';
import 'record_repository.dart';

class RecordDetail extends StatefulWidget {
  const RecordDetail({
    super.key,
    required this.repository,
    required this.entryId,
  });
  final RecordRepository repository;
  final String entryId;
  @override
  State<RecordDetail> createState() => _RecordDetailState();
}

class _RecordDetailState extends State<RecordDetail> {
  late Future<(RecordEntry, List<RecordEntry>)> _content;
  @override
  void initState() {
    super.initState();
    _reload();
    widget.repository.addListener(_reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    setState(() {
      _content = _load();
    });
  }

  Future<(RecordEntry, List<RecordEntry>)> _load() async => (
    await widget.repository.get(widget.entryId),
    await widget.repository.additions(widget.entryId),
  );

  Future<void> _history(RecordEntry entry) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          RevisionHistory(repository: widget.repository, entry: entry),
    ),
  );

  Widget _policies(RecordEntry entry, {RecordEntry? parent}) {
    final future = entry.forXiaotong && (parent?.forXiaotong ?? true);
    final ai = entry.allowAi && (parent?.allowAi ?? true);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        Chip(
          avatar: Icon(
            future
                ? Icons.bookmark_outline_rounded
                : Icons.lock_outline_rounded,
            size: 15,
            color: future ? blue : muted,
          ),
          label: Text(future ? '留给小桐 · 尚未开放' : '私密 · 仅自己'),
        ),
        Chip(
          avatar: Icon(
            ai ? Icons.auto_awesome_outlined : Icons.visibility_off_outlined,
            size: 15,
            color: ai ? blue : muted,
          ),
          label: Text(ai ? '允许 AI 参考 · 未启用模型' : '已排除 AI 参考'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('记录')),
    body: FutureBuilder<(RecordEntry, List<RecordEntry>)>(
      future: _content,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _reload);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (entry, additions) = snapshot.data!;
        return SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            dateLabel(entry.createdAt, time: true),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        IconButton(
                          tooltip: '编辑主记录',
                          onPressed: () => openRecordEditor(
                            context,
                            widget.repository,
                            entry: entry,
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 20),
                        ),
                        IconButton(
                          tooltip: '查看主记录修订',
                          onPressed: () => _history(entry),
                          icon: const Icon(Icons.history, size: 22),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _policies(entry),
                    const SizedBox(height: 20),
                    if (entry.title.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: SelectableText(
                          entry.title,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                    SelectableText(
                      entry.body,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    EntryOriginalAudio(
                      store: widget.repository.recordings,
                      entryId: entry.id,
                    ),
                    EntryAiPanel(
                      repository: widget.repository,
                      entryId: entry.id,
                    ),
                    EntryAttachments(
                      store: widget.repository.attachments,
                      entryId: entry.id,
                    ),
                    if (DateUtils.dateOnly(entry.occurredAt) !=
                        DateUtils.dateOnly(entry.createdAt))
                      Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: Text(
                          '发生于 ${dateLabel(entry.occurredAt)} · 补记于 ${dateLabel(entry.createdAt)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (entry.song case final song?)
                      Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.music_note_outlined,
                              size: 18,
                              color: blue,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${song.title} · ${song.artist}',
                                style: const TextStyle(color: blue),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (entry.revision > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          '第 ${entry.revision} 版 · 修改于 ${dateLabel(entry.updatedAt, time: true)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    const Divider(height: 48),
                    Row(
                      children: [
                        Text(
                          '继续记',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Spacer(),
                        Text(
                          '${additions.length}',
                          style: const TextStyle(color: muted),
                        ),
                      ],
                    ),
                    if (additions.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          '后来想到的，也可以留在这条下面。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    for (final addition in additions)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.circle_outlined,
                                  size: 8,
                                  color: blue,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    dateLabel(addition.createdAt, time: true),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '编辑补充',
                                  onPressed: () => openRecordEditor(
                                    context,
                                    widget.repository,
                                    entry: addition,
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '查看补充修订',
                                  onPressed: () => _history(addition),
                                  icon: const Icon(Icons.history, size: 20),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(left: 20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(
                                    addition.body,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodyLarge,
                                  ),
                                  EntryOriginalAudio(
                                    store: widget.repository.recordings,
                                    entryId: addition.id,
                                  ),
                                  EntryAiPanel(
                                    repository: widget.repository,
                                    entryId: addition.id,
                                  ),
                                  EntryAttachments(
                                    store: widget.repository.attachments,
                                    entryId: addition.id,
                                  ),
                                  const SizedBox(height: 10),
                                  _policies(addition, parent: entry),
                                ],
                              ),
                            ),
                            const Divider(height: 32),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: raisedSurface,
                  border: const Border(top: BorderSide(color: line)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const Key('append-record'),
                        onPressed: () => openRecordEditor(
                          context,
                          widget.repository,
                          parent: entry,
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('继续补充'),
                        style: FilledButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          minimumSize: const Size(48, 52),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const Key('append-recording'),
                      tooltip: '语音补充',
                      icon: const Icon(Icons.mic_none_rounded),
                      onPressed: () => openRecording(
                        context,
                        widget.repository,
                        parent: entry,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class EntryAiPanel extends StatefulWidget {
  const EntryAiPanel({
    super.key,
    required this.repository,
    required this.entryId,
  });

  final RecordRepository repository;
  final String entryId;

  @override
  State<EntryAiPanel> createState() => _EntryAiPanelState();
}

class _EntryAiPanelState extends State<EntryAiPanel> {
  late Future<AiTextState?> _state;
  late Future<AiProviderConfig> _config;
  late final TextEditingController _corrected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _corrected = TextEditingController();
    _state = widget.repository.ai.get(widget.entryId);
    _config = AiConfigDevice.read();
    widget.repository.addListener(_reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    _corrected.dispose();
    super.dispose();
  }

  void _reload() {
    if (mounted) {
      setState(() => _state = widget.repository.ai.get(widget.entryId));
      _config = AiConfigDevice.read();
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      _reload();
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<AiCoordinator> _coordinator() async => AiCoordinator(
    widget.repository,
    services: AiServices.fromConfig(await AiConfigDevice.read()),
  );

  String _jobLabel(AiJob job) => switch (job.status) {
    'not_configured' => '尚未配置',
    'running' => '处理中',
    'succeeded' => '已完成',
    'failed' => '失败：${job.error ?? '未知错误'}',
    _ => job.status,
  };

  @override
  Widget build(BuildContext context) => FutureBuilder<AiProviderConfig>(
    future: _config,
    builder: (context, configSnapshot) => FutureBuilder<AiTextState?>(
      future: _state,
      builder: (context, snapshot) {
        final config = configSnapshot.data ?? const AiProviderConfig();
        final state = snapshot.data;
        final latestTranscription = state?.jobs
            .where((job) => job.kind == 'transcription')
            .firstOrNull;
        final latestPolish = state?.jobs
            .where((job) => job.kind == 'polish')
            .firstOrNull;
        if (state?.correctedText != null && _corrected.text.isEmpty) {
          _corrected.text = state!.correctedText!;
        }
        return Card(
          margin: const EdgeInsets.only(top: 18),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'AI 转写与润色',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    if (_busy)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (state?.originalText == null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await (await _coordinator()).requestTranscription(
                              widget.entryId,
                            );
                          }),
                    child: const Text('转写原音'),
                  )
                else ...[
                  const Text('初始转写原文'),
                  SelectableText(state!.originalText!),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _corrected,
                    minLines: 2,
                    maxLines: 5,
                    decoration: const InputDecoration(labelText: '用户修正原文'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await AiCoordinator(
                              widget.repository,
                            ).saveCorrection(widget.entryId, _corrected.text);
                          }),
                    child: const Text('保存修正'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await (await _coordinator()).requestPolish(
                              widget.entryId,
                            );
                          }),
                    child: const Text('请求润色'),
                  ),
                  if (state.pendingPolish case final pending?) ...[
                    const Text('待确认润色版'),
                    SelectableText(pending),
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                              await (await _coordinator()).confirmPolish(
                                widget.entryId,
                              );
                            }),
                      child: const Text('确认写入润色版'),
                    ),
                  ],
                  if (state.confirmedPolish case final confirmed?) ...[
                    const Text('已确认润色版'),
                    SelectableText(confirmed),
                  ],
                ],
                if (latestTranscription != null)
                  Text('转写：${_jobLabel(latestTranscription)}'),
                if (latestPolish != null) Text('润色：${_jobLabel(latestPolish)}'),
                Text(
                  '配置：MiniMax ${config.minimaxConfigured ? '已配置' : '未配置'} · '
                  'DeepSeek 文本备用 ${config.deepseekConfigured ? '已配置' : '未配置'}',
                ),
                const Text('没有凭据时不会请求模型；原音和原文始终保留。'),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class EntryAttachments extends StatefulWidget {
  const EntryAttachments({
    super.key,
    required this.store,
    required this.entryId,
  });

  final AttachmentStore store;
  final String entryId;

  @override
  State<EntryAttachments> createState() => _EntryAttachmentsState();
}

class _EntryAttachmentsState extends State<EntryAttachments> {
  late Future<List<MediaAttachment>> _attachments;

  @override
  void initState() {
    super.initState();
    _attachments = widget.store.forEntry(widget.entryId);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MediaAttachment>>(
    future: _attachments,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Text('附件读取失败：${snapshot.error}');
      final attachments = snapshot.data;
      if (attachments == null || attachments.isEmpty) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('附件'),
            const SizedBox(height: 10),
            for (final attachment in attachments)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _AttachmentCard(attachment: attachment),
              ),
          ],
        ),
      );
    },
  );
}

class _AttachmentCard extends StatelessWidget {
  const _AttachmentCard({required this.attachment});

  final MediaAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final preview = attachment.kind == AttachmentKind.image
        ? ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              File(attachment.path),
              width: double.infinity,
              height: 180,
              fit: BoxFit.cover,
              errorBuilder: (_, error, _) => Text('图片原件无法读取：$error'),
            ),
          )
        : null;
    return InkWell(
      onTap: () async {
        try {
          await AttachmentDevice.open(attachment);
        } catch (error) {
          if (context.mounted) showFailure(context, error);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (attachment.kind == AttachmentKind.image) preview!,
          if (attachment.kind != AttachmentKind.image)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(switch (attachment.kind) {
                    AttachmentKind.video => Icons.movie_outlined,
                    AttachmentKind.link => Icons.link,
                    AttachmentKind.image => Icons.image_outlined,
                  }, color: blue),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      attachment.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.open_in_new, size: 18),
                ],
              ),
            ),
          if (attachment.kind == AttachmentKind.image)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                attachment.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}

class RevisionHistory extends StatefulWidget {
  const RevisionHistory({
    super.key,
    required this.repository,
    required this.entry,
  });
  final RecordRepository repository;
  final RecordEntry entry;
  @override
  State<RevisionHistory> createState() => _RevisionHistoryState();
}

class _RevisionHistoryState extends State<RevisionHistory> {
  late Future<List<RecordRevision>> _history;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    _history = widget.repository.history(widget.entry.id);
  }

  Future<void> _restore(RecordRevision revision) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('恢复第 ${revision.number} 版正文？'),
        content: const Text('将保存为新的修订，之后的版本仍保留。私密、AI 选择和歌曲关联保持当前设置。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('恢复为新修订'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final current = widget.entry;
      await widget.repository.save(
        RecordDraft(
          id: const Uuid().v4(),
          scope: 'restore:${current.id}',
          kind: DraftKind.edit,
          entryId: current.id,
          targetId: current.id,
          baseRevision: current.revision,
          occurredAt: current.occurredAt,
          title: revision.title,
          body: revision.body,
          forXiaotong: current.forXiaotong,
          allowAi: current.allowAi,
          song: current.song,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('修订记录')),
    body: FutureBuilder<List<RecordRevision>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(
            error: snapshot.error!,
            onRetry: () => setState(() {
              _history = widget.repository.history(widget.entry.id);
            }),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              '原始记录一直保留。恢复旧版，会生成新的修订。',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 16),
            for (final revision in snapshot.data!)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  '第 ${revision.number} 版${revision.number == widget.entry.revision ? ' · 当前' : ''}',
                ),
                subtitle: Text(dateLabel(revision.savedAt, time: true)),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      '${revision.title.isEmpty ? '' : '${revision.title}\n\n'}${revision.body}',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                  if (revision.number != widget.entry.revision)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _saving ? null : () => _restore(revision),
                        child: const Text('恢复此版正文'),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
              ),
          ],
        );
      },
    ),
  );
}
