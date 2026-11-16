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

  Widget _policies(
    BuildContext context,
    RecordEntry entry, {
    RecordEntry? parent,
  }) {
    final future = entry.forXiaotong && (parent?.forXiaotong ?? true);
    final ai = entry.allowAi && (parent?.allowAi ?? true);
    final tokens = context.tianlai;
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
            color: future ? tokens.ink : tokens.muted,
          ),
          label: Text(future ? '留给小桐 · 尚未开放' : '私密 · 仅自己'),
        ),
        Chip(
          avatar: Icon(
            ai ? Icons.auto_awesome_outlined : Icons.visibility_off_outlined,
            size: 15,
            color: ai ? tokens.ink : tokens.muted,
          ),
          label: Text(ai ? '允许 AI 参考' : '已排除 AI 参考'),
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
                    TianlaiSurface(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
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
                          const SizedBox(height: 10),
                          _policies(context, entry),
                          if (entry.title.isNotEmpty) ...[
                            const SizedBox(height: 22),
                            SelectableText(
                              entry.title,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ],
                          const SizedBox(height: 14),
                          SelectableText(
                            entry.body,
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                    EntryOriginalAudio(
                      store: widget.repository.recordings,
                      entryId: entry.id,
                    ),
                    EntryAiPanel(
                      repository: widget.repository,
                      entryId: entry.id,
                      allowAi: entry.allowAi,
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
                            Icon(
                              Icons.music_note_outlined,
                              size: 18,
                              color: context.tianlai.muted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${song.title} · ${song.artist}',
                                style: TextStyle(color: context.tianlai.muted),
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
                          style: TextStyle(color: context.tianlai.muted),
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
                                Icon(
                                  Icons.circle_outlined,
                                  size: 8,
                                  color: context.tianlai.muted,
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
                                    allowAi: addition.allowAi && entry.allowAi,
                                  ),
                                  EntryAttachments(
                                    store: widget.repository.attachments,
                                    entryId: addition.id,
                                  ),
                                  const SizedBox(height: 10),
                                  _policies(context, addition, parent: entry),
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
                  color: context.tianlai.surfaceRaised,
                  border: Border(top: BorderSide(color: context.tianlai.line)),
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
    this.allowAi = true,
  });

  final RecordRepository repository;
  final String entryId;
  final bool allowAi;

  @override
  State<EntryAiPanel> createState() => _EntryAiPanelState();
}

class _EntryAiPanelState extends State<EntryAiPanel> {
  late Future<AiTextState?> _state;
  late Future<AiProviderConfig> _config;
  late final TextEditingController _corrected;
  bool _busy = false;
  bool? _hasAudio;
  int _segments = 0;
  Duration _audioLength = Duration.zero;

  @override
  void initState() {
    super.initState();
    _corrected = TextEditingController();
    _state = widget.repository.ai.get(widget.entryId);
    _config = AiConfigDevice.read();
    _loadAudio();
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
      _loadAudio();
    }
  }

  Future<void> _loadAudio() async {
    final recordings = await widget.repository.recordings.forEntry(
      widget.entryId,
    );
    final segments = recordings.fold<int>(
      0,
      (total, draft) => total + draft.segments.length,
    );
    final milliseconds = recordings.fold<int>(
      0,
      (total, draft) => total + draft.durationMs,
    );
    if (!mounted) return;
    setState(() {
      _hasAudio = recordings.isNotEmpty;
      _segments = segments;
      _audioLength = Duration(milliseconds: milliseconds);
    });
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

  String _jobDetail(AiJob? job) => switch (job?.status) {
    null => '还没有记录',
    'not_configured' => '尚未配置模型',
    'running' => '处理中',
    'succeeded' => '已完成',
    'failed' => '失败：${job?.error ?? '未知错误'}',
    _ => job?.status ?? '还没有记录',
  };

  String _audioLabel(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  /// 按句子切分，让转写像歌词一样一行一句，便于逐句阅读和修正。
  List<String> _sentences(String text) {
    final parts = <String>[];
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(char);
      if ('。！？!?\n'.contains(char)) {
        final sentence = buffer.toString().trim();
        if (sentence.isNotEmpty) parts.add(sentence);
        buffer.clear();
      }
    }
    final rest = buffer.toString().trim();
    if (rest.isNotEmpty) parts.add(rest);
    return parts;
  }

  Widget _sentenceLines(BuildContext context, String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final sentence in _sentences(text))
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: SelectableText(
            sentence,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(height: 1.8),
          ),
        ),
    ],
  );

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
        final hasAudio = _hasAudio ?? false;
        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: TianlaiSurface(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: context.tianlai.surfaceSunken,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        color: context.tianlai.muted,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '原音与转写',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '原音 → 原文 → 修正 → 润色 → 确认',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                if (!widget.allowAi)
                  _notice(
                    context,
                    icon: Icons.visibility_off_outlined,
                    text: '这条记录已排除 AI 参考。原音和已有文字仍保留，不会发起模型请求。',
                  )
                else
                  ..._timeline(
                    context,
                    hasAudio: hasAudio,
                    original: state?.originalText,
                    corrected: state?.correctedText,
                    pending: state?.pendingPolish,
                    confirmed: state?.confirmedPolish,
                    transcription: latestTranscription,
                    polish: latestPolish,
                  ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _statusPill(
                      icon: config.minimaxConfigured
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                      label: config.minimaxConfigured
                          ? 'MiniMax 已配置'
                          : 'MiniMax 未配置',
                      active: config.minimaxConfigured,
                    ),
                    _statusPill(
                      icon: config.deepseekConfigured
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                      label: config.deepseekConfigured
                          ? 'DeepSeek 已配置'
                          : 'DeepSeek 未配置',
                      active: config.deepseekConfigured,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '原音与原文始终保留；模型失败时可以稍后重试。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  List<Widget> _timeline(
    BuildContext context, {
    required bool hasAudio,
    required String? original,
    required String? corrected,
    required String? pending,
    required String? confirmed,
    required AiJob? transcription,
    required AiJob? polish,
  }) {
    final pendingReady = pending != null && pending.isNotEmpty;
    final confirmedReady = confirmed != null && confirmed.isNotEmpty;
    final correctedReady = corrected != null && corrected.trim().isNotEmpty;
    final originalReady = original != null;
    return [
      _TimelineStage(
        title: '原音',
        detail: hasAudio
            ? '$_segments 个片段 · ${_audioLabel(_audioLength)}'
            : '还没有原音',
        state: hasAudio ? _StageState.done : _StageState.current,
        child: Text(
          hasAudio ? '原音保存在本机，用上方播放器回听；转写只读取这段原音。' : '先按住录音留下原音，或直接在记录正文里写。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
      _TimelineStage(
        title: '转写原文',
        detail: _jobDetail(transcription),
        state: originalReady
            ? _StageState.done
            : (hasAudio ? _StageState.current : _StageState.todo),
        child: originalReady
            ? _sentenceLines(
                context,
                original.isEmpty ? '模型没有识别出可用文字。' : original,
              )
            : hasAudio
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '把这段原音交给模型转成文字。原始录音会一直留在本机。',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await (await _coordinator()).requestTranscription(
                              widget.entryId,
                            );
                          }),
                    icon: const Icon(Icons.graphic_eq_rounded, size: 18),
                    label: const Text('转写原音'),
                  ),
                ],
              )
            : Text(
                '有原音之后，可以在这里得到逐句的原始转写。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
      ),
      _TimelineStage(
        title: '我的修正',
        detail: correctedReady ? '已保存' : null,
        state: correctedReady
            ? _StageState.done
            : (originalReady ? _StageState.current : _StageState.todo),
        child: originalReady
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _corrected,
                    minLines: 2,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: '逐句改成你想保留的样子',
                      hintText: '事实和语气都可以改；原文不会被覆盖',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                await AiCoordinator(
                                  widget.repository,
                                ).saveCorrection(
                                  widget.entryId,
                                  _corrected.text,
                                );
                              }),
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: const Text('保存修正'),
                      ),
                      const Spacer(),
                      if (correctedReady)
                        Text(
                          '原始转写仍保留',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ],
              )
            : Text(
                '先有转写原文，再逐句修正。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
      ),
      _TimelineStage(
        title: '待确认润色',
        detail: pendingReady ? '等你确认' : _jobDetail(polish),
        state: pendingReady
            ? _StageState.current
            : (confirmedReady
                  ? _StageState.done
                  : (correctedReady || originalReady
                        ? _StageState.current
                        : _StageState.todo)),
        child: pendingReady
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sentenceLines(context, pending),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await (await _coordinator()).confirmPolish(
                              widget.entryId,
                            );
                          }),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('确认写入润色版'),
                  ),
                ],
              )
            : _polishRequest(
                context,
                hasSource: correctedReady || originalReady,
              ),
      ),
      _TimelineStage(
        title: '已确认润色版',
        detail: confirmedReady ? '已入库' : '还没有确认',
        state: confirmedReady ? _StageState.done : _StageState.todo,
        last: true,
        child: confirmedReady
            ? _sentenceLines(context, confirmed)
            : Text(
                '确认后会写入这条记录；原音和原文仍然保留，可以回看每一步。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
      ),
    ];
  }

  Widget _polishRequest(BuildContext context, {required bool hasSource}) {
    if (!hasSource) {
      return Text(
        '保存修正后，可以请模型润色。润色版要先确认才会写入。',
        style: Theme.of(context).textTheme.bodyMedium,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '请模型润色已保存的文字；原文与修正都保留。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _run(() async {
                  await (await _coordinator()).requestPolish(widget.entryId);
                }),
          icon: const Icon(Icons.auto_awesome, size: 17),
          label: const Text('请求润色'),
        ),
      ],
    );
  }

  Widget _notice(
    BuildContext context, {
    required IconData icon,
    required String text,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: context.tianlai.surfaceSunken,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: context.tianlai.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );

  Widget _statusPill({
    required IconData icon,
    required String label,
    bool active = false,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: active
          ? Theme.of(context).colorScheme.primaryContainer
          : Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: active
            ? Theme.of(context).colorScheme.primary.withValues(alpha: .22)
            : Theme.of(context).colorScheme.outlineVariant,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 15,
          color: active
              ? Theme.of(context).colorScheme.onPrimaryContainer
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: active
                ? Theme.of(context).colorScheme.onPrimaryContainer
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

enum _StageState { done, current, todo }

/// 转写时间轴的一段：左侧连续轴线 + 当前阶段高亮。
class _TimelineStage extends StatelessWidget {
  const _TimelineStage({
    required this.title,
    required this.state,
    required this.child,
    this.detail,
    this.last = false,
  });

  final String title;
  final String? detail;
  final _StageState state;
  final Widget child;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final active = state == _StageState.current;
    final done = state == _StageState.done;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                const SizedBox(height: 6),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done
                        ? tokens.muted
                        : active
                        ? tokens.accent
                        : tokens.surfaceRaised,
                    border: Border.all(
                      color: active
                          ? tokens.accentText
                          : done
                          ? tokens.muted
                          : tokens.line,
                      width: active ? 3 : 2,
                    ),
                  ),
                ),
                if (!last)
                  Expanded(child: Container(width: 2, color: tokens.line)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: text.titleMedium?.copyWith(
                            color: active
                                ? tokens.accentText
                                : done
                                ? tokens.ink
                                : tokens.muted,
                          ),
                        ),
                      ),
                      if (detail != null)
                        Text(
                          detail!,
                          style: text.labelMedium?.copyWith(
                            color: active ? tokens.accentText : tokens.muted,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: BoxDecoration(
                      color: active ? tokens.accentSoft : tokens.surfaceSunken,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active
                            ? tokens.accent.withValues(alpha: .35)
                            : tokens.line,
                      ),
                    ),
                    child: child,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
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
            child: ColoredBox(
              // 图片未解码前的占位底色，避免暗底上闪出一块亮色。
              color: context.tianlai.surfaceSunken,
              child: Image.file(
                File(attachment.path),
                width: double.infinity,
                height: 180,
                fit: BoxFit.cover,
                errorBuilder: (_, error, _) => Text('图片原件无法读取：$error'),
              ),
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
                border: Border.all(color: context.tianlai.line),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(switch (attachment.kind) {
                    AttachmentKind.video => Icons.movie_outlined,
                    AttachmentKind.audio => Icons.audiotrack_outlined,
                    AttachmentKind.file => Icons.insert_drive_file_outlined,
                    AttachmentKind.link => Icons.link,
                    AttachmentKind.image => Icons.image_outlined,
                  }, color: context.tianlai.muted),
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
            Text(
              '原始记录一直保留。恢复旧版，会生成新的修订。',
              style: TextStyle(color: context.tianlai.muted),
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
