import 'dart:io';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import '../ui/entry_composer.dart';
import '../media/attachment_device.dart';
import '../media/attachment_store.dart';
import '../ai/ai_services.dart';
import '../ai/ai_config_screen.dart';
import '../media/original_audio_player.dart';
import '../recording/recording_screen.dart';
import 'journal_paper.dart';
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

typedef _DetailContent = ({
  RecordEntry entry,
  RecordEntry? parent,
  List<RecordEntry> additions,
});

class _RecordDetailState extends State<RecordDetail> {
  late Future<_DetailContent> _content;
  RecordEntry? _entry;
  int _loadId = 0;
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
    final loadId = ++_loadId;
    setState(() {
      _content = _load().then((value) {
        if (mounted && loadId == _loadId && !identical(_entry, value.entry)) {
          setState(() => _entry = value.entry);
        }
        return value;
      });
    });
  }

  Future<_DetailContent> _load() async {
    final repository = widget.repository;
    final entry = await repository.get(widget.entryId);
    // Album and timeline links can open an addition directly. Its media
    // belong here, but new additions and inherited permissions use the root.
    if (entry.parentId case final id?) {
      return (
        entry: entry,
        parent: await repository.get(id),
        additions: const <RecordEntry>[],
      );
    }
    return (
      entry: entry,
      parent: null,
      additions: await repository.additions(entry.id),
    );
  }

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
      spacing: 14,
      runSpacing: 6,
      children: [
        _policy(
          context,
          icon: future
              ? Icons.bookmark_outline_rounded
              : Icons.lock_outline_rounded,
          label: future ? widget.repository.profile.keepsakeLabel : '私密',
          color: future ? tokens.ink : tokens.muted,
        ),
        _policy(
          context,
          icon: ai
              ? Icons.auto_awesome_outlined
              : Icons.visibility_off_outlined,
          label: ai ? '允许 AI 参考' : '已排除 AI 参考',
          color: ai ? tokens.ink : tokens.muted,
        ),
      ],
    );
  }

  Widget _policy(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 5),
      Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    return TianlaiSpaceScaffold(
      appBar: AppBar(
        titleSpacing: Navigator.canPop(context) ? 0 : 20,
        toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 22
            ? 96
            : 56,
        title: Text(
          entry?.parentId == null ? '手札' : '手札补充',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        actions: [
          if (entry != null) ...[
            IconButton(
              tooltip: '录音与转写对照',
              icon: const Icon(Icons.multitrack_audio_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TranscriptionScreen(
                    repository: widget.repository,
                    entry: entry,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '编辑',
              onPressed: () =>
                  openRecordEditor(context, widget.repository, entry: entry),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            IconButton(
              tooltip: '修订记录',
              onPressed: () => _history(entry),
              icon: const Icon(Icons.history, size: 22),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
      body: FutureBuilder<_DetailContent>(
        future: _content,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadFailure(error: snapshot.error!, onRetry: _reload);
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final (:entry, :parent, :additions) = snapshot.data!;
          return SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            JournalLeaf(
                              date: entry.occurredAt,
                              title: entry.title,
                              body: entry.body,
                              policy: _policies(context, entry, parent: parent),
                            ),
                            if (entry.growthSummary case final summary?) ...[
                              const SizedBox(height: 20),
                              Text(
                                '成长摘要',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                              const SizedBox(height: 6),
                              Text(summary),
                              if (entry.growthKeywords.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final keyword in entry.growthKeywords)
                                      Chip(label: Text(keyword)),
                                  ],
                                ),
                              ],
                            ],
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
                        allowAi: entry.allowAi && (parent?.allowAi ?? true),
                      ),
                      EntryAttachments(
                        key: ValueKey((entry.id, entry.revision)),
                        store: widget.repository.attachments,
                        entryId: entry.id,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: Text(
                          DateUtils.isSameDay(entry.occurredAt, entry.createdAt)
                              ? '写于 ${dateLabel(entry.createdAt, time: true)}'
                              : '发生于 ${dateLabel(entry.occurredAt)} · 补记于 ${dateLabel(entry.createdAt, time: true)}',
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
                                  song.label,
                                  style: TextStyle(
                                    color: context.tianlai.muted,
                                  ),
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
                      if (additions.isNotEmpty) ...[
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
                      ],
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
                                      allowAi:
                                          addition.allowAi && entry.allowAi,
                                    ),
                                    EntryAttachments(
                                      key: ValueKey((
                                        addition.id,
                                        addition.revision,
                                      )),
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
                if (parent != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.menu_book_outlined),
                      label: const Text('回到原手札继续记'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RecordDetail(
                            repository: widget.repository,
                            entryId: parent.id,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  EntryComposer(
                    repository: widget.repository,
                    parent: entry,
                    editorKey: const Key('append-record'),
                    voiceKey: const Key('append-recording'),
                    voice: () => openRecording(
                      context,
                      widget.repository,
                      parent: entry,
                    ),
                    editor: () => openRecordEditor(
                      context,
                      widget.repository,
                      parent: entry,
                    ),
                    onSaved: () {},
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class TranscriptionScreen extends StatelessWidget {
  const TranscriptionScreen({
    super.key,
    required this.repository,
    required this.entry,
  });
  final RecordRepository repository;
  final RecordEntry entry;
  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    appBar: tianlaiDetailBar(context, '录音与转写对照'),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(entry.displayTitle, style: Theme.of(context).textTheme.titleLarge),
        EntryOriginalAudio(store: repository.recordings, entryId: entry.id),
        FutureBuilder(
          future: repository.effectiveAiPermission(entry.id),
          builder: (context, s) => s.hasData
              ? EntryAiPanel(
                  repository: repository,
                  entryId: entry.id,
                  allowAi: s.requireData,
                )
              : s.hasError
              ? Text('读取失败：${s.error}')
              : const LinearProgressIndicator(),
        ),
      ],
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

  @override
  void initState() {
    super.initState();
    _corrected = TextEditingController();
    _state = widget.repository.ai.get(widget.entryId);
    _config = widget.repository.aiConfig.read();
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
      // 回调必须是 void：箭头写法会把赋值结果（Future）当返回值交给
      // setState，debug 下触发 “callback returned a Future” 断言。
      setState(() {
        _state = widget.repository.ai.get(widget.entryId);
      });
      _config = widget.repository.aiConfig.read();
      _loadAudio();
    }
  }

  Future<void> _loadAudio() async {
    final recordings = await widget.repository.recordings.forEntry(
      widget.entryId,
    );
    if (!mounted) return;
    setState(() => _hasAudio = recordings.isNotEmpty);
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
    services: AiServices.fromConfig(await widget.repository.aiConfig.read()),
  );

  /// 只保留用户需要知道的状态；没有任务时不占一行说明。
  String? _jobDetail(AiJob? job) => switch (job?.status) {
    'not_configured' => '未配置模型',
    'running' => '处理中',
    'failed' => '失败',
    _ => null,
  };

  /// 失败时把服务返回的原因留在按钮下方，避免只看到一个红色“失败”。
  Widget? _failureNote(AiJob? job) {
    if (job?.status != 'failed') return null;
    final raw = job!.error?.trim();
    if (raw == null || raw.isEmpty) return null;
    // 异常类型名对用户没有意义，只留原因。
    final message = raw.replaceFirst(RegExp(r'^\w*Exception:\s*'), '');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        message,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
      ),
    );
  }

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
        final hasAiText =
            state != null &&
            (state.originalText != null ||
                (state.correctedText?.trim().isNotEmpty ?? false) ||
                (state.pendingPolish?.trim().isNotEmpty ?? false) ||
                (state.confirmedPolish?.trim().isNotEmpty ?? false) ||
                state.jobs.isNotEmpty);
        // 没有原音、也没有 AI 产物时，这一块没有可做的事，不占版面。
        if (!hasAudio && !hasAiText) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: TianlaiSurface(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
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
                      child: Text(
                        '原音与转写',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (_busy)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                if (!config.minimaxConfigured || !config.deepseekConfigured)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _openAiConfig,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: context.tianlai.muted,
                      ),
                      icon: const Icon(Icons.cloud_off_outlined, size: 16),
                      label: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${_missingModels(config)} · '),
                            TextSpan(
                              text: '去设置',
                              style: TextStyle(
                                color: context.tianlai.accentText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (!widget.allowAi) ...[
                  const SizedBox(height: 12),
                  _notice(
                    context,
                    icon: Icons.visibility_off_outlined,
                    text: '已排除 AI 参考',
                  ),
                ] else ...[
                  const SizedBox(height: 16),
                  ..._timeline(
                    context,
                    config: config,
                    hasAudio: hasAudio,
                    original: state?.originalText,
                    corrected: state?.correctedText,
                    pending: state?.pendingPolish,
                    confirmed: state?.confirmedPolish,
                    transcription: latestTranscription,
                    polish: latestPolish,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );

  String _missingModels(AiProviderConfig config) =>
      '${[if (!config.minimaxConfigured) 'MiniMax', if (!config.deepseekConfigured) 'DeepSeek'].join('、')} 未配置';

  void _openAiConfig() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => AiConfigScreen(repository: widget.repository),
    ),
  );

  List<Widget> _timeline(
    BuildContext context, {
    required AiProviderConfig config,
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
    // 还没有任何可处理的文字、模型也未配置时，只保留卡片标题和配置入口，
    // 不画一个按不动的转写按钮。
    if (!originalReady &&
        !correctedReady &&
        !pendingReady &&
        !confirmedReady &&
        !config.minimaxConfigured) {
      return const [];
    }
    final showTranscription = hasAudio || originalReady;
    final showCorrection = originalReady;
    final showPolish = pendingReady || correctedReady || originalReady;
    final showConfirmed = confirmedReady;
    final total = [
      showTranscription,
      showCorrection,
      showPolish,
      showConfirmed,
    ].where((show) => show).length;
    var visited = 0;
    bool last() => ++visited == total;
    return [
      if (showTranscription)
        _TimelineStage(
          title: '转写原文',
          detail: _jobDetail(transcription),
          state: originalReady ? _StageState.done : _StageState.current,
          last: last(),
          child: originalReady
              ? _sentenceLines(
                  context,
                  original.isEmpty ? '没有识别出文字。' : original,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy || !config.minimaxConfigured
                          ? null
                          : () => _run(() async {
                              await (await _coordinator()).requestTranscription(
                                widget.entryId,
                              );
                            }),
                      icon: const Icon(Icons.graphic_eq_rounded, size: 18),
                      label: const Text('转写原音'),
                    ),
                    ?_failureNote(transcription),
                  ],
                ),
        ),
      if (showCorrection)
        _TimelineStage(
          title: '我的修正',
          detail: correctedReady ? '已保存' : null,
          state: correctedReady ? _StageState.done : _StageState.current,
          last: last(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _corrected,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(labelText: '修正文字'),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          await AiCoordinator(
                            widget.repository,
                          ).saveCorrection(widget.entryId, _corrected.text);
                        }),
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: const Text('保存修正'),
                ),
              ),
            ],
          ),
        ),
      if (showPolish)
        _TimelineStage(
          title: '待确认润色',
          detail: pendingReady ? '等你确认' : _jobDetail(polish),
          state: pendingReady || !confirmedReady
              ? _StageState.current
              : _StageState.done,
          last: last(),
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
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy || !config.deepseekConfigured
                          ? null
                          : () => _run(() async {
                              await (await _coordinator()).requestPolish(
                                widget.entryId,
                              );
                            }),
                      icon: const Icon(Icons.auto_awesome, size: 17),
                      label: const Text('请求润色'),
                    ),
                    ?_failureNote(polish),
                  ],
                ),
        ),
      if (showConfirmed)
        _TimelineStage(
          title: '已确认润色版',
          detail: '已入库',
          state: _StageState.done,
          last: true,
          child: _sentenceLines(context, confirmed),
        ),
    ];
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
}

enum _StageState { done, current }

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
                      color: tokens.surfaceSunken,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active
                            ? tokens.accent.withValues(alpha: .22)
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
      if (snapshot.hasError) return const Text('暂时读不到附件，请重新打开这条手札。');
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
                errorBuilder: (_, _, _) => const Text('暂时无法显示这张照片。'),
              ),
            ),
          )
        : null;
    return InkWell(
      onTap: () async {
        try {
          await AttachmentDevice.open(attachment);
        } catch (_) {
          if (context.mounted) showFailure(context, '暂时打不开这个附件，请稍后重试。');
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
        content: const Text('会另存为新的修订，旧版本仍保留。'),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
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
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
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
