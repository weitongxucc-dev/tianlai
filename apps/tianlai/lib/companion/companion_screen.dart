import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../agent/agent_companion_controls.dart';
import '../agent/agent_contract.dart';
import '../agent/agent_workbench_screen.dart';
import '../agent/daily_agenda.dart';
import '../agent/agenda_suggestion.dart';
import '../agent/follow_up_screen.dart';
import '../agent/follow_ups.dart';
import '../agent/weekly_steps.dart';
import '../album/album_screen.dart';
import '../album/album_store.dart';
import '../media/attachment_device.dart';
import '../media/original_audio_player.dart';
import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/growth_fragment_editor.dart';
import '../records/record_repository.dart';
import '../ui/acoustic_icon.dart';
import '../ui/app_theme.dart';
import '../voice/voice_screen.dart';
import '../share/shared_text.dart';
import 'archive_screen.dart';
import 'companion_controller.dart';
import 'companion_memory.dart';
import 'day_review.dart';
import 'companion_scenes.dart';
import 'memory_screen.dart';
import 'local_weather.dart';

class CompanionScreen extends StatefulWidget {
  const CompanionScreen({
    super.key,
    required this.repository,
    this.now,
    this.onMemory,
    this.lookupOnly = false,
    this.memoryQuery,
  }) : assert(memoryQuery == null || lookupOnly);

  final String? memoryQuery;

  final VoidCallback? onMemory;
  final bool lookupOnly;

  final RecordRepository repository;

  /// 测试可注入固定时间；正常运行时使用本机当前时间。
  final DateTime Function()? now;

  @override
  State<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends State<CompanionScreen>
    with WidgetsBindingObserver {
  LocalWeather? _weather;
  late DateTime _last;
  late final CompanionController _controller;
  late final Timer _dayClock;
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final _input = TextEditingController();
  VoidCallback? _detachShare;
  final _inputFocus = FocusNode();
  final _searchAnchor = GlobalKey();
  bool _openingConversation = false;
  AgentInputType _inputType = AgentInputType.text;
  late Future<CompanionResults> _content;
  String _category = '全部';
  CompanionRecordRange _audioRange = CompanionRecordRange.all;
  bool get _audioOnly => _category == '有原声';
  bool _returnToSearch = false;
  ({CompanionRecordRange records, CompanionPhotoRange photos, String category})?
  _browseFilters;
  final Set<String> _closedLeadIds = <String>{};

  @override
  void initState() {
    super.initState();
    _controller = CompanionController(widget.repository, now: widget.now);
    if (widget.memoryQuery case final query?) {
      _search.text = query;
      _controller.query = query;
      _controller.recordRange = CompanionRecordRange.all;
      _controller.photoRange = CompanionPhotoRange.all;
      _category = '记忆';
    }
    if (!widget.lookupOnly) {
      _detachShare = ShareDraftTargets.of(widget.repository).register((
        excerpt,
      ) {
        if (!mounted || _openingConversation) return false;
        final text = [
          _input.text,
          excerpt,
        ].where((s) => s.isNotEmpty).join('\n');
        _input.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
        _inputType = AgentInputType.text;
        return true;
      });
    }
    WidgetsBinding.instance.addObserver(this);
    _last = (widget.now ?? DateTime.now)();
    _dayClock = Timer.periodic(const Duration(minutes: 1), (_) => _checkTime());
    _content = _controller.load(lookupOnly: widget.lookupOnly);
    widget.repository.addListener(_reload);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.removeListener(_reload);
    _dayClock.cancel();
    _detachShare?.call();
    _search.dispose();
    _searchFocus.dispose();
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  String _landscape(DateTime time) => switch (time.hour) {
    >= 5 && < 11 => 'morning',
    >= 11 && < 18 => 'noon',
    _ => 'evening',
  };

  void _checkTime({bool resumed = false}) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused) {
      return;
    }
    final current = (widget.now ?? DateTime.now)();
    if (_weather?.fresh(current) == false) setState(() => _weather = null);
    if ((resumed &&
            !widget.lookupOnly &&
            !_controller.hasQuery &&
            !_audioOnly) ||
        !DateUtils.isSameDay(current, _last) ||
        _landscape(current) != _landscape(_last) ||
        timeOfDayGreeting(current) != timeOfDayGreeting(_last)) {
      _reload();
    }
    _last = current;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _weather != null) {
      setState(() => _weather = null);
    }
    if (state == AppLifecycleState.resumed) _checkTime(resumed: true);
  }

  void _openWeather() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => WeatherScreen(
          current: _weather,
          onWeather: (value) {
            if (mounted) setState(() => _weather = value);
          },
        ),
      ),
    );
  }

  void _reload() {
    _content = _controller.load(
      lookupOnly: widget.lookupOnly,
      audioRange: _audioOnly ? _audioRange : null,
    );
    if (mounted) setState(() {});
  }

  void _setQuery(String value) {
    final filters = _browseFilters;
    final starting = !_controller.hasQuery && value.trim().isNotEmpty;
    if (starting) {
      _returnToSearch = false;
      _browseFilters = (
        records: _controller.recordRange,
        photos: _controller.photoRange,
        category: _category,
      );
      _controller.recordRange = CompanionRecordRange.all;
      _controller.photoRange = CompanionPhotoRange.all;
      if (!_audioOnly) _category = '全部';
    } else if (value.trim().isEmpty && filters != null) {
      _returnToSearch = true;
      _controller.recordRange = filters.records;
      _controller.photoRange = filters.photos;
      if (!_audioOnly) {
        _category = filters.category == '有原声' ? '全部' : filters.category;
      }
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
    if (_audioOnly) {
      _audioRange = value;
    } else {
      _controller.recordRange = value;
    }
    _reload();
  }

  void _setPhotoRange(CompanionPhotoRange value) {
    _controller.photoRange = value;
    _reload();
  }

  Future<void> _openRecord(RecordEntry entry) async {
    await _openEntry(entry.id);
  }

  Future<void> _openAudio(CompanionAudio item, String title) async {
    _searchFocus.unfocus();
    Future<bool> available(String path, int bytes) async {
      final stat = await FileStat.stat(path);
      return stat.type == FileSystemEntityType.file &&
          stat.size == bytes &&
          bytes > 0;
    }

    const missing = RecordConflict('本机找不到完整的原声文件，仍可点标题查看原记录。');
    try {
      if (item.attachmentId case final id?) {
        final attachment = await widget.repository.attachments.get(id);
        if (!await available(attachment.path, attachment.bytes)) throw missing;
        if (mounted) await AttachmentDevice.open(attachment);
        return;
      }
      final recording = await widget.repository.recordings.get(
        item.recordingId!,
      );
      if (recording.segments.isEmpty) throw missing;
      for (final part in recording.segments) {
        if (!await available(part.path, part.bytes)) throw missing;
      }
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                OriginalAudioPlayer(recording: recording),
              ],
            ),
          ),
        ),
      );
    } on Exception catch (error) {
      if (!mounted) return;
      final message = error is RecordConflict || error is FileSystemException
          ? missing.message
          : '暂时打不开这段原声，仍可点标题查看原记录。';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _openMemory(CompanionMemory memory) async {
    try {
      final current = await CompanionMemoryStore(
        widget.repository.database,
      ).list(forModel: true, entryId: memory.source.id);
      if (!mounted) return;
      if (!current.contains(memory)) {
        _reload();
        throw const RecordConflict('这条记忆已变更或停用。');
      }
      await _openEntry(memory.source.id);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _openEntry(String id) async {
    _searchFocus.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            RecordDetail(repository: widget.repository, entryId: id),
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
    if (mounted && findOnDevice == true) _focusSearch();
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

  void _focusSearch() {
    _revealSearch();
    _searchFocus.requestFocus();
  }

  void _revealSearch() {
    final target = _searchAnchor.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: .15,
        duration: tianlaiMotionDuration(target),
      );
    }
  }

  Future<void> _dictate() async {
    final result = await openAgentVoice(context);
    if (!mounted || result == null) return;
    if (result.isEmpty) {
      _inputFocus.requestFocus();
      return;
    }
    _input.text = result;
    _inputType = AgentInputType.voice;
    await _openAgentWorkbench();
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    appBar: widget.lookupOnly
        ? tianlaiDetailBar(context, '本机查找')
        : tianlaiSectionBar(
            context,
            '陪伴',
            actions: [
              if (MediaQuery.textScalerOf(context).scale(14) > 18 ||
                  MediaQuery.sizeOf(context).width < 360)
                IconButton(
                  tooltip: '继续对话',
                  onPressed: _openAgentWorkbench,
                  icon: const Icon(Icons.forum_outlined),
                )
              else
                TextButton(
                  onPressed: _openAgentWorkbench,
                  child: const Text('继续对话'),
                ),
              IconButton(
                tooltip: '本机查找',
                icon: const Icon(Icons.search_rounded),
                onPressed: _focusSearch,
              ),
              IconButton(
                tooltip: '记忆与待确认提议',
                icon: const Icon(Icons.bookmark_outline_rounded),
                onPressed:
                    widget.onMemory ??
                    () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              MemoryScreen(repository: widget.repository),
                        ),
                      );
                      if (mounted) _reload();
                    },
              ),

              PopupMenuButton<String>(
                tooltip: '陪伴设置',
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (action) {
                  switch (action) {
                    case 'search':
                      _focusSearch();
                    case 'archive':
                      _openArchive();
                    case 'voice':
                      _openVoices();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'search', child: Text('本机查找')),
                  PopupMenuItem(value: 'archive', child: Text('查找与备份')),
                  PopupMenuItem(value: 'voice', child: Text('声音管理')),
                ],
              ),
            ],
          ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: FutureBuilder<CompanionResults>(
              future: _content,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return LoadFailure(error: snapshot.error!, onRetry: _reload);
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.requireData;
                if (_returnToSearch &&
                    snapshot.connectionState == ConnectionState.done &&
                    !data.hasQuery) {
                  _returnToSearch = false;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_controller.hasQuery) _revealSearch();
                  });
                }
                final searching =
                    snapshot.connectionState != ConnectionState.done &&
                    (_controller.hasQuery || data.hasQuery);
                return _contentView(
                  context,
                  data,
                  searching: searching,
                  refreshing: snapshot.connectionState != ConnectionState.done,
                );
              },
            ),
          ),
          if (!widget.lookupOnly)
            AgentComposer(
              controller: _input,
              focusNode: _inputFocus,
              onChanged: (_) => _inputType = AgentInputType.text,
              onCapture: () => openAgentCapture(context, widget.repository),
              onVoice: _dictate,
              onSend: () => _openAgentWorkbench(send: true),
            ),
        ],
      ),
    ),
  );

  Widget _contentView(
    BuildContext context,
    CompanionResults data, {
    required bool searching,
    required bool refreshing,
  }) {
    final hasQuery = _controller.hasQuery;
    searching = searching || _audioOnly != (data.audioByRecord != null);
    final recordTitle = _audioOnly
        ? '原声记录'
        : hasQuery
        ? '记录结果'
        : '最近记录';
    final photoTitle = hasQuery ? '照片结果' : '最近照片';
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!hasQuery && !_audioOnly && data is CompanionData) ...[
                  if (DateUtils.isSameDay(
                    data.agendaDate,
                    (widget.now ?? DateTime.now)(),
                  )) ...[
                    _welcome(data, showSuggestion: !refreshing),
                    const SizedBox(height: 4),
                    if (!refreshing)
                      _todayLeads(data.agent, data.deferredLeadIds),
                  ] else
                    const Text('正在更新今天的安排…'),
                  const SizedBox(height: 8),
                ],
                ConstrainedBox(
                  key: _searchAnchor,
                  constraints: const BoxConstraints(minHeight: 50),
                  child: TextField(
                    key: const Key('companion-search'),
                    autofocus: widget.lookupOnly && widget.memoryQuery == null,
                    controller: _search,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: _setQuery,
                    decoration: InputDecoration(
                      hintText: _audioOnly ? '查原记录或补充里的文字' : '查记忆、待办、记录、照片',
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
                  ? const ['全部', '记忆', '待办', '记录', '有原声', '照片']
                  : const ['全部', '记录', '有原声', '照片', '进行中'],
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
        if (!searching && hasQuery) ...[
          if (_category == '记忆' ||
              (_category == '全部' && data.memories.isNotEmpty))
            ..._searchGroup(
              data.related ? '可能相关的记忆' : '记忆',
              data.memories.length,
              (index) {
                final memory = data.memories[index];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(memory.text),
                  subtitle: const Text('已确认 · 查看来源'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openMemory(memory),
                );
              },
            ),
          if (_category == '待办' ||
              (_category == '全部' && data.followUps.isNotEmpty))
            ..._searchGroup('待办', data.followUps.length, (index) {
              final item = data.followUps[index];
              return FollowUpLink(
                store: FollowUpStore(widget.repository.agent),
                item: item,
              );
            }),
        ],
        if (!searching &&
            (_category == '全部' || _category == '最近记录' || _audioOnly)) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            sliver: SliverToBoxAdapter(
              child: _sectionHeader(
                recordTitle,
                data.records.length,
                '条',
                trailing: _rangeMenu<CompanionRecordRange>(
                  values: CompanionRecordRange.values,
                  selected: _audioOnly ? _audioRange : _controller.recordRange,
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
                itemBuilder: (context, index) {
                  final entry = data.records[index];
                  return _recordCard(
                    entry,
                    data.query,
                    data.audioByRecord?[entry.id] ?? const [],
                  );
                },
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

  Widget _todayLeads(CompanionAgentData agent, Set<String> deferredLeadIds) {
    final leads = agent.leads
        .where(
          (lead) =>
              !deferredLeadIds.contains(lead.id) &&
              !_closedLeadIds.contains(lead.id),
        )
        .toList();
    if (leads.isEmpty) {
      return Wrap(
        key: const Key('companion-leads-empty'),
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('今天还没有可核对的线索', style: Theme.of(context).textTheme.bodySmall),
          TextButton(
            key: const Key('companion-capture-empty'),
            onPressed: () => openAgentCapture(context, widget.repository),
            child: const Text('添加资料'),
          ),
        ],
      );
    }
    return SizedBox(
      width: double.infinity,
      key: const Key('companion-today-leads'),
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
      padding: const EdgeInsets.symmetric(vertical: 12),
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
    CompanionLeadAction.continueWork => '回到对话',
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
          } else {
            await widget.repository.deferCompanionLead(
              lead.id,
              (widget.now ?? DateTime.now)(),
            );
          }
          if (mounted) _reload();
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

  Future<void> _openAgentWorkbench({
    bool send = false,
    CompanionScene? scene,
  }) async {
    if (_openingConversation) return;
    _openingConversation = true;
    _inputFocus.unfocus();
    _searchFocus.unfocus();
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          settings: const RouteSettings(name: AgentWorkbenchScreen.routeName),
          builder: (_) => AgentWorkbenchScreen(
            runtime: widget.repository.agent,
            initialDraft: _input.text,
            initialInputType: _inputType,
            onDraftChanged: (text, type) {
              if (!mounted) return;
              _input.text = text;
              _inputType = type;
            },
            sendInitialDraft: send,
            scene: scene,
            sceneEndDay: widget.now?.call(),
          ),
        ),
      );
      if (mounted) _reload();
    } finally {
      _openingConversation = false;
    }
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

  Future<void> _openBrief() async {
    _inputFocus.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: FollowUpScreen.routeName),
        builder: (_) => FollowUpScreen(
          store: FollowUpStore(widget.repository.agent),
          draft: _input.text,
          now: widget.now,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _pauseSuggestion(AgendaKind kind) async {
    try {
      final started = await _controller.pauseSuggestion(kind);
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${kind.label}建议已暂停 7 天，已设提醒不变'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () async {
              if (!mounted) return;
              try {
                await _controller.undoSuggestionPause(kind, started);
                if (mounted) _reload();
              } catch (e) {
                if (mounted) showFailure(context, e);
              }
            },
          ),
        ),
      );
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> _snoozeOverdue(FollowUp item) async {
    final until = await pickOverdueSuggestionTime(
      context,
      clock: widget.now ?? DateTime.now,
      title: item.task.title,
    );
    if (until == null || !mounted) return;
    try {
      await _controller.snoozeOverdueSuggestion(item, until);
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('首页建议延后至 ${followUpTime(until)}'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () => _resumeOverdue(item, until),
          ),
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _resumeOverdue(FollowUp item, DateTime until) async {
    try {
      await _controller.resumeOverdueSuggestion(item, until);
      if (mounted) _reload();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Widget _welcome(CompanionData data, {required bool showSuggestion}) {
    final text = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final greeting = data.greeting.text;
    final split = greeting.indexOf('。') + 1;
    final now = (widget.now ?? DateTime.now)();
    final evening = now.hour >= 18 || now.hour < 5;
    final weather = _weather;
    final summary = greeting.substring(split);
    final tasks = data.agent.tasks
        .map(FollowUp.fromTask)
        .whereType<FollowUp>()
        .toList();
    final agenda = DailyAgenda(
      items: tasks,
      agendaDate: data.agendaDate,
      open: _openBrief,
      edit: (item) =>
          editFollowUp(context, FollowUpStore(widget.repository.agent), item),
      externalHint: data.externalHint,
      pausedUntil: data.agendaPausedUntil,
      onPauseSuggestion: _pauseSuggestion,
      currentMemories: data.agendaMemories,
      onOpenMemory: _openMemory,
      stoppedOverdue: data.stoppedOverdue,
      snoozedOverdue: data.snoozedOverdue,
      onSnoozeOverdue: _snoozeOverdue,
      onResumeOverdue: _resumeOverdue,
      onStopOverdue: (id) async {
        try {
          await _controller.stopOverdueSuggestion(id);
          if (!mounted) return;
          _reload();
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('已停止这项建议，待办仍保留。')));
        } catch (error) {
          if (mounted) showFailure(context, error);
        }
      },
      now: widget.now,
      suggestion:
          !showSuggestion || data.deferredLeadIds.contains(agendaDismissId)
          ? null
          : (
              memories: data.recentMemories,
              records: data.todayRecords,
              completed: now.hour >= 18 ? data.completedCount : 0,
              weather: weather == null
                  ? null
                  : (
                      tip: weather.tip,
                      source:
                          '${weather.tip} · ${weather.condition} · Open-Meteo ${weather.time.toLocal().toString().substring(11, 16)}',
                    ),
              write: () {
                _createRecord();
              },
              dismiss: () async {
                final dismissedAt = (widget.now ?? DateTime.now)();
                if (!DateUtils.isSameDay(data.agendaDate, dismissedAt)) {
                  _reload();
                  return;
                }
                try {
                  await widget.repository.deferCompanionLead(
                    agendaDismissId,
                    dismissedAt,
                  );
                  if (mounted) _reload();
                } catch (e) {
                  if (mounted) showFailure(context, e);
                }
              },
            ),
    );
    final executing = data.agent.tasks.any(
      (task) => task.status == AgentTaskStatus.running,
    );
    final wideText =
        MediaQuery.textScalerOf(context).scale(14) > 17 ||
        MediaQuery.sizeOf(context).width < 366;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          greeting.substring(0, split),
          style: text.headlineLarge?.copyWith(
            fontSize: wideText ? 26 : 34,
            height: 1.18,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final part in briefDate(now).split('  '))
              Text(
                part,
                style: text.titleMedium?.copyWith(color: colors.accentText),
              ),
          ],
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(48, 48),
            alignment: Alignment.centerLeft,
            foregroundColor: colors.accentText,
          ),
          onPressed: _openWeather,
          icon: const Icon(Icons.cloud_outlined, size: 20),
          label: Text(
            weather != null
                ? '${weather.condition}  ${weather.degrees}°C'
                : now.hour >= 5 && now.hour < 11
                ? '出行天气'
                : '附近天气',
          ),
        ),
        if (executing)
          Text(AgentOrbPhase.executing.label, style: text.labelMedium),
      ],
    );
    Widget sceneItem(CompanionScene scene) {
      final count = switch (scene) {
        CompanionScene.voice => '${data.weekRecordings} 条原音',
        CompanionScene.health => '${data.healthDays} 天有记录',
        CompanionScene.album => '${data.albumPhotoCount} 张照片',
      };
      final image = Image.asset(
        scene.asset,
        width: wideText ? 58 : 80,
        height: wideText ? 58 : 68,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      );
      final label = Column(
        crossAxisAlignment: wideText
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Text(
            scene == CompanionScene.album
                ? widget.repository.profile.albumTitle
                : scene.title,
            textAlign: wideText ? TextAlign.start : TextAlign.center,
            style: text.bodyMedium?.copyWith(
              fontWeight: TianlaiType.emphasis,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 3),
          Text(count, style: text.bodySmall?.copyWith(color: colors.muted)),
        ],
      );
      return TianlaiSpatialTap(
        borderRadius: TianlaiRadii.feature,
        onTap: scene == CompanionScene.album
            ? _openAlbum
            : () => _openAgentWorkbench(scene: scene),
        child: wideText
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    image,
                    const SizedBox(width: 12),
                    Expanded(child: label),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              )
            : Column(children: [image, label]),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            if (!wideText)
              Positioned(
                left: -20,
                right: -20,
                top: -32,
                bottom: -10,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: [0, .17, .76, 1],
                  ).createShader(r),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        'assets/visuals/companion-${_landscape(now)}.webp',
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, .45),
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0xffe4f2ff),
                              Color(0xd9ecf6ff),
                              Color(0x00ecf6ff),
                            ],
                            stops: [0, .23, .65],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(child: heading),
                AgentOrb(
                  size: wideText ? 96 : 160,
                  phase: executing
                      ? AgentOrbPhase.executing
                      : AgentOrbPhase.idle,
                ),
              ],
            ),
          ],
        ),
        if (summary.isNotEmpty)
          Text(summary, style: text.bodyMedium?.copyWith(color: colors.muted)),
        if (weather != null)
          Text(
            '${weather.tip} · Open-Meteo ${weather.time.toLocal().toString().substring(11, 16)}',
            style: text.bodySmall,
          ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (evening && data.reviewDate == reviewDay(now))
                InkWell(
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DayReviewScreen(
                        repository: widget.repository,
                        day: data.reviewDate,
                      ),
                    ),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${now.hour < 5 ? '昨日' : '今日'}回顾  ·  记录 ${data.reviewCount} 条  ·  完成 ${data.completedCount} 项',
                            style: text.titleMedium?.copyWith(
                              color: colors.accentText,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          color: colors.accentText,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              if (!evening) agenda,
              if (data.steps.isNotEmpty) ...[
                if (!evening) const TianlaiRule(),
                WeeklySteps(
                  repository: widget.repository,
                  now: now,
                  values: data.steps,
                ),
                if (evening) const TianlaiRule(),
              ],
              if (evening) agenda,
            ],
          ),
        ),
        const TianlaiRule(),
        const SizedBox(height: 6),
        if (wideText)
          for (final scene in CompanionScene.values) sceneItem(scene)
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final scene in CompanionScene.values)
                Expanded(child: sceneItem(scene)),
            ],
          ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.edit_outlined, size: 18),
              key: const Key('companion-create-record'),
              onPressed: _createRecord,
              label: const Text('写下今天'),
            ),
            TextButton.icon(
              onPressed: _revisit,
              icon: const Icon(Icons.history_rounded, size: 19),
              label: const Text('去年今日'),
            ),
          ],
        ),
      ],
    );
  }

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
      spacing: 12,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          InkWell(
            onTap: () {
              final wasAudio = _audioOnly;
              _category = switch (labels[i]) {
                '记录' => '最近记录',
                '照片' => '最近照片',
                _ => labels[i],
              };
              if (wasAudio != _audioOnly) {
                _searchFocus.unfocus();
                _returnToSearch = true;
                _reload();
                return;
              }
              setState(() {});
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
              child: Text(
                labels[i],
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: labels[i] == selected
                      ? TianlaiType.emphasis
                      : TianlaiType.body,
                  color: labels[i] == selected
                      ? context.tianlai.accentText
                      : context.tianlai.muted,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _searchGroup(
    String title,
    int count,
    Widget Function(int) build,
  ) => [
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      sliver: SliverToBoxAdapter(
        child: _sectionHeader(
          title == '可能相关的记忆' ? title : '$title结果',
          count,
          title == '待办' ? '项' : '条',
        ),
      ),
    ),
    SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: count == 0
          ? SliverToBoxAdapter(
              child: Text(title == '记忆' ? '没有找到可用的已确认记忆' : '没有找到未完成的待办'),
            )
          : SliverList.builder(
              itemCount: count,
              itemBuilder: (_, i) => build(i),
            ),
    ),
  ];

  Widget _sectionHeader(
    String title,
    int count,
    String unit, {
    Widget? trailing,
  }) {
    final stack =
        trailing != null && MediaQuery.textScalerOf(context).scale(14) > 19;
    final header = Row(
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
        if (!stack && trailing != null) trailing,
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: stack
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [header, trailing],
            )
          : header,
    );
  }

  Widget _recordCard(
    RecordEntry entry,
    String query,
    List<CompanionAudio> audio,
  ) {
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
            for (final item in audio) _audioLink(entry, item),
            const SizedBox(height: 14),
            TianlaiRule(),
          ],
        ),
      ),
    );
  }

  Widget _audioLink(RecordEntry entry, CompanionAudio item) {
    final addition = entry.id != item.entryId;
    final action = item.attachmentId != null
        ? (addition ? '打开补充音频' : '打开音频')
        : (addition ? '听补充原声' : '听原声');
    final caption = _oneLine(item.caption);
    final label = [
      action,
      if (addition || item.attachmentId != null)
        caption ?? dateLabel(item.createdAt, time: true),
    ].join(' · ');
    return TextButton.icon(
      key: ValueKey('companion-audio:${item.recordingId ?? item.attachmentId}'),
      onPressed: () => _openAudio(item, caption ?? entry.displayTitle),
      icon: const Icon(Icons.play_circle_outline, size: 22),
      label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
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

  Widget _recordEmpty(CompanionResults data) {
    if (_audioOnly) {
      final all = _audioRange == CompanionRecordRange.all;
      return _emptySection(
        icon: Icons.mic_none,
        title: !all
            ? '这段时间没有匹配的原声记录'
            : data.hasQuery
            ? '没有找到相关原声'
            : '还没有带原声的记录',
        actionLabel: !all
            ? '查看全部时间'
            : data.hasQuery
            ? '清除关键词'
            : '查看所有记录',
        onAction: !all
            ? () => _setRecordRange(CompanionRecordRange.all)
            : data.hasQuery
            ? _clearQuery
            : () {
                _category = '最近记录';
                _setRecordRange(CompanionRecordRange.all);
              },
      );
    }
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

  Widget _photoEmpty(CompanionResults data) {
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
