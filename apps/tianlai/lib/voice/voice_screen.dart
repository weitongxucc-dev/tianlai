import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:tianlai_music/tianlai_music.dart';

import '../ai/ai_config_device.dart';
import '../media/attachment_device.dart';
import '../media/original_audio_device.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'voice_service.dart';
import 'voice_store.dart';

/// 声音管理：真实原音收藏之外，管理可用的合成音色与默认回复音色。
/// 克隆素材只来自已保存记录里的原音，上传前必须逐项确认授权。
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key, required this.repository});
  final RecordRepository repository;

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceData {
  const _VoiceData({required this.cloned, required this.selection});
  final List<VoiceProfile> cloned;
  final String selection;
}

/// 底部选择表的“从文件导入”项，与取消（null）和记录条目区分。
const _importAudioChoice = Object();

/// 试听对话框的结果：要说的文字、合成参数与该音色的发音习惯。
class _TrialRequest {
  const _TrialRequest(this.text, this.tuning, this.pronunciation);
  final String text;
  final VoiceTuning tuning;
  final Map<String, String> pronunciation;
}

class _CloneInput {
  const _CloneInput({
    required this.paths,
    required this.durationMs,
    required this.merge,
    this.entryId,
    this.copyPath,
  });
  final List<String> paths;
  final int durationMs;

  /// 记录里的多段 WAV 需要先拼成一段；导入的 mp3/m4a 直接上传。
  final bool merge;
  final String? entryId;

  /// 导入时复制出来的副本，克隆结束即删除。
  final String? copyPath;
}

class _VoiceScreenState extends State<VoiceScreen> {
  static const _sampleText = '今天也想和你说说话。';
  late Future<_VoiceData> _data;
  String? _busySelection;
  bool _cloning = false;
  String? _playing;
  String? _playError;
  AndroidOriginalAudioDevice? _device;
  StreamSubscription<OriginalAudioStatus>? _subscription;
  MusicRecordingPause? _music;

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
    final cloned = await widget.repository.voices.cloned();
    final stored = await widget.repository.voices.defaultSelection();
    final selections = {
      for (final voice in standardVoices) voice.selection,
      for (final profile in cloned)
        if (profile.ready) profile.id,
    };
    final usable = cloned.where((profile) => profile.ready);
    return _VoiceData(
      cloned: cloned,
      selection: selections.contains(stored)
          ? stored!
          : (usable.isNotEmpty ? usable.first.id : standardVoices.first.selection),
    );
  }

  VoiceProfile? _cloned(_VoiceData data, String selection) {
    for (final profile in data.cloned) {
      if (profile.id == selection) return profile;
    }
    return null;
  }

  String _displayName(_VoiceData data, String selection) {
    final profile = _cloned(data, selection);
    if (profile != null) return profile.name;
    for (final voice in standardVoices) {
      if (voice.selection == selection) return voice.name;
    }
    return '所选音色';
  }

  Future<VoiceService> _service({bool clonedVoice = false}) async {
    final config = await AiConfigDevice.read();
    // 克隆音色只在建立它的那把 key 上可合成：实测 token plan 主 key
    // 合成克隆音色会返回 1008（余额不足），标准音色则正常。
    return VoiceService(
      apiKey: config.effectiveTtsApiKey(clonedVoice: clonedVoice),
      cloneApiKey: config.effectiveCloneApiKey,
      fallbackSynthesisKey: clonedVoice ? config.minimaxApiKey : null,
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
    final result = await showDialog<_TrialRequest>(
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
                    for (final sample in const ['今天也想和你说说话。', '我很好，别担心。', '晚安。'])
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
                      child: Text(
                        '按这个孩子的习惯读音',
                        style: TextStyle(fontSize: 13),
                      ),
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
                  '只调整朗读的语速和音调，不改变克隆出来的音色；'
                  '如果还是不像，需要换更干净的原音重新克隆。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            DialogCancelButton(onPressed: () => Navigator.pop(context)),
            FilledButton(
              onPressed: () {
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
          ],
        ),
      ),
    );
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
    final result = await showDialog<Map<String, String>>(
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
                      TextButton(
                        key: const Key('voice-pronunciation-add'),
                        onPressed: add,
                        child: const Text('添加'),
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
                onPressed: () => Navigator.pop(
                  context,
                  Map<String, String>.from(rules),
                ),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    original.dispose();
    pinyin.dispose();
    return result;
  }

  Future<void> _preview(_VoiceData data, String selection) async {
    final tuning = await widget.repository.voices.tuning(selection);
    final rules = await widget.repository.voices.pronunciation(selection);
    final request = await _askTrialText(
      _displayName(data, selection),
      tuning,
      selection,
      rules,
    );
    if (request == null || !mounted) return;
    // 先保存调节与发音习惯，合成失败也不丢用户的选择。
    await widget.repository.voices.setTuning(selection, request.tuning);
    await widget.repository.voices.setPronunciation(
      selection,
      request.pronunciation,
    );
    setState(() {
      _busySelection = selection;
      _playError = null;
    });
    try {
      final profile = _cloned(data, selection);
      final service = await _service(clonedVoice: profile != null);
      if (!service.configured) {
        throw const VoiceFailure('先在 AI 配置里填写 MiniMax key，才能合成声音。');
      }
      final voiceId =
          profile?.providerVoiceId ?? selection.substring('standard:'.length);
      final bytes = await service.synthesize(
        text: request.text,
        voiceId: voiceId,
        speed: request.tuning.speed,
        pitch: request.tuning.pitch,
        pronunciation: request.pronunciation,
      );
      final file = await widget.repository.voices.previewFile(selection);
      await file.writeAsBytes(bytes, flush: true);
      await _playFile(file, selection);
    } on VoiceFailure catch (error) {
      // 先结束“正在建立”状态，再展示原因；否则对话框后面的按钮一直转。
      if (mounted) setState(() => _cloning = false);
      if (mounted) await _showVoiceError(error.message);
    } catch (error) {
      if (mounted) setState(() => _cloning = false);
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busySelection = null);
    }
  }

  Future<void> _playFile(File file, String selection) async {
    await _stopPlayback();
    final device = AndroidOriginalAudioDevice();
    _device = device;
    _subscription = device.states.listen(
      (state) {
        if (!mounted) return;
        if (state.state == 'error') {
          _playError = state.message ?? '声音播放失败';
          unawaited(_stopPlayback());
          setState(() {});
        } else if (!state.playing &&
            (state.state == 'completed' || state.state == 'paused')) {
          unawaited(_stopPlayback());
        }
      },
      onError: (Object error) {
        _playError = '声音播放未确认：$error';
        unawaited(_stopPlayback());
        if (mounted) setState(() {});
      },
    );
    try {
      _music = await pauseMusicForRecording();
      await device.load([file.path]);
      await device.play();
      if (mounted) setState(() => _playing = selection);
    } catch (error) {
      _playError = '试听播放失败：$error';
      await _stopPlayback();
      if (mounted) setState(() {});
    }
  }

  Future<void> _stopPlayback() async {
    final device = _device;
    final subscription = _subscription;
    final music = _music;
    _device = null;
    _subscription = null;
    _music = null;
    _playing = null;
    await subscription?.cancel();
    try {
      await device?.dispose();
    } catch (_) {
      // 释放失败不影响界面；下一次播放会重新建立会话。
    }
    try {
      await music?.release();
    } catch (_) {
      // 音乐恢复交给播放器自身的状态机，不在这里假装成功。
    }
    if (mounted) setState(() {});
  }

  Future<void> _showVoiceError(String message) => showDialog<void>(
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

  Future<void> _addVoice(_VoiceData data) async {
    if (_cloning) return;
    final List<VoiceSource> sources;
    try {
      sources = (await widget.repository.voices.sources())
          .where((source) => source.usable)
          .toList();
    } catch (error) {
      if (mounted) showFailure(context, error);
      return;
    }
    if (!mounted) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '选择真实原音',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '素材需 10 秒到 5 分钟。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              ListTile(
                key: const Key('voice-import-audio'),
                leading: const Icon(Icons.upload_file_outlined),
                title: const Text('从文件导入音频'),
                subtitle: const Text('mp3 / m4a / wav，或含声音的视频（自动抽出音轨）'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.pop(context, _importAudioChoice),
              ),
              Divider(height: 1, color: context.tianlai.line),
              if (sources.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('还没有已保存的记录原音。可以在记录里按住说话留下原音，或从文件导入。'),
                )
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: sources.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: context.tianlai.line),
                    itemBuilder: (context, index) {
                      final item = sources[index];
                      return ListTile(
                        key: Key('voice-source-${item.entryId}'),
                        title: Text(
                          item.title.isEmpty ? '一段原音' : item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${dateLabel(item.occurredAt)} · ${_duration(item.durationMs)}',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.pop(context, item),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (identical(choice, _importAudioChoice)) {
      await _importAndClone(data);
    } else {
      await _cloneFromRecording(data, choice as VoiceSource);
    }
  }

  Future<void> _importAndClone(_VoiceData data) async {
    ImportedAudio? imported;
    try {
      imported = await AttachmentDevice.importVoiceAudio();
    } catch (error) {
      if (mounted) showFailure(context, error);
      return;
    }
    if (imported == null || !mounted) return;
    if (imported.durationMs > 0 &&
        (imported.durationMs < 10000 || imported.durationMs > 300000)) {
      await _discardImport(imported.path);
      if (mounted) {
        await _showVoiceError('素材需要 10 秒到 5 分钟，这段是 ${_duration(imported.durationMs)}。');
      }
      return;
    }
    final name = await _askCloneConsent();
    if (name == null || !mounted) {
      await _discardImport(imported.path);
      return;
    }
    await _clone(
      data,
      name,
      _CloneInput(
        paths: [imported.path],
        durationMs: imported.durationMs,
        merge: false,
        copyPath: imported.path,
      ),
    );
  }

  Future<void> _cloneFromRecording(_VoiceData data, VoiceSource source) async {
    final List<String> paths;
    try {
      final drafts = await widget.repository.recordings.forEntry(
        source.entryId,
      );
      paths = drafts
          .expand((draft) => draft.segments)
          .map((segment) => segment.path)
          .toList();
    } catch (error) {
      if (mounted) showFailure(context, error);
      return;
    }
    if (paths.isEmpty) {
      if (mounted) {
        await _showVoiceError('这条记录没有可上传的原音。');
      }
      return;
    }
    if (!mounted) return;
    final name = await _askCloneConsent();
    if (name == null || !mounted) return;
    await _clone(
      data,
      name,
      _CloneInput(
        paths: paths,
        durationMs: source.durationMs,
        merge: true,
        entryId: source.entryId,
      ),
    );
  }

  Future<void> _discardImport(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 导入副本删不掉不影响原文件，也不建立音色。
    }
  }

  /// 上传前逐项确认：来源授权、上传范围、合成标识。未全部勾选不建立音色。
  Future<String?> _askCloneConsent() async {
    final controller = TextEditingController();
    final accepted = List<bool>.filled(3, false);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          final ready =
              accepted.every((value) => value) &&
              controller.text.trim().isNotEmpty;
          return AlertDialog(
            title: const Text('建立前确认'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: const Key('voice-clone-name'),
                    controller: controller,
                    maxLength: 20,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: '音色名称',
                      hintText: '例如：小桐',
                    ),
                  ),
                  const SizedBox(height: 4),
                  _consentCheck(
                    accepted,
                    0,
                    '我确认已取得声音本人的同意；未成年人由监护人同意，且只用于本机私人陪伴。',
                    setLocal,
                  ),
                  _consentCheck(
                    accepted,
                    1,
                    '我理解这段原音会上传给 MiniMax 建立音色，供应商会保存处理副本。',
                    setLocal,
                  ),
                  _consentCheck(
                    accepted,
                    2,
                    '我理解合成内容必须标注为 AI 合成，不用于冒充真实发言或对外发布。',
                    setLocal,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    key: const Key('voice-clone-fee'),
                    '费用：供应商按每个音色收取一次性克隆费（官方价约 9.9 元，以账单为准）；'
                    '同一音色之后只按合成字符计费。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            actions: [
              DialogCancelButton(onPressed: () => Navigator.pop(context)),
              FilledButton(
                key: const Key('voice-clone-confirm'),
                onPressed: ready
                    ? () => Navigator.pop(context, controller.text.trim())
                    : null,
                child: const Text('开始建立'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    return result;
  }

  Widget _consentCheck(
    List<bool> accepted,
    int index,
    String text,
    StateSetter setLocal,
  ) => CheckboxListTile(
    key: Key('voice-consent-$index'),
    value: accepted[index],
    onChanged: (value) => setLocal(() => accepted[index] = value ?? false),
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(text, style: const TextStyle(fontSize: 13)),
  );

  Future<void> _clone(_VoiceData data, String name, _CloneInput input) async {
    setState(() => _cloning = true);
    File? merged;
    try {
      final service = await _service();
      if (!service.cloneConfigured) {
        throw const VoiceFailure('先在 AI 配置里填写 MiniMax key，才能建立音色。');
      }
      final id = 'tl${DateTime.now().millisecondsSinceEpoch}';
      if (input.merge) {
        merged = File(
          path.join(widget.repository.voices.directory.path, id, 'source.wav'),
        );
        await mergeWavSegments(input.paths, merged);
      }
      final upload = merged ?? File(input.paths.single);
      final providerId = await service.cloneVoice(
        sourcePath: upload.path,
        voiceId: id,
      );
      final now = DateTime.now();
      await widget.repository.voices.save(
        VoiceProfile(
          id: id,
          name: name,
          kind: 'cloned',
          provider: 'MiniMax',
          providerVoiceId: providerId,
          model: service.model,
          status: 'ready',
          sourceEntryId: input.entryId,
          createdAt: now,
          updatedAt: now,
        ),
      );
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('音色已建立，可在上方试听并设为默认。')),
      );
    } on VoiceFailure catch (error) {
      // 先结束“正在建立”状态，再展示原因；否则对话框后面的按钮一直转。
      if (mounted) setState(() => _cloning = false);
      if (mounted) await _showVoiceError(error.message);
    } catch (error) {
      if (mounted) setState(() => _cloning = false);
      if (mounted) showFailure(context, error);
    } finally {
      // 上传副本只为这一次请求存在；真实原音仍保留在记录里。
      try {
        if (merged != null && await merged.exists()) await merged.delete();
      } catch (_) {
        // 删除失败不影响音色状态，也不改动真实原音。
      }
      if (input.copyPath != null) await _discardImport(input.copyPath!);
      try {
        final folder = merged?.parent;
        if (folder != null &&
            await folder.exists() &&
            await folder.list().isEmpty) {
          await folder.delete();
        }
      } catch (_) {
        // 空目录残留不影响音色管理。
      }
      if (mounted) setState(() => _cloning = false);
    }
  }

  Future<void> _delete(VoiceProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${profile.name}」？'),
        content: const Text(
          '会删除本机的音色引用和试听文件；真实原音与记录不受影响。供应商侧的处理记录可能仍保留。',
        ),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _stopPlayback();
    try {
      await widget.repository.voices.remove(profile.id);
      _reload();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  String _duration(int milliseconds) {
    final seconds = (milliseconds / 1000).round();
    if (seconds < 60) return '$seconds 秒';
    return '${seconds ~/ 60} 分 ${seconds % 60} 秒';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('声音管理')),
    body: FutureBuilder<_VoiceData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _reload);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return _view(snapshot.data!);
      },
    ),
  );

  Widget _view(_VoiceData data) {
    final theme = Theme.of(context);
    final tokens = context.tianlai;
    final cloned = data.cloned;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
      children: [
        TianlaiSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('熟悉的声音', style: theme.textTheme.titleLarge),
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
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text('默认回复音色', style: theme.textTheme.titleLarge),
            ),
            if (_busySelection != null || _cloning)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (final voice in standardVoices)
          _voiceTile(
            data: data,
            selection: voice.selection,
            name: voice.name,
            detail: '${voice.description} · MiniMax 标准音色',
            ready: true,
            cloned: false,
          ),
        for (final profile in cloned)
          _voiceTile(
            data: data,
            selection: profile.id,
            name: profile.name,
            detail: profile.ready
                ? '我的音色 · MiniMax · ${profile.providerVoiceId}'
                : profile.status == 'processing'
                ? '正在处理 · MiniMax'
                : '已失效 · ${profile.error ?? '供应商未返回原因'}',
            ready: profile.ready,
            cloned: true,
            profile: profile,
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('voice-add-clone'),
          onPressed: _cloning ? null : () => _addVoice(data),
          icon: const Icon(Icons.record_voice_over_outlined),
          label: Text(_cloning ? '正在建立音色…' : '添加我的音色'),
        ),
        const SizedBox(height: 6),
        Text(
          '从已保存的真实原音建立，素材需 10 秒到 5 分钟；上传前逐项确认授权。',
          style: theme.textTheme.bodySmall,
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

  Widget _voiceTile({
    required _VoiceData data,
    required String selection,
    required String name,
    required String detail,
    required bool ready,
    required bool cloned,
    VoiceProfile? profile,
  }) {
    final selected = data.selection == selection;
    final busy = _busySelection == selection;
    final playing = _playing == selection;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TianlaiSurface(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Icon(
              cloned ? Icons.record_voice_over_outlined : Icons.graphic_eq,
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
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 6),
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
                        ? '正在播放 · AI 合成'
                        : detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.tianlai.muted,
                    ),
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
                tooltip: ready ? '试听合成声音' : '音色不可用',
                onPressed: ready ? () => _preview(data, selection) : null,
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
            if (profile != null)
              IconButton(
                key: Key('voice-delete-${profile.id}'),
                tooltip: '删除音色',
                onPressed: () => _delete(profile),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
    );
  }
}
