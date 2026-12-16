import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tianlai_music/tianlai_music.dart';

import '../media/original_audio_player.dart';
import '../companion/memory_screen.dart';
import '../media/audio_stop_recovery.dart';
import '../media/original_audio_device.dart';
import '../media/recording_store.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'voice_service.dart';
import 'voice_store.dart';

/// 声音管理：真实原音收藏之外，管理可用的合成音色与默认回复音色。
/// 原音在本机回听；合成朗读仅开放供应商预置音色。
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key, required this.repository, this.service});
  final RecordRepository repository;
  final VoiceService? service;

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceData {
  const _VoiceData(this.sources, this.selection);
  final List<VoiceSource> sources;
  final String selection;
}

/// 试听对话框的结果：要说的文字、合成参数与该音色的发音习惯。
class _TrialRequest {
  const _TrialRequest(this.text, this.tuning, this.pronunciation);
  final String text;
  final VoiceTuning tuning;
  final Map<String, String> pronunciation;
}

class _VoiceScreenState extends State<VoiceScreen> {
  static const _sampleText = '今天也想和你说说话。';
  late Future<_VoiceData> _data;
  String? _busySelection;
  bool _choosing = false;
  String? _playing;
  String? _playError;
  AndroidOriginalAudioDevice? _device;
  StreamSubscription<OriginalAudioStatus>? _subscription;
  MusicRecordingPause? _music;
  Future<void>? _stopOperation;
  bool _stopUnconfirmed = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    unawaited(_stopPlayback());
    super.dispose();
  }

  void _reload() {
    _data = _load();
    if (mounted) setState(() {});
  }

  Future<_VoiceData> _load() async {
    final stored = await widget.repository.voices.defaultSelection();
    return _VoiceData(
      await widget.repository.voices.sources(),
      standardVoices.any((v) => v.selection == stored)
          ? stored!
          : standardVoices.first.selection,
    );
  }

  String _displayName(String selection) =>
      standardVoices.firstWhere((v) => v.selection == selection).name;
  Future<VoiceService> _service() async {
    if (widget.service case final VoiceService service) return service;
    final config = await widget.repository.aiConfig.read();
    return VoiceService(
      apiKey: config.minimaxApiKey,
      baseUrl: config.minimaxBaseUrl,
      model: config.minimaxTtsModel,
    );
  }

  Future<void> _setDefault(String selection) async {
    try {
      await widget.repository.voices.setDefaultSelection(selection);
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已设为默认回复音色。')));
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<_TrialRequest?> _askTrialText(
    String name,
    VoiceTuning tuning,
    String selection,
    Map<String, String> pronunciation,
  ) async {
    final controller = TextEditingController(text: _sampleText);
    var speed = tuning.speed;
    var pitch = tuning.pitch;
    var rules = Map<String, String>.from(pronunciation);
    final dialog = DialogRoute<_TrialRequest>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text('试听「$name」'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('voice-trial-text'),
                  controller: controller,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 200,
                  decoration: const InputDecoration(hintText: '要说的话'),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final sample in const [
                      '今天也想和你说说话。',
                      '我很好，别担心。',
                      '晚安。',
                    ])
                      ActionChip(
                        label: Text(sample),
                        onPressed: () => controller.text = sample,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const SizedBox(width: 48, child: Text('语速')),
                    Expanded(
                      child: Slider(
                        key: const Key('voice-trial-speed'),
                        value: speed,
                        min: 0.8,
                        max: 1.2,
                        divisions: 8,
                        label: speed.toStringAsFixed(2),
                        onChanged: (value) => setLocal(() => speed = value),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        speed.toStringAsFixed(2),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const SizedBox(width: 48, child: Text('音调')),
                    Expanded(
                      child: Slider(
                        key: const Key('voice-trial-pitch'),
                        value: pitch.toDouble(),
                        min: -6,
                        max: 6,
                        divisions: 12,
                        label: pitch > 0 ? '+$pitch' : '$pitch',
                        onChanged: (value) =>
                            setLocal(() => pitch = value.round()),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        pitch > 0 ? '+$pitch' : '$pitch',
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('voice-trial-reset'),
                    onPressed: () => setLocal(() {
                      speed = 1;
                      pitch = 0;
                    }),
                    child: const Text('重置'),
                  ),
                ),
                Row(
                  children: [
                    const SizedBox(width: 48, child: Text('发音')),
                    const Expanded(
                      child: Text('按这个孩子的习惯读音', style: TextStyle(fontSize: 13)),
                    ),
                    TextButton(
                      key: const Key('voice-pronunciation'),
                      onPressed: () async {
                        final edited = await _editPronunciation(rules);
                        if (edited != null) {
                          setLocal(() => rules = edited);
                        }
                      },
                      child: Text(rules.isEmpty ? '设置' : '${rules.length} 条'),
                    ),
                  ],
                ),
                Text(
                  '试听会把文字和发音设置发给 MiniMax，可能按用量收费。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            DialogCancelButton(onPressed: () => Navigator.pop(context)),
            ValueListenableBuilder(
              valueListenable: controller,
              builder: (context, value, _) => FilledButton(
                onPressed: value.text.trim().isEmpty
                    ? null
                    : () {
                        final text = controller.text.trim();
                        if (text.isEmpty) return;
                        Navigator.pop(
                          context,
                          _TrialRequest(
                            text,
                            VoiceTuning(speed: speed, pitch: pitch),
                            Map<String, String>.from(rules),
                          ),
                        );
                      },
                child: const Text('试听'),
              ),
            ),
          ],
        ),
      ),
    );
    final result = await Navigator.of(context).push(dialog);
    await dialog.completed;
    controller.dispose();
    return result;
  }

  /// 编辑该音色的发音习惯。左列是原文，右列是带声调数字的拼音；
  /// 合成时交给供应商的发音词典，界面和记录里的文字保持正确写法。
  Future<Map<String, String>?> _editPronunciation(
    Map<String, String> initial,
  ) async {
    final original = TextEditingController();
    final pinyin = TextEditingController();
    var rules = Map<String, String>.from(initial);
    final dialog = DialogRoute<Map<String, String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          void add() {
            final word = original.text.trim();
            final phones = pinyin.text.trim();
            if (word.isEmpty || phones.isEmpty) return;
            setLocal(() {
              rules[word] = phones;
              original.clear();
              pinyin.clear();
            });
          }

          return AlertDialog(
            title: const Text('发音习惯'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '例如「今天」读成「今千」，就填 今天 / jin1 qian1。'
                    '只影响朗读，记录和界面里的文字仍是原文。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  for (final entry in rules.entries)
                    ListTile(
                      key: Key('voice-pronunciation-${entry.key}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${entry.key} → ${entry.value}'),
                      trailing: IconButton(
                        key: Key('voice-pronunciation-remove-${entry.key}'),
                        tooltip: '移除发音',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () =>
                            setLocal(() => rules.remove(entry.key)),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('voice-pronunciation-original'),
                          controller: original,
                          decoration: const InputDecoration(
                            labelText: '原文',
                            hintText: '今天',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const Key('voice-pronunciation-pinyin'),
                          controller: pinyin,
                          decoration: const InputDecoration(
                            labelText: '拼音',
                            hintText: 'jin1 qian1',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ActionChip(
                        key: const Key('voice-pronunciation-example'),
                        label: const Text('示例：今天 → jin1 qian1'),
                        onPressed: () =>
                            setLocal(() => rules['今天'] = 'jin1 qian1'),
                      ),
                      ListenableBuilder(
                        listenable: Listenable.merge([original, pinyin]),
                        builder: (context, _) => TextButton(
                          key: const Key('voice-pronunciation-add'),
                          onPressed:
                              original.text.trim().isEmpty ||
                                  pinyin.text.trim().isEmpty
                              ? null
                              : add,
                          child: const Text('添加'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              DialogCancelButton(onPressed: () => Navigator.pop(context)),
              FilledButton(
                key: const Key('voice-pronunciation-save'),
                onPressed: () =>
                    Navigator.pop(context, Map<String, String>.from(rules)),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    // The exiting route still rebuilds its focused text fields during the reverse transition.
    final result = await Navigator.of(context).push(dialog);
    await dialog.completed;
    original.dispose();
    pinyin.dispose();
    return result;
  }

  Future<void> _preview(String selection) async {
    if (_choosing || _busySelection != null) return;
    if (AudioStopRecovery.pending.value != null) {
      if (!_stopUnconfirmed) {
        setState(() => _playError = '请先确认停止当前音频，再开始试听。');
      }
      return;
    }
    _choosing = true;
    try {
      final tuning = await widget.repository.voices.tuning(selection);
      final rules = await widget.repository.voices.pronunciation(selection);
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      final request = await _askTrialText(
        _displayName(selection),
        tuning,
        selection,
        rules,
      );
      if (request == null || !mounted) return;
      setState(() {
        _busySelection = selection;
        _playError = null;
      });
      await widget.repository.voices.setTuning(selection, request.tuning);
      await widget.repository.voices.setPronunciation(
        selection,
        request.pronunciation,
      );
      if (!mounted) return;
      final service = await _service();
      if (!service.configured) {
        throw const VoiceNotConfigured();
      }
      if (!mounted) return;
      final voiceId = selection.substring('standard:'.length);
      final bytes = await service.synthesize(
        text: request.text,
        voiceId: voiceId,
        speed: request.tuning.speed,
        pitch: request.tuning.pitch,
        pronunciation: request.pronunciation,
      );
      if (!mounted) return;
      final file = await widget.repository.voices.previewFile(selection);
      await file.writeAsBytes(bytes, flush: true);
      if (mounted) await _playFile(file, selection);
    } on VoiceNotConfigured {
      if (mounted) await _showVoiceError('请先在「对话与语音」里完成 MiniMax 设置，再来试听。');
    } on VoiceFailure catch (error) {
      if (mounted) await _showVoiceError(_synthesisFailureGuidance(error.code));
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      _choosing = false;
      if (mounted && _busySelection != null) {
        setState(() => _busySelection = null);
      }
    }
  }

  Future<void> _playFile(File file, String selection) async {
    await _stopPlayback();
    if (!mounted) return;
    if (AudioStopRecovery.pending.value != null) {
      if (!_stopUnconfirmed) {
        setState(() => _playError = '请先确认停止当前音频，再开始试听。');
      }
      return;
    }
    final device = AndroidOriginalAudioDevice();
    _device = device;
    _subscription = device.states.listen(
      (state) {
        if (!mounted || !identical(device, _device)) return;
        if (state.state == 'error') {
          unawaited(_previewInterrupted());
        } else if (!state.playing &&
            (state.state == 'completed' || state.state == 'paused')) {
          unawaited(_stopPlayback());
        }
      },
      onError: (Object _) {
        if (mounted && identical(device, _device)) {
          unawaited(_previewInterrupted());
        }
      },
    );
    try {
      final music = await pauseMusicForRecording();
      if (!mounted ||
          !identical(device, _device) ||
          _stopOperation != null ||
          _stopUnconfirmed) {
        await music.release();
        return;
      }
      _music = music;
      await device.load([file.path]);
      if (!mounted ||
          !identical(device, _device) ||
          _stopOperation != null ||
          _stopUnconfirmed) {
        return;
      }
      await device.play();
      if (mounted &&
          identical(device, _device) &&
          _stopOperation == null &&
          !_stopUnconfirmed) {
        setState(() => _playing = selection);
      }
    } catch (_) {
      if (mounted && identical(device, _device) && _stopOperation == null) {
        await _previewInterrupted();
      }
    }
  }

  Future<void> _previewInterrupted() async {
    setState(() => _playError = '试听暂时播不了。请再试一次。');
    await _stopPlayback();
  }

  Future<void> _stopPlayback() => _stopOperation ??= _disposePreview()
      .whenComplete(() => _stopOperation = null);

  Future<void> _disposePreview() async {
    final device = _device;
    final subscription = _subscription;
    final music = _music;
    _subscription = null;
    await subscription?.cancel();
    try {
      await device?.dispose();
    } catch (_) {
      _stopUnconfirmed = true;
      final guidance = music == null
          ? '试听可能还在播放。请确认停止。'
          : '试听可能还在播放，音乐会保持暂停。请确认停止。';
      _playError = guidance;
      AudioStopRecovery.block(this, guidance, _stopPlayback);
      if (mounted) setState(() {});
      return;
    }
    _device = null;
    _music = null;
    _playing = null;
    final wasUnconfirmed = _stopUnconfirmed;
    if (wasUnconfirmed) _playError = null;
    _stopUnconfirmed = false;
    AudioStopRecovery.clear(this);
    try {
      await music?.release(resumeIfUnchanged: !wasUnconfirmed);
    } catch (_) {
      _playError = '试听已停止。如果音乐没有接着播放，请到播放器继续。';
    }
    if (mounted) setState(() {});
  }

  String _synthesisFailureGuidance(int? code) => switch (code) {
    2061 || 1004 || 1002 => describeVoiceCode(code, null),
    1008 => 'MiniMax 账户余额不足。补充余额后可以再试。',
    1000 => '等候时间太长，声音没有生成。请稍后再试。',
    _ => '这次没能生成声音。请稍后再试。',
  };

  Future<void> _showVoiceError(String message) {
    setState(() => _busySelection = null);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('没能生成声音'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: tianlaiDetailBar(context, '声音管理'),
    body: FutureBuilder<_VoiceData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _reload);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return _view(context, snapshot.data!);
      },
    ),
  );

  Widget _view(BuildContext context, _VoiceData data) {
    final theme = Theme.of(context);
    final tokens = context.tianlai;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        TianlaiToolGroup(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('真实原音与 AI 朗读', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    '合成音色只用于本人私人陪伴。生成的声音在列表和导出中标注「AI 合成」，不会冒充真实发言；播放时音乐暂停。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: tokens.muted,
                      height: 1.62,
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              title: const Text('陪伴记忆'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => MemoryScreen(repository: widget.repository),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text('真实原音', style: theme.textTheme.titleLarge),
        if (data.sources.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('还没有已保存的原音'),
          ),
        if (data.sources.isNotEmpty)
          TianlaiToolGroup(
            children: [
              for (final source in data.sources)
                ExpansionTile(
                  key: ValueKey(source.entryId),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(source.title.isEmpty ? '一段原音' : source.title),
                  subtitle: Text(
                    '${dateLabel(source.occurredAt, time: true)} · ${audioTime(source.durationMs)}',
                  ),
                  children: [
                    _SavedOriginals(
                      store: widget.repository.recordings,
                      entryId: source.entryId,
                    ),
                  ],
                ),
            ],
          ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(child: Text('默认回复音色', style: theme.textTheme.titleLarge)),
            if (_busySelection != null)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TianlaiToolGroup(
          children: [
            for (final voice in standardVoices)
              _voiceTile(
                context,
                data: data,
                selection: voice.selection,
                name: voice.name,
                detail: '${voice.description} · MiniMax 标准音色',
                ready: true,
              ),
          ],
        ),
        if (_playError != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              _playError!,
              key: const Key('voice-play-error'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 24),
        Text(
          '供应商音色不是永久资产：换套餐、欠费或供应商调整后可能失效。'
          '删除音色不会删除真实原音；已生成的声音需要单独删除。',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _voiceTile(
    BuildContext context, {
    required _VoiceData data,
    required String selection,
    required String name,
    required String detail,
    required bool ready,
  }) {
    final selected = data.selection == selection;
    final busy = _busySelection == selection;
    final playing = _playing == selection;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          Icon(
            Icons.graphic_eq,
            size: 20,
            color: ready
                ? (selected ? context.tianlai.accentText : context.tianlai.ink)
                : context.tianlai.muted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(name, style: Theme.of(context).textTheme.titleMedium),
                    if (selected) ...[
                      Text(
                        '默认',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: context.tianlai.accentText,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  busy
                      ? '正在合成试听…'
                      : playing
                      ? (_stopUnconfirmed ? '请确认停止试听' : '正在播放 · AI 合成')
                      : detail,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
                ),
              ],
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              key: Key('voice-preview-$selection'),
              tooltip: playing
                  ? (_stopUnconfirmed ? '确认停止试听' : '停止试听')
                  : ready
                  ? '试听合成声音'
                  : '音色不可用',
              onPressed: playing
                  ? _stopPlayback
                  : ready && _busySelection == null
                  ? () => _preview(selection)
                  : null,
              icon: Icon(playing ? Icons.stop_rounded : Icons.play_arrow),
            ),
          IconButton(
            key: Key('voice-default-$selection'),
            tooltip: selected ? '当前默认音色' : '设为默认音色',
            onPressed: selected ? null : () => _setDefault(selection),
            icon: Icon(
              selected ? Icons.check_circle : Icons.radio_button_unchecked,
              color: selected ? context.tianlai.accentText : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedOriginals extends StatefulWidget {
  const _SavedOriginals({required this.store, required this.entryId});

  final RecordingStore store;
  final String entryId;

  @override
  State<_SavedOriginals> createState() => _SavedOriginalsState();
}

class _SavedOriginalsState extends State<_SavedOriginals> {
  late Future<List<RecordingDraft?>> _recordings = _read();

  Future<List<RecordingDraft?>> _read() async {
    final store = widget.store;
    final items = await store.forEntry(widget.entryId);
    final checked = <RecordingDraft?>[];
    for (final item in items) {
      try {
        await store.validateReady(item.record);
        checked.add(item);
      } on RecordConflict {
        checked.add(null);
      } on FileSystemException {
        checked.add(null);
      }
    }
    return checked;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RecordingDraft?>>(
    future: _recordings,
    builder: (context, snapshot) {
      final items = snapshot.data;
      if (items == null && !snapshot.hasError) {
        return const LinearProgressIndicator();
      }
      return Column(
        children: [
          for (final item
              in items?.whereType<RecordingDraft>() ?? const <RecordingDraft>[])
            OriginalAudioPlayer(key: ValueKey(item.id), recording: item),
          if (items == null || items.isEmpty || items.contains(null))
            ListTile(
              title: Text(
                items == null ? '暂时打不开这段原音。' : '本机找不到完整的原音文件，请恢复原件后重试。',
              ),
              trailing: TextButton(
                onPressed: snapshot.connectionState == ConnectionState.waiting
                    ? null
                    : () => setState(() {
                        _recordings = _read();
                      }),
                child: const Text('重试'),
              ),
            ),
        ],
      );
    },
  );
}
