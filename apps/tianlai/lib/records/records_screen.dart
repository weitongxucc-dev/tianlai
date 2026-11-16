import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

import '../export/backup_device.dart';
import '../export/local_backup.dart';
import '../ai/ai_config_screen.dart';
import '../sync/sync_account_screen.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import '../recording/recording_screen.dart';
import 'record.dart';
import 'record_calendar.dart';
import 'record_detail.dart';
import 'record_editor.dart';
import 'record_repository.dart';

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    super.key,
    required this.repository,
    this.song,
    this.onShowAll,
    this.embedded = false,
  });
  final RecordRepository repository;
  final SongSnapshot? song;
  final VoidCallback? onShowAll;

  /// 嵌在播放器分页里时不再叠一层 AppBar，只保留右上角动作。
  final bool embedded;
  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  late Future<List<RecordEntry>> _entries;
  String _search = '';
  DateTime? _dateFilter;
  @override
  void initState() {
    super.initState();
    _reload();
    widget.repository.addListener(_reload);
  }

  @override
  void didUpdateWidget(covariant RecordsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.song?.id != oldWidget.song?.id) _reload();
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  void _reload() => setState(() {
    _entries = widget.repository.list(
      songId: widget.song?.id,
      search: _search,
      date: _dateFilter,
    );
  });

  void _clearDate() {
    if (_dateFilter == null) return;
    _dateFilter = null;
    _reload();
  }

  Future<void> _openCalendar() async {
    final result = await showRecordCalendar(
      context,
      repository: widget.repository,
      songId: widget.song?.id,
      search: _search,
      initialMonth: _dateFilter ?? DateTime.now(),
      selectedDate: _dateFilter,
    );
    if (result == null || !mounted) return;
    _dateFilter = result.date;
    _reload();
  }

  Future<void> _open(RecordEntry entry) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          RecordDetail(repository: widget.repository, entryId: entry.id),
    ),
  );

  Future<void> _create() async {
    final result = await openRecordEditor(
      context,
      widget.repository,
      song: widget.song,
    );
    if (result != null && mounted) await _open(result);
  }

  Future<void> _record() async {
    final result = await openRecording(
      context,
      widget.repository,
      song: widget.song,
    );
    if (result != null && mounted) await _open(result);
  }

  Future<void> _drafts() async {
    try {
      final drafts = await widget.repository.listDrafts();
      if (!mounted) return;
      final selected = await showModalBottomSheet<RecordDraft>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .65,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    '本机草稿',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (drafts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 32),
                    child: Text('还没有未完成的草稿。'),
                  ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final draft in drafts)
                        ListTile(
                          leading: const Icon(Icons.edit_note),
                          title: Text(
                            draft.title.isNotEmpty
                                ? draft.title
                                : draft.body.isNotEmpty
                                ? draft.body.split('\n').first
                                : '未命名草稿',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(switch (draft.kind) {
                            DraftKind.create =>
                              draft.scope.startsWith('share:')
                                  ? '来自系统分享'
                                  : draft.song == null
                                  ? '新记录'
                                  : '关联 ${draft.song!.title}',
                            DraftKind.append => '卡片补充',
                            DraftKind.edit => '编辑修订',
                          }),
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
      if (selected == null || !mounted) return;
      final result = await openRecordEditor(
        context,
        widget.repository,
        recoveredDraft: selected,
      );
      if (result != null && mounted) {
        final root = result.parentId == null
            ? result
            : await widget.repository.get(result.parentId!);
        if (mounted) await _open(root);
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _exportBackup() async {
    try {
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
        ':',
        '-',
      );
      final target = File(
        path.join(
          widget.repository.supportDirectory.path,
          'exports',
          'tianlai-$stamp.zip',
        ),
      );
      final result = await LocalBackupStore(widget.repository).exportTo(target);
      final saved = await BackupDevice.saveExport(
        result.file.path,
        path.basename(result.file.path),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? '已导出本机资料（${result.bytes} 字节）'
                : '已生成本机导出包：${result.file.path}',
          ),
          duration: const Duration(seconds: 8),
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _importBackup() async {
    try {
      final selected = await BackupDevice.pickImport();
      if (selected == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('恢复本机资料？'),
          content: const Text(
            '这会替换当前记录、补充、修订、附件、原音和歌曲关联。导出包会先完整校验；相同导出包重复恢复不会重复建卡。',
          ),
          actions: [
            DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认恢复'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final result = await LocalBackupStore(
        widget.repository,
      ).importFrom(File(selected));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.skipped ? '这份导出包已经恢复过，未重复建卡。' : '本机资料已恢复。'),
          duration: const Duration(seconds: 6),
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  List<Widget> _actions(BuildContext context) => [
    if (widget.onShowAll != null)
      IconButton(
        onPressed: widget.onShowAll,
        tooltip: '查看全部记录',
        icon: const Icon(Icons.unfold_more_rounded),
      ),
    // 播放器内的歌曲记录面板保持原样，只在独立的记录页提供日期浏览。
    if (widget.song == null)
      IconButton(
        key: const Key('record-calendar'),
        onPressed: _openCalendar,
        tooltip: '按日期浏览',
        icon: const Icon(Icons.calendar_month_outlined),
      ),
    PopupMenuButton<String>(
      onSelected: (value) => switch (value) {
        'audio' => openRecordingDrafts(context, widget.repository),
        'export' => _exportBackup(),
        'import' => _importBackup(),
        'ai-config' => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => AiConfigScreen(repository: widget.repository),
          ),
        ),
        'account' => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => SyncAccountScreen(repository: widget.repository),
          ),
        ),
        _ => _drafts(),
      },
      tooltip: '查看草稿',
      icon: const Icon(Icons.drafts_outlined),
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'text', child: Text('文字与确认草稿')),
        const PopupMenuItem(value: 'audio', child: Text('本机原音草稿')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'export', child: Text('导出本机资料')),
        PopupMenuItem(
          value: 'import',
          child: Text(
            '恢复本机资料',
            style: TextStyle(color: context.tianlai.accentText),
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'ai-config', child: Text('AI 配置')),
        const PopupMenuItem(value: 'account', child: Text('账号与同步')),
      ],
    ),
    IconButton(
      key: const Key('new-recording'),
      onPressed: _record,
      tooltip: '语音记录',
      icon: const Icon(Icons.mic_none_rounded),
    ),
    // 主记录页已有「新记录」FAB；播放器内的歌曲记录面板才需要顶部「+」。
    if (widget.onShowAll != null)
      IconButton(
        onPressed: _create,
        tooltip: '新建记录',
        icon: const Icon(Icons.add_rounded),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final body = SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!widget.embedded)
                  if (widget.song case final song?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        song.artist.isEmpty
                            ? song.title
                            : '${song.title} · ${song.artist}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                SizedBox(
                  height: 46,
                  child: TextField(
                    key: const Key('record-search'),
                    textAlignVertical: TextAlignVertical.center,
                    decoration: const InputDecoration(
                      hintText: '搜索记录与补充',
                      prefixIcon: Icon(Icons.search_rounded, size: 20),
                    ),
                    onChanged: (value) {
                      _search = value;
                      _reload();
                    },
                  ),
                ),
                if (_dateFilter case final date?)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: InputChip(
                              key: const Key('record-date-chip'),
                              avatar: const Icon(
                                Icons.event_outlined,
                                size: 15,
                              ),
                              label: Text(dateLabel(date)),
                              onDeleted: _clearDate,
                              deleteIcon: const Icon(Icons.close, size: 15),
                              deleteButtonTooltipMessage: '全部日期',
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('clear-record-date'),
                          onPressed: _clearDate,
                          child: const Text('全部'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<RecordEntry>>(
              future: _entries,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return LoadFailure(error: snapshot.error!, onRetry: _reload);
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.data!.isEmpty) {
                  // 播放器里的歌曲记录面板只有半屏高，大字号下空状态会超出
                  // 可用高度；改成空间够时居中、不够时滚动，避免裁掉按钮。
                  return LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight.isFinite
                              ? (constraints.maxHeight - 40).clamp(
                                  0,
                                  double.infinity,
                                )
                              : 0,
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _dateFilter != null
                                    ? Icons.event_busy_outlined
                                    : _search.isEmpty
                                    ? Icons.notes_outlined
                                    : Icons.search_off_outlined,
                                color: context.tianlai.muted,
                                size: 30,
                              ),
                              const SizedBox(height: 18),
                              Text(
                                _dateFilter != null
                                    ? (_search.isEmpty ? '这一天\n还没有记录' : '没有找到')
                                    : (_search.isEmpty
                                          ? '把今天，\n留在这里。'
                                          : '没有找到'),
                                textAlign: TextAlign.center,
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineLarge,
                              ),
                              if (_dateFilter case final date?) ...[
                                const SizedBox(height: 10),
                                Text(
                                  dateLabel(date),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 8),
                                TextButton(
                                  key: const Key('empty-clear-record-date'),
                                  onPressed: _clearDate,
                                  child: const Text('全部日期'),
                                ),
                              ] else if (_search.isEmpty) ...[
                                const SizedBox(height: 22),
                                FilledButton.icon(
                                  key: const Key('first-record'),
                                  onPressed: _create,
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('写下第一条'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  key: PageStorageKey(
                    'records:${widget.song?.id ?? 'all'}:'
                    '${_dateFilter?.millisecondsSinceEpoch ?? 'all'}',
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  itemCount: snapshot.data!.length,
                  separatorBuilder: (_, index) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final entry = snapshot.data![index];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _open(entry),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 18, 16, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      dateLabel(entry.createdAt),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    entry.forXiaotong
                                        ? Icons.bookmark_border
                                        : Icons.lock_outline,
                                    size: 14,
                                    color: context.tianlai.muted,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      entry.forXiaotong ? '留给小桐' : '私密',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                entry.displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              if (entry.title.isNotEmpty ||
                                  entry.body.contains('\n'))
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(
                                    entry.body,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: context.tianlai.muted,
                                      height: 1.8,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 14,
                                runSpacing: 6,
                                children: [
                                  if (entry.song case final song?)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.music_note_outlined,
                                          color: context.tianlai.muted,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            song.artist.isEmpty
                                                ? song.title
                                                : '${song.title} · ${song.artist}',
                                            style: TextStyle(
                                              color: context.tianlai.muted,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  if (entry.additionCount > 0)
                                    Text(
                                      '${entry.additionCount} 条补充',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  if (!entry.allowAi)
                                    Text(
                                      '已排除 AI',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
    if (widget.embedded) {
      return Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
              child: Row(
                children: [
                  const Expanded(child: SizedBox()),
                  ..._actions(context),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        // 记录页同时作为底部标签和播放器里的歌曲记录面板存在，两条路径都不需要
        // 自己的返回箭头；播放器里的返回会误关整个播放页。
        automaticallyImplyLeading: false,
        title: Text(widget.song == null ? '记录' : '歌曲记录'),
        actions: _actions(context),
      ),
      body: body,
      // 播放器内的歌曲记录面板地方小，顶部已有「+」、空状态卡也有入口；
      // 再叠一个 FAB 会盖住面板内容。
      floatingActionButton: widget.onShowAll == null
          ? FloatingActionButton.extended(
              key: const Key('new-record'),
              onPressed: _create,
              tooltip: '新建记录',
              icon: const Icon(Icons.edit_outlined),
              label: const Text('新记录'),
            )
          : null,
    );
  }
}
