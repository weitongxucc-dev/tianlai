import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'ai_config_device.dart';
import 'ai_services.dart';

class AiConfigScreen extends StatefulWidget {
  const AiConfigScreen({super.key, required this.repository});

  final RecordRepository repository;

  @override
  State<AiConfigScreen> createState() => _AiConfigScreenState();
}

class _AiConfigScreenState extends State<AiConfigScreen> {
  late Future<AiProviderConfig> _config;
  late final TextEditingController _minimax;
  late final TextEditingController _minimaxClone;
  late final TextEditingController _deepseek;
  late final TextEditingController _minimaxBaseUrl;
  late final TextEditingController _deepseekBaseUrl;
  late final TextEditingController _minimaxPolishModel;
  late final TextEditingController _deepseekPolishModel;
  late final TextEditingController _transcriptionEndpoint;
  late final TextEditingController _transcriptionModel;
  late final TextEditingController _ttsModel;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _minimax = TextEditingController();
    _minimaxClone = TextEditingController();
    _deepseek = TextEditingController();
    _minimaxBaseUrl = TextEditingController();
    _deepseekBaseUrl = TextEditingController();
    _minimaxPolishModel = TextEditingController();
    _deepseekPolishModel = TextEditingController();
    _transcriptionEndpoint = TextEditingController();
    _transcriptionModel = TextEditingController();
    _ttsModel = TextEditingController();
    _load();
  }

  void _load() {
    _config = AiConfigDevice.read().then((config) {
      if (!mounted) return config;
      _minimaxBaseUrl.text = config.minimaxBaseUrl;
      _deepseekBaseUrl.text = config.deepseekBaseUrl;
      _minimaxPolishModel.text = config.minimaxPolishModel;
      _deepseekPolishModel.text = config.deepseekPolishModel;
      _transcriptionEndpoint.text = config.minimaxEndpoint ?? '';
      _transcriptionModel.text = config.minimaxTranscriptionModel;
      _ttsModel.text = config.minimaxTtsModel;
      return config;
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _minimax,
      _minimaxClone,
      _deepseek,
      _minimaxBaseUrl,
      _deepseekBaseUrl,
      _minimaxPolishModel,
      _deepseekPolishModel,
      _transcriptionEndpoint,
      _transcriptionModel,
      _ttsModel,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await AiConfigDevice.save(
        minimaxApiKey: _minimax.text,
        minimaxCloneApiKey: _minimaxClone.text,
        deepseekApiKey: _deepseek.text,
        minimaxBaseUrl: _minimaxBaseUrl.text,
        deepseekBaseUrl: _deepseekBaseUrl.text,
        transcriptionEndpoint: _transcriptionEndpoint.text,
        transcriptionModel: _transcriptionModel.text,
        minimaxPolishModel: _minimaxPolishModel.text,
        deepseekPolishModel: _deepseekPolishModel.text,
        minimaxTtsModel: _ttsModel.text,
      );
      _minimax.clear();
      _minimaxClone.clear();
      _deepseek.clear();
      widget.repository.notifyChanged();
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('AI 配置已安全保存。')));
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
      builder: (context) => AlertDialog(
        title: const Text('清除 AI 配置？'),
        content: const Text('清除后不会再向模型发起请求，已保存的原音和文字不会删除。'),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      await AiConfigDevice.clear();
      widget.repository.notifyChanged();
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('AI 配置已清除。')));
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // 图标表达提供方身份（转写/文本），状态交给颜色与副标题文字；
  // 不用 radio 形状——它会被读成可点选的主备切换。
  Widget _providerStatus(
    BuildContext context, {
    required String title,
    required IconData icon,
    required String detail,
    required bool configured,
  }) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    leading: Icon(
      icon,
      color: configured ? context.tianlai.ink : context.tianlai.muted,
    ),
    title: Text(title),
    subtitle: Text('$detail · ${configured ? '已配置' : '尚未配置'}'),
  );

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: AppBar(title: const Text('AI 配置')),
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
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Text('模型用途', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TianlaiToolGroup(
              children: [
                _providerStatus(
                  context,
                  title: 'MiniMax · 主用',
                  icon: Icons.graphic_eq_rounded,
                  detail: '原音转写 + 文本润色',
                  configured: config.minimaxConfigured,
                ),
                _providerStatus(
                  context,
                  title: 'DeepSeek · 文本备用',
                  icon: Icons.subject,
                  detail: '文本润色；不上传原音',
                  configured: config.deepseekConfigured,
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text('更新 API key', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('留空则保留当前 key。'),
            const SizedBox(height: 16),
            TianlaiGlassCard(
              child: Column(
                children: [
                  TextField(
                    controller: _minimax,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'MiniMax API key',
                      prefixIcon: Icon(Icons.key_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _deepseek,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'DeepSeek API key',
                      prefixIcon: Icon(Icons.key_outlined),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.lock_outline),
              label: const Text('安全保存'),
            ),
            const SizedBox(height: 8),
            TianlaiToolGroup(
              children: [
                ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(
                    '接口与模型',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: const Text('默认按 OpenAI 兼容协议拼接'),
                  children: [
                    TextField(
                      controller: _minimaxBaseUrl,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'MiniMax 接口地址',
                        helperMaxLines: 4,
                        helperText: '留空用默认；文本请求发往 <地址>/chat/completions',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _minimaxPolishModel,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'MiniMax 润色模型',
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _deepseekBaseUrl,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'DeepSeek 接口地址',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _deepseekPolishModel,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'DeepSeek 润色模型',
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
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
                      controller: _transcriptionModel,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: '转写模型'),
                    ),
                    const SizedBox(height: 20),
                    TextField(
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
              ],
            ),
            TextButton(
              onPressed: _busy ? null : _clear,
              child: const Text('清除所有 AI key'),
            ),
          ],
        );
      },
    ),
  );
}
