import 'package:flutter/material.dart';

import 'about_screen.dart';
import 'personal_profile_screen.dart';
import '../ai/ai_config_screen.dart';
import '../agent/phone_sources_screen.dart';
import '../album/album_screen.dart';
import '../companion/archive_screen.dart';
import '../companion/companion_screen.dart';
import '../agent/agent_workbench_screen.dart';
import '../records/record_repository.dart';
import '../records/records_screen.dart';
import '../sync/sync_account_screen.dart';
import '../sync/cloud_sync.dart';
import '../ui/app_theme.dart';
import '../voice/voice_screen.dart';

/// 「我的」中性工具空间：集中承载账号同步、模型配置、资料与隐私、
/// 本地加密备份、未来阅读范围与声音收藏。零氛围渐变、零多余标签。
class MyScreen extends StatefulWidget {
  const MyScreen({super.key, required this.repository, this.onDraft});
  final ValueChanged<String>? onDraft;

  final RecordRepository repository;

  @override
  State<MyScreen> createState() => _MyScreenState();
}

class _MyScreenState extends State<MyScreen> {
  late Future<({int photos, int notes, String account})> _summary = _load();

  Future<({int photos, int notes, String account})> _load() async {
    final repo = widget.repository;
    final cloud = CloudSync(repo);
    final photos = await repo.album.count();
    final notes = await repo.journalCount();
    final session = await cloud.storedSession();
    final settings = await repo.database.query(
      'sync_settings',
      where: 'key = ?',
      whereArgs: ['last_sync'],
      limit: 1,
    );
    final last = settings.firstOrNull?['value'] as String?;
    final pending = await cloud.pendingCount();
    final account = [
      if (session == null)
        '未登录'
      else if (session.needsRefresh(DateTime.now()))
        '登录待验证'
      else
        '已登录',
      if (cloud.project == null)
        '记录保存在本机'
      else if (pending > 0)
        '$pending 项待同步'
      else if (last == null)
        '暂无同步记录',
      if (last != null) '上次同步 $last',
    ].join(' · ');
    return (photos: photos, notes: notes, account: account);
  }

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _summary = _load();
      });
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _open(Widget page) async {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _refresh();
  }

  Future<void> _apps() async {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final text = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PhoneSourcesScreen(repository: widget.repository),
      ),
    );
    if (!mounted || text == null) return;
    if (widget.onDraft case final accept?) {
      accept(text);
    } else {
      await _open(
        AgentWorkbenchScreen(
          runtime: widget.repository.agent,
          initialDraft: text,
        ),
      );
    }
  }

  void _archive() => _open(
    Builder(
      builder: (archiveContext) => ArchiveScreen(
        repository: widget.repository,
        onLookup: () {
          if (ModalRoute.of(archiveContext)?.isCurrent == false) return;
          Navigator.of(archiveContext).push<void>(
            MaterialPageRoute(
              builder: (_) => CompanionScreen(
                repository: widget.repository,
                lookupOnly: true,
              ),
            ),
          );
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.tool,
      appBar: tianlaiSectionBar(
        context,
        "我的",
        actions: [
          IconButton(
            tooltip: '本机查找',
            onPressed: () => _open(
              CompanionScreen(repository: widget.repository, lookupOnly: true),
            ),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          final tokens = context.tianlai;
          final text = Theme.of(context).textTheme;
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FutureBuilder(
                    future: _summary,
                    builder: (context, snapshot) {
                      final data = snapshot.data;
                      final wide =
                          MediaQuery.textScalerOf(context).scale(16) < 21 &&
                          MediaQuery.sizeOf(context).width >= 360;
                      final entries = [
                        _ShelfLink(
                          title: widget.repository.profile.albumTitle,
                          asset: TianlaiVisualAssets.objectGrowthAlbum,
                          count: data == null ? '—' : '${data.photos} 张',
                          onTap: () =>
                              _open(AlbumScreen(repository: widget.repository)),
                        ),
                        _ShelfLink(
                          title: '全部手札记录',
                          asset: TianlaiVisualAssets.objectVoiceJournal,
                          count: data == null ? '—' : '${data.notes} 篇',
                          onTap: () => _open(
                            RecordsScreen(repository: widget.repository),
                          ),
                        ),
                      ];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            onTap: () => _open(
                              SyncAccountScreen(repository: widget.repository),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Row(
                                children: [
                                  if (wide) ...[
                                    Icon(
                                      Icons.account_circle_outlined,
                                      size: 38,
                                      color: tokens.accentText,
                                    ),
                                    const SizedBox(width: 12),
                                  ],
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('账号与同步', style: text.titleLarge),
                                        const SizedBox(height: 4),
                                        Text(
                                          data?.account ??
                                              (snapshot.hasError
                                                  ? '读取失败，点此查看账号'
                                                  : '正在读取本机状态…'),
                                          style: text.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const TianlaiRule(),
                          if (wide)
                            Row(
                              children: [
                                Expanded(child: entries.first),
                                Container(
                                  width: 1,
                                  height: 40,
                                  color: tokens.line,
                                ),
                                Expanded(child: entries.last),
                              ],
                            )
                          else
                            ...entries,
                          const TianlaiRule(),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  _SectionLabel('陪伴'),
                  Column(
                    children: [
                      _ToolRow(
                        icon: Icons.person_outline_rounded,
                        title: '称呼与相册',
                        subtitle: '设置称呼、相册名称、未来读者和回复详略',
                        onTap: () => _open(
                          PersonalProfileScreen(repository: widget.repository),
                        ),
                      ),
                      _ToolRow(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: '对话与语音',
                        subtitle: '设置在线服务，查看资料去向',
                        onTap: () => _open(
                          AiConfigScreen(repository: widget.repository),
                        ),
                      ),
                      _ToolRow(
                        icon: Icons.graphic_eq_rounded,
                        title: '熟悉的声音与音色',
                        subtitle: '收藏原声，管理合成音色',
                        onTap: () =>
                            _open(VoiceScreen(repository: widget.repository)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _SectionLabel('资料与隐私'),
                  Column(
                    children: [
                      _ToolRow(
                        icon: Icons.apps_rounded,
                        title: '连接应用',
                        subtitle: '日历、短信、联系人、健康与更多应用',
                        onTap: _apps,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _SectionLabel('记录与设置'),
                  Column(
                    children: [
                      _ToolRow(
                        icon: Icons.inventory_2_outlined,
                        title: '备份与找回记录',
                        subtitle: '换手机、保存副本或预览留给未来的内容',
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
                            horizontal: 0,
                            vertical: 4,
                          ),
                          secondary: Icon(
                            Icons.motion_photos_off_outlined,
                            color: tokens.accentText,
                          ),
                          title: Text('减少动态效果', style: text.titleMedium),
                          subtitle: Text(
                            '暂停光球和唱片动画',
                            style: text.bodySmall?.copyWith(
                              color: tokens.muted,
                            ),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        header: true,
        child: Text(label, style: Theme.of(context).textTheme.titleLarge),
      ),
    );
  }
}

class _ShelfLink extends StatelessWidget {
  const _ShelfLink({
    required this.title,
    required this.asset,
    required this.count,
    required this.onTap,
  });
  final String title, asset, count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Image.asset(
              asset,
              width: 54,
              height: 54,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium),
                  Text(count, style: numerals(text.bodySmall!)),
                ],
              ),
            ),
          ],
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
    contentPadding: EdgeInsets.zero,
    minLeadingWidth: 24,
    horizontalTitleGap: 12,
    minTileHeight: 64,
    leading: MediaQuery.textScalerOf(context).scale(16) > 22
        ? null
        : Icon(icon, size: 22, color: context.tianlai.accentText),
    title: Text(title, style: Theme.of(context).textTheme.titleMedium),
    subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
    onTap: onTap,
  );
}
