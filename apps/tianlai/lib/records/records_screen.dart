import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tianlai_ui/tianlai_ui.dart';

import '../export/archive_actions.dart';
import '../ai/ai_config_screen.dart';
import '../sync/sync_account_screen.dart';
import '../ui/app_theme.dart';
import '../ui/empty_state.dart';
import '../recording/recording_screen.dart';
import 'record.dart';
import 'record_calendar.dart';
import 'record_detail.dart';
import 'record_editor.dart';
import 'record_repository.dart';

const _blueHourTop = Color(0xffdae2fc);
const _blueHourSurface = Color(0xfff1f3ff);
const _blueHourDusk = Color(0xffd7c3d3);
const _blueHourPrimary = Color(0xff1e2a5a);
const _blueHourPrimaryContainer = Color(0xff3e5a9a);
const _blueHourRaised = Color(0xeaffffff);
const _blueHourSunken = Color(0xffdae2fc);
const _blueHourInk = Color(0xff131b2e);
const _blueHourMuted = Color(0xff45464f);
const _blueHourLine = Color(0xffc6c5d0);

const _recordsTokens = TianlaiThemeTokens(
  surface: _blueHourSurface,
  surfaceRaised: _blueHourRaised,
  surfaceSunken: _blueHourSunken,
  ink: _blueHourInk,
  muted: _blueHourMuted,
  line: _blueHourLine,
  accent: _blueHourPrimary,
  accentSoft: Color(0xffd9e2ff),
  accentText: _blueHourPrimary,
  onAccent: _blueHourSurface,
  memory: _blueHourPrimaryContainer,
  signal: _blueHourPrimaryContainer,
  signalSoft: Color(0xffd9e2ff),
  player: Color(0xff0a1325),
  playerText: _blueHourSurface,
);

ThemeData _recordsTheme(ThemeData base) {
  final text = base.textTheme.apply(
    fontFamily: 'Noto Sans SC',
    bodyColor: _blueHourInk,
    displayColor: _blueHourInk,
  );
  return base.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    colorScheme: base.colorScheme.copyWith(
      primary: _blueHourPrimary,
      onPrimary: _blueHourSurface,
      primaryContainer: const Color(0xffd9e2ff),
      onPrimaryContainer: _blueHourPrimary,
      surface: _blueHourSurface,
      onSurface: _blueHourInk,
      surfaceContainerLowest: _blueHourSurface,
      surfaceContainerLow: _blueHourSurface,
      surfaceContainer: _blueHourSunken,
      surfaceContainerHigh: _blueHourRaised,
      surfaceContainerHighest: _blueHourRaised,
      onSurfaceVariant: _blueHourMuted,
      outline: _blueHourLine,
      outlineVariant: _blueHourLine,
    ),
    textTheme: text,
    extensions: const [_recordsTokens],
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: _blueHourInk,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      surfaceTintColor: Colors.transparent,
      iconTheme: const IconThemeData(color: _blueHourInk),
      actionsIconTheme: const IconThemeData(color: _blueHourInk),
    ),
    cardTheme: CardThemeData(
      color: _blueHourRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: _blueHourLine.withValues(alpha: .7)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: _blueHourPrimary,
        foregroundColor: _blueHourSurface,
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      ),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      hintStyle: text.bodyMedium?.copyWith(color: _blueHourMuted),
      prefixIconColor: _blueHourMuted,
      suffixIconColor: _blueHourMuted,
      enabledBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _blueHourLine),
      ),
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _blueHourPrimary, width: 1.2),
      ),
    ),
  );
}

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
  late Future<Set<DateTime>> _monthDays;
  String _search = '';
  DateTime? _dateFilter;
  String _category = '全部';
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
    _monthDays = widget.repository.recordedDaysInMonth(month: DateTime.now());
    _entries = widget.repository.list(
      songId: widget.song?.id,
      search: _search,
      date: _dateFilter,
      category: _category,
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
        'export' => exportArchive(context, widget.repository),
        'import' => restoreArchive(context, widget.repository),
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
      icon: const TianlaiIcon(TianlaiGlyph.mic, size: 24),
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
    final baseTheme = Theme.of(context);
    final standalone = !widget.embedded;
    final tokens = standalone ? _recordsTokens : context.tianlai;
    final text = standalone
        ? baseTheme.textTheme.apply(
            fontFamily: 'Noto Sans SC',
            bodyColor: _blueHourInk,
            displayColor: _blueHourInk,
          )
        : baseTheme.textTheme;
    final body = SafeArea(
      child: Column(
        children: [
          if (!widget.embedded)
            TianlaiPageHeader(
              overline: widget.song == null ? '只在此处' : '这首歌的记录',
              title: widget.song == null ? '记录' : '歌曲记录',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: _actions(context),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
              child: Row(
                children: [
                  const Expanded(child: SizedBox()),
                  ..._actions(context),
                ],
              ),
            ),
          if (!widget.embedded &&
              widget.song == null &&
              MediaQuery.viewInsetsOf(context).bottom == 0 &&
              MediaQuery.sizeOf(context).height > 650 &&
              MediaQuery.textScalerOf(context).scale(16) < 22)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  title: Text('声文节律', style: text.titleMedium),
                  subtitle: FutureBuilder<Set<DateTime>>(
                    future: _monthDays,
                    builder: (context, s) {
                      final now = DateTime.now();
                      return Semantics(
                        label: '${now.month}月有记录的日期 ${s.data?.length ?? 0} 天',
                        child: Wrap(
                          spacing: 3,
                          runSpacing: 3,
                          children: [
                            for (
                              var day = 1;
                              day <= DateTime(now.year, now.month + 1, 0).day;
                              day++
                            )
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color:
                                      s.data?.any((d) => d.day == day) == true
                                      ? tokens.accent
                                      : tokens.line,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  trailing: Image.asset(
                    'assets/editorial/microphone.webp',
                    width: 65,
                    height: 52,
                    fit: BoxFit.cover,
                  ),
                  onTap: _openCalendar,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
            child: TextField(
              key: const Key('record-search'),
              style: text.bodyMedium,
              decoration: const InputDecoration(
                hintText: '在记录里找',
                prefixIcon: Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: TianlaiIcon(TianlaiGlyph.search, size: 18),
                ),
                prefixIconConstraints: BoxConstraints(
                  minWidth: 28,
                  minHeight: 28,
                ),
              ),
              onChanged: (value) {
                _search = value;
                _reload();
              },
            ),
          ),
          if (!widget.embedded && widget.song == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
              child: _categoryIndex(),
            ),
          if (_dateFilter case final date?)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '日期 · ${dateLabel(date)}',
                      key: const Key('record-date-chip'),
                      style: text.labelLarge,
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
                  final filtered = _dateFilter != null;
                  if (_category != '全部' && !filtered) {
                    return Center(child: Text('没有符合「$_category」的记录'));
                  }
                  return EmptyState(
                    icon: filtered
                        ? Icons.event_busy_outlined
                        : _search.isEmpty
                        ? Icons.notes_outlined
                        : Icons.search_off_outlined,
                    title: filtered
                        ? (_search.isEmpty ? '这一天还没有记录' : '没有找到')
                        : (_search.isEmpty ? '还没有记录' : '没有找到'),
                    detail: switch (_dateFilter) {
                      final date? => Text(
                        dateLabel(date),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      null => null,
                    },
                    action: filtered
                        ? TextButton(
                            key: const Key('empty-clear-record-date'),
                            style: TextButton.styleFrom(
                              foregroundColor: context.tianlai.muted,
                            ),
                            onPressed: _clearDate,
                            child: const Text('全部日期'),
                          )
                        : _search.isEmpty
                        ? TextButton(
                            key: const Key('first-record'),
                            onPressed: _create,
                            child: const Text('写下第一条'),
                          )
                        : null,
                  );
                }
                return ListView.separated(
                  key: PageStorageKey(
                    'records:${widget.song?.id ?? 'all'}:'
                    '${_dateFilter?.millisecondsSinceEpoch ?? 'all'}',
                  ),
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                  itemCount: snapshot.data!.length,
                  separatorBuilder: (_, index) => const SizedBox.shrink(),
                  itemBuilder: (context, index) {
                    final entry = snapshot.data![index];
                    final day = entry.createdAt.toLocal();
                    final showYear = day.year != DateTime.now().year;
                    final time =
                        '${day.hour.toString().padLeft(2, '0')}:'
                        '${day.minute.toString().padLeft(2, '0')}';
                    final inlineDate =
                        MediaQuery.textScalerOf(context).scale(16) >= 20.8;
                    final content = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (entry.title.isNotEmpty)
                          Text(
                            entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleLarge,
                          ),
                        if (entry.body.trim().isNotEmpty) ...[
                          if (entry.title.isNotEmpty) const SizedBox(height: 6),
                          Text(
                            entry.body,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyLarge,
                          ),
                        ],
                        if (entry.mediaLabel case final label?)
                          Text(
                            [
                              label,
                              if (entry.mediaDetail?.isNotEmpty == true)
                                entry.mediaDetail!,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium,
                          ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 14,
                          runSpacing: 4,
                          children: [
                            Text(
                              entry.forXiaotong ? '留给小桐' : '私密',
                              style: text.labelSmall,
                            ),
                            if (entry.song case final song?)
                              Text(
                                song.artist.isEmpty
                                    ? song.title
                                    : '${song.title} · ${song.artist}',
                                style: text.labelSmall,
                              ),
                            if (entry.additionCount > 0)
                              Text(
                                '${entry.additionCount} 条补充',
                                style: text.labelSmall,
                              ),
                            if (!entry.allowAi)
                              Text('已排除 AI', style: text.labelSmall),
                          ],
                        ),
                      ],
                    );
                    return Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: InkWell(
                        onTap: () => _open(entry),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (inlineDate) ...[
                              Text(
                                '${dateLabel(day)} · $time',
                                style: text.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              content,
                            ] else
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 54,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${day.day}',
                                          style: text.headlineSmall,
                                        ),
                                        Text(
                                          showYear
                                              ? '${day.year}·${day.month}月'
                                              : '${day.month}月',
                                          style: text.labelSmall,
                                        ),
                                        Text(time, style: text.labelSmall),
                                      ],
                                    ),
                                  ),
                                  Expanded(child: content),
                                ],
                              ),
                            const SizedBox(height: 16),
                            Container(height: 1, color: tokens.line),
                          ],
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
      return Material(type: MaterialType.transparency, child: body);
    }
    final scaffold = Scaffold(
      // 刊头已经在 body 里排好；这里不再叠一层 AppBar。
      body: body,
      // 页脚动作条替代悬浮按钮：贴着内容底边，不浮在内容上。
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.surfaceRaised,
          border: Border(top: BorderSide(color: tokens.line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  TextButton(
                    key: const Key('new-record'),
                    onPressed: _create,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: tokens.ink,
                    ),
                    child: const Text('写一笔'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: _recordsTheme(baseTheme),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_blueHourTop, _blueHourSurface, _blueHourDusk],
              stops: [0, .48, 1],
            ),
          ),
          child: scaffold,
        ),
      ),
    );
  }

  Widget _categoryIndex() {
    const labels = ['全部', '有原音', '留给小桐', '关联歌曲'];
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) Text(' · ', style: Theme.of(context).textTheme.bodySmall),
          InkWell(
            onTap: () {
              _category = labels[i];
              _reload();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
              child: Text(
                labels[i],
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: _category == labels[i]
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: _category == labels[i]
                      ? context.tianlai.ink
                      : context.tianlai.muted,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
