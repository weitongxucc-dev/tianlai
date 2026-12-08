import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../album/album_screen.dart';
import '../album/album_store.dart';
import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/growth_fragment_editor.dart';
import '../records/record_repository.dart';
import '../ui/acoustic_icon.dart';
import '../ui/app_theme.dart';
import '../voice/voice_screen.dart';
import '../agent/agent_workbench_screen.dart';
import 'archive_screen.dart';
import 'companion_controller.dart';
import 'memory_screen.dart';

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

const _companionTokens = TianlaiThemeTokens(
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

class CompanionScreen extends StatefulWidget {
  const CompanionScreen({super.key, required this.repository, this.now});

  final RecordRepository repository;

  /// 测试可注入固定时间；正常运行时使用本机当前时间。
  final DateTime Function()? now;

  @override
  State<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends State<CompanionScreen> {
  late final CompanionController _controller;
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  late Future<CompanionData> _content;
  String _category = '全部';
  ({CompanionRecordRange records, CompanionPhotoRange photos, String category})?
  _browseFilters;
  final Set<String> _deferredLeadIds = <String>{};
  final Set<String> _closedLeadIds = <String>{};

  @override
  void initState() {
    super.initState();
    _controller = CompanionController(widget.repository, now: widget.now);
    _content = _controller.load();
    widget.repository.addListener(_reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _reload() {
    _content = _controller.load();
    if (mounted) setState(() {});
  }

  void _setQuery(String value) {
    final filters = _browseFilters;
    final starting = !_controller.hasQuery && value.trim().isNotEmpty;
    if (starting) {
      _browseFilters = (
        records: _controller.recordRange,
        photos: _controller.photoRange,
        category: _category,
      );
      _controller.recordRange = CompanionRecordRange.all;
      _controller.photoRange = CompanionPhotoRange.all;
      _category = '全部';
    } else if (value.trim().isEmpty && filters != null) {
      _controller.recordRange = filters.records;
      _controller.photoRange = filters.photos;
      _category = filters.category;
      _browseFilters = null;
    }
    _controller.query = value;
    _reload();
  }

  void _clearQuery() {
    _search.clear();
    _setQuery('');
  }

  void _setRecordRange(CompanionRecordRange value) {
    _controller.recordRange = value;
    _reload();
  }

  void _setPhotoRange(CompanionPhotoRange value) {
    _controller.photoRange = value;
    _reload();
  }

  Future<void> _openRecord(RecordEntry entry) async {
    _searchFocus.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            RecordDetail(repository: widget.repository, entryId: entry.id),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openPhoto(AlbumPhoto photo) async {
    _searchFocus.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            AlbumPhotoDetail(repository: widget.repository, photoId: photo.id),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openArchive() async {
    _searchFocus.unfocus();
    final findOnDevice = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ArchiveScreen(repository: widget.repository),
      ),
    );
    if (mounted && findOnDevice == true) _searchFocus.requestFocus();
  }

  Future<void> _createRecord() async {
    final result = await openGrowthFragmentEditor(context, widget.repository);
    if (result != null && mounted) await _openRecord(result);
  }

  Future<void> _openAlbum() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AlbumScreen(repository: widget.repository),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openVoices() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => VoiceScreen(repository: widget.repository),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _revisit() async {
    final today = (widget.now ?? DateTime.now)();
    final day = DateTime(today.year - 1, today.month, today.day);
    try {
      final matches = await widget.repository.recordsInRange(
        from: day,
        until: DateTime(day.year, day.month, day.day + 1),
      );
      if (!mounted) return;
      if (matches.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('去年今日没有留下记录')));
        return;
      }
      await _openRecord(matches.first);
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final companionTheme = baseTheme.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: Colors.transparent,
      colorScheme: baseTheme.colorScheme.copyWith(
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
      textTheme: baseTheme.textTheme.apply(
        bodyColor: _blueHourInk,
        displayColor: _blueHourInk,
      ),
      extensions: const [_companionTokens],
      appBarTheme: baseTheme.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        foregroundColor: _blueHourInk,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        surfaceTintColor: Colors.transparent,
        titleTextStyle: baseTheme.textTheme.headlineSmall?.copyWith(
          color: _blueHourInk,
        ),
        iconTheme: const IconThemeData(color: _blueHourInk),
        actionsIconTheme: const IconThemeData(color: _blueHourInk),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          backgroundColor: _blueHourPrimary,
          foregroundColor: _blueHourSurface,
          shape: const RoundedRectangleBorder(
            borderRadius: TianlaiRadii.control,
          ),
        ),
      ),
      inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
        hintStyle: baseTheme.textTheme.bodyMedium?.copyWith(
          color: _blueHourMuted,
        ),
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
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: companionTheme,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_blueHourTop, _blueHourSurface, _blueHourDusk],
              stops: [0, .48, 1],
            ),
          ),
          child: Scaffold(
            appBar: AppBar(
              title: const Text('陪伴'),
              actions: [
                IconButton(
                  tooltip: '搜索与备份恢复',
                  icon: const AcousticIcon(AcousticGlyph.settings),
                  onPressed: _openArchive,
                ),
                IconButton(
                  tooltip: '陪伴记忆',
                  icon: const Icon(Icons.bookmark_outline),
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          MemoryScreen(repository: widget.repository),
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('companion-voices'),
                  onPressed: _openVoices,
                  tooltip: '声音管理',
                  icon: const AcousticIcon(AcousticGlyph.voice),
                ),
              ],
            ),
            body: SafeArea(
              child: FutureBuilder<CompanionData>(
                future: _content,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return LoadFailure(
                      error: snapshot.error!,
                      onRetry: _reload,
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final data = snapshot.requireData;
                  final searching =
                      snapshot.connectionState != ConnectionState.done &&
                      (_controller.hasQuery || data.hasQuery);
                  return _contentView(data, searching: searching);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _contentView(CompanionData data, {required bool searching}) {
    final hasQuery = _controller.hasQuery;
    final recordTitle = hasQuery ? '记录结果' : '最近记录';
    final photoTitle = hasQuery ? '照片结果' : '最近照片';
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _agentWorkbenchIntro(data.agent),
                const SizedBox(height: 16),
                if (!hasQuery) ...[
                  _todayLeads(data.agent, data.deferredLeadIds),
                  const SizedBox(height: 20),
                  _greeting(data.greeting),
                  const SizedBox(height: 18),
                ],
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: TextField(
                    key: const Key('companion-search'),
                    controller: _search,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: _setQuery,
                    decoration: InputDecoration(
                      hintText: '找记录、找照片',
                      enabledBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: context.tianlai.line),
                      ),
                      focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: context.tianlai.ink),
                      ),
                      prefixIcon: const Padding(
                        padding: EdgeInsets.all(13),
                        child: AcousticIcon(AcousticGlyph.search, size: 20),
                      ),
                      suffixIcon: _controller.hasQuery
                          ? IconButton(
                              key: const Key('companion-clear-search'),
                              onPressed: _clearQuery,
                              tooltip: '清除关键词',
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          sliver: SliverToBoxAdapter(
            child: _categoryIndex(
              hasQuery
                  ? const ['全部', '记录', '照片']
                  : const ['全部', '记录', '照片', '进行中'],
              hasQuery,
            ),
          ),
        ),
        if (searching)
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 0),
            sliver: SliverToBoxAdapter(
              child: LinearProgressIndicator(semanticsLabel: '正在查找'),
            ),
          ),
        if (!searching && (_category == '全部' || _category == '最近记录')) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            sliver: SliverToBoxAdapter(
              child: _sectionHeader(
                recordTitle,
                data.records.length,
                '条',
                trailing: _rangeMenu<CompanionRecordRange>(
                  values: CompanionRecordRange.values,
                  selected: _controller.recordRange,
                  label: (value) => value.label,
                  keyPrefix: 'companion-record-range',
                  onSelected: _setRecordRange,
                ),
              ),
            ),
          ),
          if (data.records.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(child: _recordEmpty(data)),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.separated(
                itemCount: data.records.length,
                itemBuilder: (context, index) =>
                    _recordCard(data.records[index], data.query),
                separatorBuilder: (_, _) => const SizedBox(height: 10),
              ),
            ),
        ],
        if (!searching && (_category == '全部' || _category == '最近照片')) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            sliver: SliverToBoxAdapter(
              child: _sectionHeader(
                photoTitle,
                data.photos.length,
                '张',
                trailing: _rangeMenu<CompanionPhotoRange>(
                  values: CompanionPhotoRange.values,
                  selected: _controller.photoRange,
                  label: (value) => value.label,
                  keyPrefix: 'companion-photo-range',
                  onSelected: _setPhotoRange,
                ),
              ),
            ),
          ),
          if (data.photos.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(child: _photoEmpty(data)),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.separated(
                itemCount: data.photos.length,
                itemBuilder: (context, index) => _photoCard(data.photos[index]),
                separatorBuilder: (_, _) => const SizedBox(height: 10),
              ),
            ),
        ],
        if (_category == '进行中')
          SliverPadding(
            padding: const EdgeInsets.all(20),
            sliver: SliverToBoxAdapter(
              child: FutureBuilder(
                future: widget.repository.database.query(
                  'ai_jobs',
                  where: "status IN ('running','waiting','paused')",
                  orderBy: 'updated_at DESC',
                ),
                builder: (context, s) {
                  if (s.hasError) {
                    return LoadFailure(error: s.error!, onRetry: _reload);
                  }
                  if (!s.hasData) return const LinearProgressIndicator();
                  final jobs = s.requireData;
                  return jobs.isEmpty
                      ? const Text('没有进行中的任务')
                      : Column(
                          children: [
                            for (final job in jobs)
                              ListTile(
                                title: Text(
                                  job['kind'] == 'transcription'
                                      ? '原音转写'
                                      : '文本润色',
                                ),
                                subtitle: Text(
                                  job['status'] == 'paused' ? '已暂停' : '进行中',
                                ),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => RecordDetail(
                                      repository: widget.repository,
                                      entryId: job['entry_id'] as String,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                },
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }

  Widget _agentWorkbenchIntro(CompanionAgentData agent) {
    final text = Theme.of(context).textTheme;
    final status = agent.hasFailedMessage
        ? '上一轮处理失败 · 可回到工作台重试'
        : agent.providerConfigured
        ? '${agent.providerName} 已配置 · 本地资料可用'
        : '本地模式 · AI 未配置';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('陪伴工作台', style: text.headlineSmall),
        const SizedBox(height: 4),
        Text(
          '今天可以继续的事，都会标明依据和下一步。',
          style: text.bodyMedium?.copyWith(color: context.tianlai.muted),
        ),
        const SizedBox(height: 10),
        Text(
          status,
          key: const Key('companion-agent-status'),
          style: text.labelMedium?.copyWith(
            color: agent.hasFailedMessage
                ? context.tianlai.accentText
                : context.tianlai.signal,
          ),
        ),
      ],
    );
  }

  Widget _todayLeads(
    CompanionAgentData agent,
    Set<String> deferredLeadIds,
  ) {
    final leads = agent.leads
        .where(
          (lead) =>
              !_deferredLeadIds.contains(lead.id) &&
              !deferredLeadIds.contains(lead.id) &&
              !_closedLeadIds.contains(lead.id),
        )
        .toList();
    if (leads.isEmpty) {
      return DecoratedBox(
        key: const Key('companion-leads-empty'),
        decoration: BoxDecoration(
          color: _blueHourRaised,
          border: Border.all(color: _blueHourLine),
          borderRadius: const BorderRadius.all(Radius.circular(16)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('今天还没有可核对的线索'),
              const SizedBox(height: 6),
              Text(
                '先留下文字或语音，之后再由 Agent 根据真实资料整理。',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: context.tianlai.muted),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('companion-capture-empty'),
                onPressed: _createRecord,
                child: const Text('留下今天'),
              ),
            ],
          ),
        ),
      );
    }
    return DecoratedBox(
      key: const Key('companion-today-leads'),
      decoration: BoxDecoration(
        color: _blueHourRaised,
        border: Border.all(color: _blueHourLine),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Column(
        children: [
          for (var index = 0; index < leads.length; index++) ...[
            if (index > 0) const TianlaiRule(),
            _lead(leads[index]),
          ],
        ],
      ),
    );
  }

  Widget _lead(CompanionLead lead) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(lead.title, style: text.titleLarge)),
              const SizedBox(width: 12),
              Text(
                lead.statusLabel,
                style: text.labelMedium?.copyWith(
                  color: context.tianlai.accentText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(lead.summary, style: text.bodyLarge),
          const SizedBox(height: 10),
          Text(
            '${lead.sourceLabel} · ${dateLabel(lead.updatedAt)}',
            style: text.bodySmall?.copyWith(color: context.tianlai.muted),
          ),
          const SizedBox(height: 4),
          Text(
            lead.evidenceLabel,
            style: text.bodySmall?.copyWith(color: context.tianlai.muted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final action in lead.actions)
                TextButton(
                  key: ValueKey('companion-lead:${lead.id}:${action.name}'),
                  onPressed: () => _leadAction(lead, action),
                  child: Text(_leadActionLabel(action)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _leadActionLabel(CompanionLeadAction action) => switch (action) {
    CompanionLeadAction.viewEvidence => '查看依据',
    CompanionLeadAction.continueWork => '打开工作台',
    CompanionLeadAction.capture => '留下片段',
    CompanionLeadAction.confirm => '确认',
    CompanionLeadAction.defer => '稍后',
    CompanionLeadAction.close => '关闭',
  };

  Future<void> _leadAction(
    CompanionLead lead,
    CompanionLeadAction action,
  ) async {
    try {
      switch (action) {
        case CompanionLeadAction.viewEvidence:
          if (lead.sourceId != null) {
            await _openRecordById(lead.sourceId!);
          } else if (lead.photoId != null) {
            await _openPhotoById(lead.photoId!);
          } else {
            await _openAgentWorkbench();
          }
        case CompanionLeadAction.continueWork:
          await _openAgentWorkbench();
        case CompanionLeadAction.capture:
          await _createRecord();
        case CompanionLeadAction.confirm:
          if (lead.memoryProposalId != null) {
            await widget.repository.agent.confirmMemory(lead.memoryProposalId!);
            if (mounted) _reload();
          }
        case CompanionLeadAction.defer:
          if (lead.taskId != null) {
            await widget.repository.agent.pauseTask(lead.taskId!);
            if (mounted) {
              setState(() => _deferredLeadIds.add(lead.id));
              _reload();
            }
          } else {
            await widget.repository.deferCompanionLead(
              lead.id,
              (widget.now ?? DateTime.now)(),
            );
            if (mounted) setState(() => _deferredLeadIds.add(lead.id));
          }
        case CompanionLeadAction.close:
          if (lead.taskId != null) {
            await widget.repository.agent.cancelTask(lead.taskId!);
            if (mounted) _reload();
          } else if (lead.memoryProposalId != null) {
            await widget.repository.agent.rejectMemory(lead.memoryProposalId!);
            if (mounted) _reload();
          } else if (mounted) {
            setState(() => _closedLeadIds.add(lead.id));
          }
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _openAgentWorkbench() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AgentWorkbenchScreen(runtime: widget.repository.agent),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openRecordById(String id) async {
    _searchFocus.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            RecordDetail(repository: widget.repository, entryId: id),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openPhotoById(String id) async {
    _searchFocus.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            AlbumPhotoDetail(repository: widget.repository, photoId: id),
      ),
    );
    if (mounted) _reload();
  }

  Widget _greeting(CompanionGreeting greeting) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '把今天留下来',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: context.tianlai.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '把今天留给以后',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.tianlai.muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    greeting.text,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ClipRRect(
              borderRadius: TianlaiRadii.small,
              child: Image.asset(
                'assets/editorial/cassette.webp',
                width: 76,
                height: 64,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TianlaiRule(),
        const SizedBox(height: 4),
        Text('下一步', style: Theme.of(context).textTheme.labelSmall),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      AgentWorkbenchScreen(runtime: widget.repository.agent),
                ),
              ),
              child: const Text('接着聊'),
            ),
            TextButton(onPressed: _revisit, child: const Text('去年今日')),
          ],
        ),
        if (greeting.action == CompanionGreetingAction.createRecord) ...[
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('companion-create-record'),
            onPressed: _createRecord,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('写下今天'),
          ),
        ] else if (greeting.action == CompanionGreetingAction.openAlbum) ...[
          const SizedBox(height: 4),
          TextButton(
            key: const Key('companion-open-album'),
            onPressed: _openAlbum,
            child: const Text('去相册添加照片'),
          ),
        ],
      ],
    ),
  );

  Widget _rangeMenu<T extends Enum>({
    required List<T> values,
    required T selected,
    required String Function(T) label,
    required String keyPrefix,
    required ValueChanged<T> onSelected,
  }) => TextButton.icon(
    key: Key('$keyPrefix-menu'),
    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    onPressed: () async {
      final choice = await showModalBottomSheet<T>(
        context: context,
        builder: (sheetContext) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final value in values)
                ListTile(
                  key: Key('$keyPrefix-${value.name}'),
                  title: Text(label(value)),
                  selected: value == selected,
                  trailing: value == selected ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(sheetContext, value),
                ),
            ],
          ),
        ),
      );
      if (mounted && choice != null && choice != selected) onSelected(choice);
    },
    icon: const Icon(Icons.expand_more, size: 18),
    label: Text(label(selected)),
  );

  Widget _categoryIndex(List<String> labels, bool hasQuery) {
    final selected = hasQuery
        ? switch (_category) {
            '最近记录' => '记录',
            '最近照片' => '照片',
            _ => _category,
          }
        : _category;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) Text(' · ', style: Theme.of(context).textTheme.bodySmall),
          InkWell(
            onTap: () {
              _category = switch (labels[i]) {
                '记录' => '最近记录',
                '照片' => '最近照片',
                _ => labels[i],
              };
              _reload();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
              child: Text(
                labels[i],
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: labels[i] == selected
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: labels[i] == selected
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

  Widget _sectionHeader(
    String title,
    int count,
    String unit, {
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Text(
          '$count $unit',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _recordCard(RecordEntry entry, String query) {
    final term = query.trim().toLowerCase();
    final ownText = '${entry.title}\n${entry.body}'.toLowerCase();
    final matchedInAddition =
        term.isNotEmpty && !ownText.contains(term) && entry.additionCount > 0;
    final summary = entry.body.trim().replaceAll(RegExp(r'\s+'), ' ');
    final showSummary = summary.isNotEmpty && summary != entry.displayTitle;
    return InkWell(
      key: ValueKey('companion-record:${entry.id}'),
      onTap: () => _openRecord(entry),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  dateLabel(entry.createdAt),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (!entry.allowAi)
                  Text(
                    '已排除 AI',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.tianlai.muted,
                    ),
                  ),
                if (!entry.forXiaotong)
                  Text(
                    '私密',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.tianlai.muted,
                    ),
                  ),
                if (matchedInAddition)
                  Text(
                    '补充中提到「${query.trim()}」',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.tianlai.muted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              entry.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (showSummary)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: context.tianlai.muted,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            TianlaiRule(),
          ],
        ),
      ),
    );
  }

  Widget _photoCard(AlbumPhotoHit hit) {
    final photo = hit.photo;
    final note = _oneLine(hit.noteMatch);
    final record = _oneLine(hit.recordMatch);
    final contextText = note != null
        ? '补充：$note'
        : record != null
        ? '关联记录：$record'
        : hit.noteCount > 0
        ? '${hit.noteCount} 条文字补充'
        : null;
    return InkWell(
      key: ValueKey('companion-photo:${photo.id}'),
      onTap: () => _openPhoto(photo),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: TianlaiRadii.small,
              child: SizedBox(
                width: 64,
                height: 64,
                child: Image.file(
                  File(photo.media.path),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: context.tianlai.surfaceSunken,
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: context.tianlai.muted,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateLabel(photo.capturedAt),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (contextText != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      contextText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recordEmpty(CompanionData data) {
    if (data.hasQuery) {
      final all = _controller.recordRange == CompanionRecordRange.all;
      return _emptySection(
        icon: Icons.search_off_outlined,
        title: all ? '没有找到相关记录' : '这个时间范围没有匹配的记录',
        actionLabel: all ? '清除关键词' : '搜索全部时间',
        onAction: all
            ? _clearQuery
            : () => _setRecordRange(CompanionRecordRange.all),
      );
    }
    if (_controller.recordRange != CompanionRecordRange.all) {
      return _emptySection(
        icon: Icons.event_busy_outlined,
        title: '这段时间没有记录',
        actionLabel: '查看全部时间',
        onAction: () => _setRecordRange(CompanionRecordRange.all),
      );
    }
    return _emptySection(
      icon: Icons.notes_outlined,
      title: '还没有记录',
      actionLabel: '写下一条',
      onAction: _createRecord,
    );
  }

  Widget _photoEmpty(CompanionData data) {
    if (data.hasQuery) {
      final all = _controller.photoRange == CompanionPhotoRange.all;
      return _emptySection(
        icon: Icons.search_off_outlined,
        title: all ? '没有找到相关照片' : '这个时间范围没有匹配的照片',
        actionLabel: all ? '清除关键词' : '搜索全部时间',
        onAction: all
            ? _clearQuery
            : () => _setPhotoRange(CompanionPhotoRange.all),
      );
    }
    if (_controller.photoRange != CompanionPhotoRange.all) {
      return _emptySection(
        icon: Icons.image_not_supported_outlined,
        title: '这段时间没有照片',
        actionLabel: '查看全部时间',
        onAction: () => _setPhotoRange(CompanionPhotoRange.all),
      );
    }
    return _emptySection(
      icon: Icons.photo_library_outlined,
      title: '相册还没有照片',
      actionLabel: '去相册',
      onAction: _openAlbum,
    );
  }

  Widget _emptySection({
    required IconData icon,
    required String title,
    required String actionLabel,
    required VoidCallback onAction,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TianlaiRule(),
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 2),
        TextButton(onPressed: onAction, child: Text(actionLabel)),
      ],
    ),
  );

  String? _oneLine(String? value) {
    if (value == null) return null;
    final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? null : text;
  }
}
