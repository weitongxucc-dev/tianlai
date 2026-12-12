import 'package:flutter/material.dart';

import '../ai/ai_config_screen.dart';
import '../agent/phone_sources_screen.dart';
import '../album/album_screen.dart';
import '../companion/archive_screen.dart';
import '../connectors/connector_manage_screen.dart';
import '../life/life_sources_screen.dart';
import '../records/record_repository.dart';
import '../records/records_screen.dart';
import '../sync/sync_account_screen.dart';
import '../ui/app_theme.dart';
import '../voice/voice_screen.dart';

/// 「我的」中性工具空间：集中承载账号同步、模型配置、连接器与隐私、
/// 本地加密备份、留给小桐权限与声音收藏。零氛围渐变、零多余标签。
class MyScreen extends StatefulWidget {
  const MyScreen({super.key, required this.repository});

  final RecordRepository repository;

  @override
  State<MyScreen> createState() => _MyScreenState();
}

class _MyScreenState extends State<MyScreen> {
  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.tool,
      body: Builder(
        builder: (context) {
          final tokens = context.tianlai;
          final text = Theme.of(context).textTheme;
          return SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
                  child: Text('我的', style: text.headlineSmall),
                ),
                TianlaiToolGroup(
                  children: [
                    _ToolRow(
                      leading: CircleAvatar(
                        radius: 20,
                        backgroundColor: tokens.surfaceSunken,
                        foregroundColor: tokens.ink,
                        child: const Icon(
                          Icons.person_outline_rounded,
                          size: 20,
                        ),
                      ),
                      title: '账号与本地加密库',
                      subtitle: '管理登录会话、账号隔离与同步状态',
                      onTap: () => _open(
                        SyncAccountScreen(repository: widget.repository),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SectionLabel('模型与声音'),
                TianlaiToolGroup(
                  children: [
                    _ToolRow(
                      title: '语音与对话模型',
                      trailingText: 'MiniMax / DeepSeek',
                      onTap: () =>
                          _open(AiConfigScreen(repository: widget.repository)),
                    ),
                    _ToolRow(
                      title: '熟悉的声音与音色',
                      subtitle: '真实声音收藏与合成音色管理',
                      onTap: () =>
                          _open(VoiceScreen(repository: widget.repository)),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SectionLabel('连接器与隐私'),
                TianlaiToolGroup(
                  children: [
                    _ToolRow(
                      title: '手机资料与权限',
                      subtitle: '联系人、文本文件、短信与当前通知',
                      onTap: () => _open(const PhoneSourcesScreen()),
                    ),
                    _ToolRow(
                      title: 'Health Connect 与来源',
                      subtitle: '步数、体重、血压的自动读取权限',
                      onTap: () => _open(
                        LifeSourcesScreen(repository: widget.repository),
                      ),
                    ),
                    _ToolRow(
                      title: '外部连接器',
                      subtitle: '飞书与 GitHub Issues · 只读',
                      onTap: () => _open(
                        ConnectorManageScreen(repository: widget.repository),
                      ),
                    ),
                    _ToolRow(
                      title: '本地备份与留给小桐',
                      subtitle: 'ZIP 导出恢复、未来可见集合预览',
                      onTap: () =>
                          _open(ArchiveScreen(repository: widget.repository)),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: tianlaiReduceMotionOverride,
                      builder: (context, reduced, _) => SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        title: Text(
                          '减少动态效果',
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        subtitle: Text(
                          '暂停光球呼吸与黑胶唱片旋转',
                          style: text.bodySmall?.copyWith(
                            color: tokens.placeholder,
                          ),
                        ),
                        value: reduced,
                        onChanged: (value) =>
                            tianlaiReduceMotionOverride.value = value,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SectionLabel('内容档案'),
                TianlaiToolGroup(
                  children: [
                    _ToolRow(
                      title: '小桐相册',
                      subtitle: '年龄分组、故事、成长对照与金句分享',
                      onTap: () =>
                          _open(AlbumScreen(repository: widget.repository)),
                    ),
                    _ToolRow(
                      title: '全部手札记录',
                      subtitle: '按时间线、日历、筛选与草稿浏览',
                      onTap: () =>
                          _open(RecordsScreen(repository: widget.repository)),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: tokens.placeholder),
      ),
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({
    required this.title,
    this.subtitle,
    this.trailingText,
    this.leading,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? trailingText;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: tokens.ink,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: text.bodySmall?.copyWith(
                          color: tokens.placeholder,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailingText!,
                  style: numerals(
                    text.bodySmall?.copyWith(color: tokens.muted) ??
                        TextStyle(fontSize: 12, color: tokens.muted),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: tokens.placeholder,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
