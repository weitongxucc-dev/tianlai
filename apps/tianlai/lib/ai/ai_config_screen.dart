import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/tool_intro.dart';
import '../ui/dialog_actions.dart';
import '../ui/editor_scaffold.dart';
import 'ai_services.dart';

class AiConfigScreen extends StatelessWidget {
  const AiConfigScreen({super.key, required this.repository});

  final RecordRepository repository;

  @override
  Widget build(BuildContext context) =>
      _ConfigForm(key: ObjectKey(repository), repository: repository);
}

class _ConfigForm extends StatefulWidget {
  const _ConfigForm({required super.key, required this.repository});
  final RecordRepository repository;
  @override
  State<_ConfigForm> createState() => _AiConfigScreenState();
}

class _AiConfigScreenState extends State<_ConfigForm> {
  late Future<AiProviderConfig> _config;
  late final TextEditingController _minimax;
  late final TextEditingController _deepseek;
  late final TextEditingController _minimaxBaseUrl;
  late final TextEditingController _deepseekBaseUrl;
  late final TextEditingController _minimaxPolishModel;
  late final TextEditingController _deepseekPolishModel;
  late final TextEditingController _transcriptionEndpoint;
  late final TextEditingController _transcriptionModel;
  late final TextEditingController _ttsModel;
  bool _busy = false;
  bool _ready = false;
  bool _fixedFlash = false;

  @override
  void initState() {
    super.initState();
    _minimax = TextEditingController();
    _deepseek = TextEditingController();
    _minimaxBaseUrl = TextEditingController();
    _deepseekBaseUrl = TextEditingController();
    _minimaxPolishModel = TextEditingController();
    _deepseekPolishModel = TextEditingController();
    _transcriptionEndpoint = TextEditingController();
    _transcriptionModel = TextEditingController();
    _ttsModel = TextEditingController();
    for (final field in _fields) {
      field.addListener(_checkChanges);
    }
    _load();
  }

  void _load() {
    _config = widget.repository.aiConfig.read().then((config) {
      if (!mounted) return config;
      _minimaxBaseUrl.text = config.minimaxBaseUrl;
      _deepseekBaseUrl.text = config.deepseekBaseUrl;
      _minimaxPolishModel.text = config.minimaxPolishModel;
      _fixedFlash = config.useDevelopmentFlash;
      _deepseekPolishModel.text = config.deepseekPolishModel;
      _transcriptionEndpoint.text = config.minimaxEndpoint ?? '';
      _transcriptionModel.text = config.minimaxTranscriptionModel;
      _ttsModel.text = config.minimaxTtsModel;
      _initial = {for (final field in _fields) field: field.text};
      setState(() {
        _ready = true;
        _changed = false;
      });
      return config;
    });
  }

  List<TextEditingController> get _fields => [
    _minimax,
    _deepseek,
    _minimaxBaseUrl,
    _deepseekBaseUrl,
    _minimaxPolishModel,
    _deepseekPolishModel,
    _transcriptionEndpoint,
    _transcriptionModel,
    _ttsModel,
  ];
  Map<TextEditingController, String> _initial = {};
  bool _changed = false;
  void _checkChanges() {
    if (!_ready || _busy) return;
    final changed = _fields.any((field) => field.text != _initial[field]);
    if (changed != _changed) setState(() => _changed = changed);
  }

  @override
  void dispose() {
    for (final controller in _fields) {
      controller.dispose();
    }
    super.dispose();
  }

  void _reload() {
    if (mounted) {
      setState(() {
        _ready = false;
        _load();
      });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.repository.aiConfig.save(
        minimaxApiKey: _minimax.text,
        deepseekApiKey: _deepseek.text,
        minimaxBaseUrl: _minimaxBaseUrl.text,
        deepseekBaseUrl: _deepseekBaseUrl.text,
        transcriptionEndpoint: _transcriptionEndpoint.text,
        transcriptionModel: _transcriptionModel.text,
        minimaxPolishModel: _minimaxPolishModel.text,
        deepseekPolishModel: _fixedFlash ? null : _deepseekPolishModel.text,
        minimaxTtsModel: _ttsModel.text,
      );
      if (!mounted) return;
      _minimax.clear();
      _deepseek.clear();
      widget.repository.notifyChanged();
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('对话与语音设置已保存。')));
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const ToolConfirmation(
        icon: Icons.key_off_outlined,
        destructive: true,
        title: '清除服务设置？',
        body: Text('这会移除手机里保存的服务密钥和自定义设置。原音和文字会保留。输入框中尚未保存的内容也会清空。'),
        confirm: '清除',
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.repository.aiConfig.clear();
      if (!mounted) return;
      _deepseek.clear();
      _minimax.clear();
      widget.repository.notifyChanged();
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('本机服务设置已清除。')));
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _service(
    BuildContext context,
    String title,
    String provider,
    IconData icon,
    bool configured,
    TextEditingController controller,
    String detail,
  ) {
    final text = Theme.of(context).textTheme;
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      maintainState: true,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 16),
      leading: Icon(icon, color: context.tianlai.accentText),
      title: Text(title, style: text.titleMedium),
      subtitle: Text(
        '$provider · ${configured ? '已设置' : '待设置'}',
        style: text.bodySmall,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(detail, style: text.bodyMedium),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          enabled: !_busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            labelText: '$provider 密钥',
            hintText: '粘贴服务商提供的密钥',
            helperMaxLines: 3,
            helperText: configured ? '留空会保留原来的密钥。' : '没有密钥也可以在本机查找记录。',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => TianlaiEditorScaffold(
    title: '对话与语音',
    space: TianlaiVisualSpace.tool,
    saving: _busy,
    changed: _changed,
    onSave: _ready && _changed ? _save : null,
    body: FutureBuilder<AiProviderConfig>(
      future: _config,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _reload);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final config = snapshot.requireData;
        final text = Theme.of(context).textTheme;
        final custom =
            config.minimaxBaseUrl != defaultMinimaxBaseUrl ||
            config.deepseekBaseUrl != defaultDeepseekBaseUrl ||
            config.minimaxEndpoint != null;
        String host(String url) {
          final value = Uri.tryParse(url)?.host;
          return value == null || value.isEmpty ? '请核对地址' : value;
        }

        final destinations =
            '文字 · ${host(config.minimaxBaseUrl)}、${host(config.deepseekBaseUrl)}\n录音 · ${host(config.minimaxEndpoint ?? config.minimaxBaseUrl)}';
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            ToolIntro(
              '谁来处理',
              config.preferFlashForAgent
                  ? '对话和计划使用 DeepSeek Flash。'
                  : config.minimaxConfigured
                  ? '对话优先使用 MiniMax。${config.deepseekConfigured ? '如果没能回复，会先问你是否愿意换用其他服务。' : ''}'
                  : config.deepseekConfigured
                  ? '对话使用 DeepSeek。'
                  : '还没设置在线服务。写手札、录原音都能在本机完成。',
              ToolDrawing.sound,
            ),
            const SizedBox(height: 14),
            _service(
              context,
              '语音转写与对话',
              'MiniMax',
              Icons.graphic_eq_rounded,
              config.minimaxConfigured,
              _minimax,
              '转写会发送所选录音。对话、润色和朗读会发送相关文字。',
            ),
            const TianlaiRule(),
            _service(
              context,
              '文字对话与润色',
              'DeepSeek',
              Icons.chat_bubble_outline_rounded,
              config.deepseekConfigured,
              _deepseek,
              '文字对话和润色不会发送录音原件。',
            ),
            const TianlaiRule(),
            const SizedBox(height: 24),
            Text('发送前请留意', style: text.titleLarge),
            const SizedBox(height: 6),
            Text(
              '在线服务会收到对话和相关资料，转写时还会收到录音。服务商可能按用量收费。',
              style: text.bodyMedium,
            ),
            if (custom) ...[
              const SizedBox(height: 12),
              Text('已使用自定义地址\n$destinations', style: text.bodyMedium),
            ],
            const SizedBox(height: 16),
            const TianlaiRule(),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text('高级设置', style: text.titleMedium),
              subtitle: const Text('更改服务地址和其他选项'),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!custom) Text(destinations, style: text.bodySmall),
                const Text('你填写的地址会收到相关资料和密钥，请先核对接收方。'),
                TextField(
                  enabled: !_busy,
                  controller: _minimaxBaseUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'MiniMax 服务地址',
                    helperMaxLines: 4,
                    helperText: '留空使用 MiniMax 的默认地址。',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  enabled: !_busy,
                  controller: _minimaxPolishModel,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'MiniMax 对话与润色模型',
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  enabled: !_busy,
                  controller: _deepseekBaseUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'DeepSeek 服务地址'),
                ),
                const SizedBox(height: 12),
                TextField(
                  enabled: !_busy && !_fixedFlash,
                  controller: _deepseekPolishModel,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'DeepSeek 对话与润色模型',
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  enabled: !_busy,
                  controller: _transcriptionEndpoint,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '转写地址（可选）',
                    helperMaxLines: 4,
                    helperText:
                        '留空用 MiniMax speech_to_text；'
                        '接 OpenAI Whisper 等兼容服务时填完整地址',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  enabled: !_busy,
                  controller: _transcriptionModel,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: '转写模型'),
                ),
                const SizedBox(height: 20),
                TextField(
                  enabled: !_busy,
                  controller: _ttsModel,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '语音合成模型',
                    helperMaxLines: 4,
                    helperText: '默认 speech-02-hd',
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.key_off_outlined),
                onPressed: _busy ? null : _clear,
                style: TextButton.styleFrom(
                  foregroundColor: context.tianlai.error,
                ),
                label: const Text('清除本机服务设置'),
              ),
            ),
          ],
        );
      },
    ),
  );
}
