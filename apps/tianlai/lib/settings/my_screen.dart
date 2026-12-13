import 'package:flutter/material.dart';

import 'about_screen.dart';
import '../ai/ai_config_screen.dart';
import '../agent/phone_sources_screen.dart';
import '../album/album_screen.dart';
import '../companion/archive_screen.dart';
import '../companion/companion_screen.dart';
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

  void _archive() => _open(
    ArchiveScreen(
      repository: widget.repository,
      onLookup: () => _open(
        CompanionScreen(repository: widget.repository, lookupOnly: true),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.tool,
      appBar: tianlaiSectionBar(context, "我的"),
      body: Builder(
        builder: (context) {
          final tokens = context.tianlai;
          final text = Theme.of(context).textTheme;
          return SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                TianlaiToolGroup(
                  children: [
                    _ToolRow(
                      icon: Icons.person_outline_rounded,
                      title: '账号与本地加密库',
                      subtitle: '登录、设备与同步',
                      onTap: () => _open(
                        SyncAccountScreen(repository: widget.repository),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                TianlaiToolGroup(
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceEvenly,
                      children: [
                        TextButton.icon(
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 20,
                          ),
                          label: const Text('小桐相册'),
                          onPressed: () =>
                              _open(AlbumScreen(repository: widget.repository)),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.menu_book_rounded, size: 20),
                          label: const Text('全部手札记录'),
                          onPressed: () => _open(
                            RecordsScreen(repository: widget.repository),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SectionLabel('模型与声音'),
                TianlaiToolGroup(
                  children: [
                    _ToolRow(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: '语音与对话模型',
                      subtitle: 'MiniMax 与 DeepSeek',
                      onTap: () =>
                          _open(AiConfigScreen(repository: widget.repository)),
                    ),
                    _ToolRow(
                      icon: Icons.graphic_eq_rounded,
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
                      icon: Icons.phonelink_lock_rounded,
                      title: '手机资料与权限',
                      subtitle: '联系人、短信、通知与文件',
                      onTap: () => _open(const PhoneSourcesScreen()),
                    ),
                    _ToolRow(
                      icon: Icons.monitor_heart_outlined,
                      title: 'Health Connect 与来源',
                      subtitle: '步数、体重、血压的自动读取权限',
                      onTap: () => _open(
                        LifeSourcesScreen(repository: widget.repository),
                      ),
                    ),
                    _ToolRow(
                      icon: Icons.hub_outlined,
                      title: '外部连接器',
                      subtitle: '飞书与 GitHub Issues · 只读',
                      onTap: () => _open(
                        ConnectorManageScreen(repository: widget.repository),
                      ),
                    ),
                    _ToolRow(
                      icon: Icons.inventory_2_outlined,
                      title: '本地备份与留给小桐',
                      subtitle: '导出、恢复与只读预览',
                      onTap: _archive,
                    ),
                    _ToolRow(
                      icon: Icons.info_outline_rounded,
                      title: '关于天籁',
                      subtitle: 'MiSans 字体与第三方许可',
                      onTap: () => _open(const AboutTianlaiScreen()),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: tianlaiReduceMotionOverride,
                      builder: (context, reduced, _) => SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        secondary: Icon(
                          Icons.motion_photos_off_outlined,
                          color: tokens.accentText,
                        ),
                        title: Text(
                          '减少动态效果',
                          style: text.bodyMedium?.copyWith(
                            fontWeight: TianlaiType.emphasis,
                          ),
                        ),
                        subtitle: Text(
                          '暂停光球和唱片动画',
                          style: text.bodySmall?.copyWith(color: tokens.muted),
                        ),
                        value: reduced,
                        onChanged: (value) =>
                            tianlaiReduceMotionOverride.value = value,
                      ),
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
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: tokens.muted,
          fontWeight: TianlaiType.emphasis,
        ),
      ),
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
    leading: MediaQuery.textScalerOf(context).scale(16) > 22
        ? null
        : Icon(icon, size: 22, color: context.tianlai.accentText),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
    onTap: onTap,
  );
}
