import 'package:flutter/material.dart';

import '../media/original_audio_player.dart';
import '../media/recording_store.dart';
import '../records/record.dart';
import '../records/record_editor.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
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
  return Navigator.of(context).push<RecordEntry>(
    MaterialPageRoute(
      builder: (_) => RecordingScreen(
        repository: repository,
        parent: parent,
        song: song,
        albumPhotoId: albumPhotoId ?? parent?.albumPhotoId,
        recovered: recovered,
      ),
    ),
  );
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
    } catch (error) {
      if (mounted) setState(() => _error = '录音准备失败：$error');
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
      if (mounted) setState(() => _error = '$error');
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
              content: const Text('已落盘的原音会留在本机草稿。'),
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
          content: const Text('不会生成记录；已落盘文件仍留在本机。'),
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
      child: Scaffold(
        appBar: AppBar(
          title: const Text('留下一段原音'),
          leading: IconButton(
            onPressed: busy ? null : _back,
            tooltip: '返回并保留原音',
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: SafeArea(
          child: Listener(
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
              children: [
                if (parentId != null) ...[
                  Text(
                    '继续补充到',
                    style: TextStyle(
                      color: context.tianlai.muted,
                      fontWeight: FontWeight.w600,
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
                            savedSong.artist.isEmpty
                                ? savedSong.title
                                : '${savedSong.title} · ${savedSong.artist}',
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
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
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
                    'ready' => '原音已落盘 · 等待确认保存记录',
                    'interrupted' => '录音已中断 · 可回听已找回的原音',
                    _ => '录音未完成 · 请查看下方原因',
                  }, key: const Key('recording-state')),
                ),
                const SizedBox(height: 20),
                LinearProgressIndicator(
                  value: active ? controller.level.clamp(0, 1) : 0,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  semanticsLabel: '实时音量',
                ),
                const SizedBox(height: 32),
                if (!controller.permissionGranted && controller.state == 'idle')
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
                    OutlinedButton.icon(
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
                        controller.state == 'paused' ? Icons.mic : Icons.pause,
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
                          '${dateLabel(draft.record.occurredAt, time: true)} · ${audioTime(draft.durationMs)}\n${draft.message ?? (draft.status == 'ready'
                                  ? '原音已落盘，等待确认'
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
