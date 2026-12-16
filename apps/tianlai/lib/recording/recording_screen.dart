import 'dart:convert';

import 'package:flutter/material.dart';

import '../ai/ai_services.dart';

import '../media/original_audio_player.dart';
import '../media/recording_store.dart';
import '../records/record.dart';
import '../records/record_editor.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/user_failure.dart';
import 'recording_controller.dart';

Future<RecordEntry?> openRecording(
  BuildContext context,
  RecordRepository repository, {
  SongSnapshot? song,
  RecordEntry? parent,
  String? albumPhotoId,
  RecordingDraft? recovered,
}) async {
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  if (recovered != null) {
    // 录音保留的是开始时的内容。用它直接保存会一并清掉后来补写的同一份草稿。
    final initial = recovered.record;
    final RecordDraft? edited;
    try {
      edited = await repository.readDraft(initial.scope);
    } catch (_) {
      if (context.mounted) showFailure(context, '暂时读不到这份手札草稿，请稍后重试。');
      return null;
    }
    if (!context.mounted) return null;
    if (edited != null) {
      if (edited.id != initial.id ||
          edited.entryId != initial.entryId ||
          edited.targetId != initial.targetId ||
          edited.kind != initial.kind ||
          edited.recordingIds.length != 1 ||
          edited.recordingIds.single != recovered.id) {
        showFailure(context, '录音和手札草稿不匹配，请到草稿箱核对。');
        return null;
      }
      return openRecordEditor(context, repository, recoveredDraft: edited);
    }
  }
  return Navigator.of(context).push<RecordEntry>(
    MaterialPageRoute(
      builder: (_) => recovered == null
          ? RecordingScreen(
              repository: repository,
              parent: parent,
              song: song,
              albumPhotoId: albumPhotoId ?? parent?.albumPhotoId,
            )
          : RecordingDraftReview(repository: repository, draft: recovered),
    ),
  );
}

class _DraftTextState {
  const _DraftTextState({
    this.original,
    this.pending,
    this.transcriptionStatus,
    this.polishStatus,
  });

  final String? original;
  final String? pending;
  final String? transcriptionStatus;
  final String? polishStatus;
}

class RecordingDraftReview extends StatefulWidget {
  const RecordingDraftReview({
    super.key,
    required this.repository,
    required this.draft,
  });

  final RecordRepository repository;
  final RecordingDraft draft;

  @override
  State<RecordingDraftReview> createState() => _RecordingDraftReviewState();
}

class _RecordingDraftReviewState extends State<RecordingDraftReview> {
  late final RecordingDraft _draft;
  late Future<_DraftTextState> _text;
  late Future<AiProviderConfig> _config;
  bool _saving = false;
  Object? _saveError;

  String get _entryId => _draft.record.entryId;

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
    _text = _loadText();
    _config = widget.repository.aiConfig.read();
    widget.repository.addListener(_reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _text = _loadText();
      _config = widget.repository.aiConfig.read();
    });
  }

  Future<_DraftTextState> _loadText() async {
    final rows = await widget.repository.database.query(
      'recording_drafts',
      columns: ['record_json'],
      where: 'id = ?',
      whereArgs: [_draft.id],
    );
    final raw = rows.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(rows.single['record_json'] as String)
              as Map<String, dynamic>;
    String? value(String key) => _textOrNull(raw[key] as String?);
    var result = _DraftTextState(
      original: value('originalText') ?? value('transcription'),
      pending: value('pendingPolish'),
      transcriptionStatus: raw['transcriptionStatus'] as String?,
      polishStatus: raw['polishStatus'] as String?,
    );
    if (result.original == null && result.pending == null) {
      final state = await widget.repository.ai.get(_entryId);
      final transcription = state?.jobs
          .where((job) => job.kind == 'transcription')
          .firstOrNull;
      final polish = state?.jobs
          .where((job) => job.kind == 'polish')
          .firstOrNull;
      if (state != null) {
        result = _DraftTextState(
          original:
              _textOrNull(state.originalText) ??
              _textOrNull(_draft.record.body),
          pending: _textOrNull(state.pendingPolish),
          transcriptionStatus: transcription?.status,
          polishStatus: polish?.status,
        );
      }
    }
    return result.original == null && result.pending == null
        ? _DraftTextState(
            original: _textOrNull(_draft.record.body),
            transcriptionStatus: result.transcriptionStatus,
            polishStatus: result.polishStatus,
          )
        : result;
  }

  String? _textOrNull(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  String? _jobMessage(String? status, String action) => switch (status) {
    'not_configured' => '这项服务还没开启，可以先保存原音。',
    'failed' => '这次没能完成$action，可以先保存原音。',
    'running' => '处理中',
    'waiting' => '等待处理',
    _ => null,
  };

  Future<void> _save(String body) async {
    if (_saving || _draft.segments.isEmpty) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final record = _draft.record.withContent(
        title: _draft.record.title,
        body: body.trim(),
        forXiaotong: _draft.record.forXiaotong,
        allowAi: _draft.record.allowAi,
        occurredAt: _draft.record.occurredAt,
      );
      await widget.repository.recordings.validateReady(record);
      final saved = await widget.repository.save(record);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (error) {
      if (mounted) setState(() => _saveError = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.daylight,
    appBar: AppBar(
      title: const Text('录音草稿与润色对照'),
      actions: [
        IconButton(
          tooltip: '返回并保留原音',
          onPressed: _saving ? null : () => Navigator.maybePop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    ),
    body: FutureBuilder<AiProviderConfig>(
      future: _config,
      builder: (context, configSnapshot) => FutureBuilder<_DraftTextState>(
        future: _text,
        builder: (context, textSnapshot) {
          final config = configSnapshot.data ?? const AiProviderConfig();
          final textState = textSnapshot.data;
          final revoked = !_draft.record.allowAi;
          final original = revoked ? null : textState?.original;
          final pending = revoked ? null : textState?.pending;
          final originalMessage = _jobMessage(
            revoked ? null : textState?.transcriptionStatus,
            '转写',
          );
          final polishMessage = _jobMessage(
            revoked ? null : textState?.polishStatus,
            '润色',
          );
          return SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    children: [
                      _draftHeader(context),
                      OriginalAudioPlayer(recording: _draft),
                      if (textSnapshot.hasError || configSnapshot.hasError)
                        TextButton(
                          onPressed: _reload,
                          child: const Text('暂时没能读全草稿信息，重新读取'),
                        ),
                      if (original == null && _draft.segments.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: _saving ? null : () => _save(''),
                            child: const Text('只保存原音'),
                          ),
                        ),
                      const SizedBox(height: 8),
                      _stage(
                        context,
                        title: '转写原文',
                        child: original == null
                            ? _statusText(
                                context,
                                originalMessage ?? '还没有可确认的原始转写。',
                                error:
                                    textState?.transcriptionStatus == 'failed',
                              )
                            : SelectableText(original),
                      ),
                      const SizedBox(height: 12),
                      _stage(
                        context,
                        title: 'AI 润色建议 · 待确认',
                        accent: pending != null,
                        child: pending == null
                            ? _statusText(
                                context,
                                polishMessage ??
                                    (config.deepseekConfigured ||
                                            config.minimaxConfigured
                                        ? '还没有待确认润色。'
                                        : '润色服务还没开启，文字没有发出。'),
                                error: textState?.polishStatus == 'failed',
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(pending),
                                  if (polishMessage != null) ...[
                                    const SizedBox(height: 10),
                                    _statusText(
                                      context,
                                      polishMessage,
                                      error:
                                          textState?.polishStatus == 'failed',
                                    ),
                                  ],
                                ],
                              ),
                      ),
                      if (revoked) ...[
                        const SizedBox(height: 12),
                        _statusText(
                          context,
                          'AI 参考权限已撤回，原有转写与润色不显示，也不会保存。原音仍保留在本机。',
                          icon: Icons.visibility_off_outlined,
                        ),
                      ],
                      if (_saveError != null) ...[
                        const SizedBox(height: 12),
                        _statusText(
                          context,
                          userFailureGuidance(_saveError!) ??
                              '还没确认保存成功，请回到手札核对后再试。',
                          error: true,
                        ),
                      ],
                    ],
                  ),
                ),
                _actions(
                  context,
                  original: original,
                  pending: pending,
                  revoked: revoked,
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _draftHeader(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        _draft.record.kind == DraftKind.append ? '卡片语音补充' : '新记录原音',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 4),
      Text(
        '${dateLabel(_draft.record.occurredAt, time: true)} · ${audioTime(_draft.durationMs)} · 原音已保存在本机',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      if (RecordingController.draftNotice(_draft) case final notice?) ...[
        const SizedBox(height: 8),
        _statusText(context, notice),
      ],
      const SizedBox(height: 16),
    ],
  );

  Widget _stage(
    BuildContext context, {
    required String title,
    required Widget child,
    bool accent = false,
  }) {
    return TianlaiGlassCard(
      padding: const EdgeInsets.all(16),
      color: accent ? context.tianlai.surfaceTint : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _statusText(
    BuildContext context,
    String text, {
    bool error = false,
    IconData? icon,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        icon ?? (error ? Icons.error_outline : Icons.info_outline),
        size: 18,
        color: error
            ? Theme.of(context).colorScheme.error
            : context.tianlai.muted,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );

  Widget _actions(
    BuildContext context, {
    required String? original,
    required String? pending,
    required bool revoked,
  }) {
    final canSaveOriginal = !_saving && !revoked && original != null;
    final canSavePending = canSaveOriginal && pending != null;
    return Material(
      color: context.tianlai.surfaceRaised,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: LayoutBuilder(
            builder: (context, box) {
              final stacked =
                  box.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(16) > 21;
              final originalButton = TextButton(
                onPressed: canSaveOriginal ? () => _save(original) : null,
                child: const Text('仅保存原文'),
              );
              final polishedButton = FilledButton(
                onPressed: canSavePending ? () => _save(pending) : null,
                child: const Text('采用润色并保存'),
              );
              return stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        originalButton,
                        const SizedBox(height: 8),
                        polishedButton,
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: originalButton),
                        const SizedBox(width: 12),
                        Expanded(child: polishedButton),
                      ],
                    );
            },
          ),
        ),
      ),
    );
  }
}

class RecordingScreen extends StatefulWidget {
  const RecordingScreen({
    super.key,
    required this.repository,
    this.parent,
    this.song,
    this.albumPhotoId,
    this.recovered,
    this.controller,
  });
  final RecordRepository repository;
  final RecordEntry? parent;
  final SongSnapshot? song;
  final String? albumPhotoId;
  final RecordingDraft? recovered;
  final RecordingController? controller;
  @override
  State<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends State<RecordingScreen> {
  late final _controller =
      widget.controller ??
      RecordingController(
        store: widget.repository.recordings,
        parent: widget.parent,
        song: widget.song,
        albumPhotoId: widget.albumPhotoId,
      );
  bool _initialized = false;
  bool _locked = false;
  bool _starting = false;
  bool _released = false;
  bool _leaving = false;
  bool _allowPop = false;
  int? _pointer;
  double _startY = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _locked = widget.recovered != null;
    _controller.addListener(_updated);
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize(recovered: widget.recovered);
      if (mounted) setState(() => _initialized = true);
    } catch (_) {
      if (mounted) setState(() => _error = '暂时无法准备录音，请检查麦克风权限后重试。');
    }
  }

  void _updated() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_updated);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _error = null);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _controller.stopUnconfirmed
              ? null
              : userFailureGuidance(error) ?? '暂时没能完成，请检查录音状态后再试。';
        });
      }
    }
  }

  Future<void> _start({bool locked = false}) async {
    if (_starting || _controller.state != 'idle') return;
    setState(() {
      _starting = true;
      _released = false;
      _locked = locked;
    });
    await _run(() async {
      await OriginalAudioPlayer.stopActive();
      await _controller.start();
      if (_released && !_locked && _controller.active) {
        await _controller.change('stop');
      }
    });
    if (mounted) setState(() => _starting = false);
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null || _controller.state != 'idle' || !_initialized) {
      return;
    }
    _pointer = event.pointer;
    _startY = event.position.dy;
    _start();
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer == _pointer &&
        _startY - event.position.dy >= 76 &&
        !_locked) {
      setState(() => _locked = true);
    }
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _released = true;
    if (!_locked && !_starting && _controller.active) {
      _run(() => _controller.change('stop'));
    }
  }

  Future<void> _back() async {
    if (_leaving || _starting || _controller.busy) return;
    var leave = true;
    if (_controller.active) {
      leave =
          await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('结束录音并返回？'),
              content: const Text('已经录好的部分会保留在手机的原音草稿里。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('留在录音页'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('结束并保留'),
                ),
              ],
            ),
          ) ??
          false;
    }
    if (!leave || !mounted) return;
    setState(() => _leaving = true);
    await _run(() async {
      await _controller.leave();
      if (mounted) {
        setState(() => _allowPop = true);
        Navigator.pop(context);
      }
    });
    if (mounted) setState(() => _leaving = false);
  }

  Future<void> _cancel() async {
    final wasRecording = _controller.state == 'recording';
    await _run(() async {
      if (wasRecording) await _controller.change('pause');
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('取消这次录音？'),
          content: const Text('不会生成手札，已录下的声音仍保留在手机上，不会随备份导出。'),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: context.tianlai.muted,
              ),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('返回录音'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认取消'),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        _locked = true;
        if (wasRecording && _controller.state == 'paused') {
          await _controller.change('resume');
        }
        return;
      }
      await _controller.leave();
      if (_controller.draft != null) {
        await widget.repository.recordings.setStatus(
          _controller.draft!.id,
          'discarded',
        );
      }
      if (mounted) {
        setState(() => _allowPop = true);
        Navigator.pop(context);
      }
    });
  }

  Future<void> _confirm() async {
    final draft = _controller.draft;
    if (draft == null || !_controller.hasOriginal || _controller.active) return;
    await OriginalAudioPlayer.stopActive();
    final recovered =
        await widget.repository.readDraft(draft.record.scope) ?? draft.record;
    if (!mounted) return;
    final saved = await openRecordEditor(
      context,
      widget.repository,
      recoveredDraft: recovered,
    );
    if (saved != null && mounted) {
      setState(() => _allowPop = true);
      Navigator.pop(context, saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final active = controller.active;
    final busy = controller.busy || _starting || _leaving || !_initialized;
    final target = controller.draft?.record;
    final parentId = target?.targetId ?? widget.parent?.id;
    final savedSong = target?.song ?? widget.parent?.song ?? widget.song;
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _back();
      },
      child: TianlaiSpaceScaffold(
        space: TianlaiVisualSpace.daylight,
        appBar: AppBar(
          title: const Text('留下一段原音'),
          leading: IconButton(
            onPressed: busy ? null : _back,
            tooltip: '返回并保留原音',
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: Builder(
          builder: (context) => SafeArea(
            child: Listener(
              onPointerMove: _move,
              onPointerUp: _up,
              onPointerCancel: _up,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                children: [
                  if (parentId != null) ...[
                    Text(
                      '继续补充到',
                      style: TextStyle(
                        color: context.tianlai.muted,
                        fontWeight: TianlaiType.emphasis,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.parent?.displayTitle ?? '这条记录',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 24),
                  ] else
                    const SizedBox(height: 8),
                  if (savedSong != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Row(
                        children: [
                          Icon(
                            Icons.music_note_outlined,
                            size: 16,
                            color: context.tianlai.muted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              savedSong.label,
                              style: TextStyle(color: context.tianlai.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Center(
                    child: Text(
                      audioTime(controller.durationMs),
                      key: const Key('recording-timer'),
                      style: numerals(
                        Theme.of(context).textTheme.displaySmall!,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(switch (controller.state) {
                      'stopping' => '正在确认麦克风停止 · 音乐保持暂停',
                      'idle' => '准备好时，按住下方按钮',
                      'starting' => '正在启动麦克风…',
                      'recording' =>
                        _locked ? '已锁定 · 松手后继续录音' : '正在录音 · 松手结束，上滑锁定',
                      'paused' => '已暂停 · 麦克风已释放',
                      'ready' => '原音已保存在手机上 · 等待确认',
                      'interrupted' => '录音已中断 · 可回听已找回的原音',
                      _ => '录音未完成 · 请查看下方原因',
                    }, key: const Key('recording-state')),
                  ),
                  const SizedBox(height: 20),
                  LinearProgressIndicator(
                    value: active ? controller.level.clamp(0, 1) : 0,
                    color: context.tianlai.brandCyan,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(3),
                    semanticsLabel: '实时音量',
                  ),
                  const SizedBox(height: 32),
                  if (!_initialized && _error != null)
                    TextButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _initialize();
                      },
                      child: const Text('重新准备录音'),
                    )
                  else if (!controller.permissionGranted &&
                      controller.state == 'idle')
                    FilledButton.icon(
                      key: const Key('microphone-permission'),
                      onPressed: busy
                          ? null
                          : () => _run(controller.requestPermission),
                      icon: const Icon(Icons.mic_none),
                      label: const Text('允许麦克风'),
                    )
                  else if (controller.state == 'idle') ...[
                    Listener(
                      onPointerDown: busy ? null : _down,
                      onPointerMove: _move,
                      onPointerUp: _up,
                      onPointerCancel: _up,
                      child: Semantics(
                        button: true,
                        label: '按住说话，松手结束，上滑锁定',
                        child: Container(
                          key: const Key('hold-record'),
                          height: 88,
                          decoration: BoxDecoration(
                            color: busy
                                ? context.tianlai.accent.withValues(alpha: .4)
                                : context.tianlai.accent,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.mic, color: context.tianlai.onAccent),
                              const SizedBox(width: 10),
                              Text(
                                '按住说话',
                                style: TextStyle(
                                  color: context.tianlai.onAccent,
                                  fontSize: 18,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: busy ? null : () => _start(locked: true),
                      child: const Text('也可以点按开始并锁定'),
                    ),
                  ] else if (active) ...[
                    if (!controller.stopUnconfirmed &&
                        (_locked || controller.state == 'paused'))
                      TextButton.icon(
                        key: const Key('pause-recording'),
                        onPressed: busy
                            ? null
                            : () => _run(
                                () => controller.change(
                                  controller.state == 'paused'
                                      ? 'resume'
                                      : 'pause',
                                ),
                              ),
                        icon: Icon(
                          controller.state == 'paused'
                              ? Icons.mic
                              : Icons.pause,
                        ),
                        label: Text(
                          controller.state == 'paused' ? '继续录音' : '暂停录音',
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('finish-recording'),
                      onPressed: busy
                          ? null
                          : () => _run(() => controller.change('stop')),
                      icon: const Icon(Icons.stop_rounded),
                      label: Text(
                        controller.stopUnconfirmed ? '确认结束并保留原音' : '结束并保留原音',
                      ),
                    ),
                  ],
                  if (!active && controller.hasOriginal) ...[
                    OriginalAudioPlayer(recording: controller.draft!),
                    FilledButton.icon(
                      key: const Key('confirm-recording'),
                      onPressed: busy ? null : _confirm,
                      icon: const Icon(Icons.check),
                      label: Text(parentId == null ? '确认用于新记录' : '确认追加到这条卡片'),
                    ),
                  ],
                  if (_error != null || controller.message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Text(
                        _error ?? controller.message!,
                        key: const Key('recording-error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (controller.state != 'idle')
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: TextButton(
                        key: const Key('cancel-recording'),
                        onPressed: busy ? null : _cancel,
                        child: Text(
                          '取消这次录音',
                          style: TextStyle(color: context.tianlai.accentText),
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  Text(
                    '原音按片段保存在本机，没有预设讲述时长。录音时音乐会暂停；系统打断后不会自动继续录音。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openRecordingDrafts(
  BuildContext context,
  RecordRepository repository,
) async {
  try {
    final native = await AndroidRecordingDevice().status();
    await repository.recordings.recover(
      activeId: ['starting', 'recording', 'paused'].contains(native['state'])
          ? native['id'] as String?
          : null,
    );
    final drafts = await repository.recordings.pending();
    if (!context.mounted) return;
    final chosen = await showModalBottomSheet<RecordingDraft>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  '本机原音草稿',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (drafts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('还没有未确认的原音草稿。'),
                ),
              Expanded(
                child: ListView(
                  children: [
                    for (final draft in drafts)
                      ListTile(
                        leading: const Icon(Icons.mic_none),
                        title: Text(
                          draft.record.kind == DraftKind.append
                              ? '卡片语音补充'
                              : '新记录原音',
                        ),
                        subtitle: Text(
                          '${dateLabel(draft.record.occurredAt, time: true)} · ${audioTime(draft.durationMs)}\n${RecordingController.draftNotice(draft) ?? (draft.status == 'ready'
                                  ? '原音已保存在手机上，等待确认'
                                  : draft.status == 'failed'
                                  ? '录音未开始，可查看原因'
                                  : '进行中或已中断，请打开检查')}',
                        ),
                        isThreeLine: true,
                        onTap: () => Navigator.pop(context, draft),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && context.mounted) {
      await openRecording(context, repository, recovered: chosen);
    }
  } catch (error) {
    if (context.mounted) showFailure(context, error);
  }
}
