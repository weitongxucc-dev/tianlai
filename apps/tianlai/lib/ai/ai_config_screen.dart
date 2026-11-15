import 'package:flutter/material.dart';

import '../records/record_repository.dart';
import '../ui/app_theme.dart';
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
  late final TextEditingController _deepseek;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _config = AiConfigDevice.read();
    _minimax = TextEditingController();
    _deepseek = TextEditingController();
  }

  @override
  void dispose() {
    _minimax.dispose();
    _deepseek.dispose();
    super.dispose();
  }

  void _reload() {
    if (mounted) setState(() => _config = AiConfigDevice.read());
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_minimax.text.trim().isEmpty && _deepseek.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入至少一个新的 API key。')));
      return;
    }
    setState(() => _busy = true);
    try {
      await AiConfigDevice.save(
        minimaxApiKey: _minimax.text,
        deepseekApiKey: _deepseek.text,
      );
      _minimax.clear();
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
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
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

  Widget _providerStatus({
    required String title,
    required String detail,
    required bool configured,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      configured ? Icons.check_circle_outline : Icons.radio_button_unchecked,
      color: configured ? context.tianlai.ink : context.tianlai.muted,
    ),
    title: Text(title),
    subtitle: Text('$detail · ${configured ? '已配置' : '尚未配置'}'),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AI 配置')),
    body: FutureBuilder<AiProviderConfig>(
      future: _config,
      builder: (context, snapshot) {
        final config = snapshot.data ?? const AiProviderConfig();
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            TianlaiSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('模型用途', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  _providerStatus(
                    title: 'MiniMax · 主用',
                    detail: '原音转写 + 文本润色',
                    configured: config.minimaxConfigured,
                  ),
                  _providerStatus(
                    title: 'DeepSeek · 文本备用',
                    detail: '仅用于文本润色，不上传本地原音',
                    configured: config.deepseekConfigured,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text('更新 API key', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              '输入新的 key 才会替换已有配置；留空会保留当前配置。key 通过 Android Keystore 加密保存。',
            ),
            const SizedBox(height: 16),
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
            const SizedBox(height: 18),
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
            TextButton(
              onPressed: _busy ? null : _clear,
              child: const Text('清除所有 AI key'),
            ),
            const SizedBox(height: 12),
            Text(
              'AI 只处理明确允许 AI 参考的记录。原音、原始转写和用户修正始终保留；没有 key 时不会发起模型请求。',
              style: TextStyle(color: context.tianlai.muted),
            ),
          ],
        );
      },
    ),
  );
}
