import 'package:flutter/material.dart';

import '../agent/agent_companion_controls.dart';
import '../agent/agent_contract.dart';
import '../agent/agent_memory_governance.dart';
import '../agent/agent_schedule_sheet.dart';
import '../records/record.dart';
import '../records/record_editor.dart';
import '../ui/action_sheet.dart';
import '../ui/tool_choices.dart';
import '../records/record_detail.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'companion_memory.dart';

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key, required this.repository})
    : _management = false;
  const MemoryScreen._manager({required this.repository}) : _management = true;
  final bool _management;
  final RecordRepository repository;
  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

typedef _Proposal = ({AgentMemoryProposal proposal, AgentRecordResult? source});
typedef _MemoryView = ({
  List<CompanionMemory> memories,
  Map<String, MemoryOrigin> origins,
  List<_Proposal> proposals,
  List<AgentMemoryConflict> conflicts,
});

class _MemoryScreenState extends State<MemoryScreen> {
  late final store = CompanionMemoryStore(widget.repository.database);
  late var items = _load();
  List<CompanionMemory>? _editing;
  final _corrections = <String, String>{};
  final _handling = <String>{};
  bool _saving = false;
  String? _selected;
  bool _bySource = false;
  bool _onlyPaused = false;

  Future<_MemoryView> _load() async {
    if (widget._management) {
      return (
        memories: await store.list(),
        origins: await store.origins(),
        proposals: const <_Proposal>[],
        conflicts: const <AgentMemoryConflict>[],
      );
    }
    final proposals = <_Proposal>[];
    final agent = widget.repository.agent;
    for (final proposal in await agent.memoryProposals()) {
      proposals.add((
        proposal: proposal,
        source: proposal.status == AgentMemoryProposalStatus.pending
            ? await agent.memoryProposalSource(proposal)
            : null,
      ));
    }
    return (
      memories: await store.list(),
      origins: await store.origins(),
      proposals: proposals,
      conflicts: await widget.repository.memoryGovernance.openConflicts(),
    );
  }

  void reload() {
    final next = _load();
    setState(() {
      items = next;
    });
  }

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(reload);
    super.dispose();
  }

  bool _writing = false;
  Future<void> _write() async {
    if (_writing) return;
    _writing = true;
    try {
      final saved = await openRecordEditor(context, widget.repository);
      if (!mounted || saved == null || !saved.allowAi) return;
      await edit(null, saved.id);
    } finally {
      _writing = false;
    }
  }

  Future<void> edit([CompanionMemory? original, String? written]) async {
    try {
      String? id = original?.source.id ?? written;
      if (id == null) {
        final entries = (await widget.repository.list())
            .where((e) => e.allowAi)
            .toList();
        if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
        if (entries.isEmpty) {
          final write = await showModalBottomSheet<bool>(
            context: context,
            useSafeArea: true,
            isScrollControlled: true,
            builder: (sheet) => ActionSheet(
              title: '选择来源',
              cancel: '关闭',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('还没有可选的记录', style: Theme.of(sheet).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  const Text('这里只列出允许 AI 参考的手札。你可以先写一篇，保存后再决定要记住哪一句。'),
                  TextButton.icon(
                    onPressed: () => Navigator.pop(sheet, true),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('写手札'),
                  ),
                ],
              ),
            ),
          );
          if (write == true && mounted) await _write();
          return;
        }
        id = await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (sheet) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    '选择来源',
                    style: Theme.of(sheet).textTheme.titleLarge,
                  ),
                  subtitle: const Text('仅显示允许 AI 参考的手札'),
                  trailing: IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(sheet),
                    icon: const Icon(Icons.close),
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const TianlaiRule(),
                    itemBuilder: (_, i) => ListTile(
                      title: Text(
                        entries[i].displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(dateLabel(entries[i].occurredAt)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(sheet, entries[i].id),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      if (!mounted || id == null) return;
      final source = await CompanionMemoryStore.sourceOn(
        widget.repository.database,
        id,
      );
      final entry = await widget.repository.get(id);
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      var text = original?.text ?? '';
      final answer = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => StatefulBuilder(
          builder: (context, update) => ActionSheet(
            title: '确认记忆',
            action: TextButton(
              onPressed: text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(sheet, text.trim()),
              child: const Text('确认使用'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  dateLabel(entry.occurredAt),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .22,
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    child: Text(
                      entry.body.isEmpty ? entry.displayTitle : entry.body,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                TextFormField(
                  initialValue: text,
                  maxLines: null,
                  minLines: 2,
                  decoration: const InputDecoration(
                    labelText: '我想记住的内容',
                    alignLabelWithHint: true,
                  ),
                  onChanged: (v) => update(() => text = v),
                ),
                const SizedBox(height: 12),
                Text(
                  '确认后，陪伴会参考这句话。原文保持不变。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || answer == null) return;
      await store.confirm(source, answer, original: original);
      if (mounted) widget.repository.notifyChanged();
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> _updateFact(CompanionMemory old) async {
    final candidates = (await store.list(
      forModel: true,
    )).where((m) => m.source.id != old.source.id).toList();
    if (!mounted) return;
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('先从另一份记录保存一条新记忆，再来更新近况。')));
      return;
    }
    final current = await showDialog<CompanionMemory>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('哪一条是现在的情况？'),
        children: [
          for (final m in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, m),
              child: Text(m.text),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (!mounted || current == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ToolConfirmation(
        title: '更新这条近况？',
        body: Text(
          '过去 · ${old.text}\n现在 · ${current.text}\n\n以后只在你问起过去时参考旧记忆。两份原文都保留。',
        ),
        confirm: '确认更新',
        icon: Icons.history_rounded,
      ),
    );
    if (!mounted || confirmed != true) return;
    await store.supersede(previous: old, current: current);
    if (mounted) widget.repository.notifyChanged();
  }

  Future<void> remove(CompanionMemory m) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => const ToolConfirmation(
        title: '删除这条记忆？',
        body: Text('作为来源的记录仍保存在记录页。'),
        confirm: '删除',
        icon: Icons.delete_outline,
        destructive: true,
      ),
    );
    if (yes != true) return;
    try {
      await store.remove(m);
      if (mounted) widget.repository.notifyChanged();
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  void _beginCorrection(List<CompanionMemory> active) {
    setState(() {
      _editing = active;
      _corrections.clear();
    });
  }

  void _cancelCorrection() {
    setState(() {
      _editing = null;
      _corrections.clear();
    });
  }

  Future<void> _saveCorrections() async {
    final editing = _editing;
    if (editing == null || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.repository.database.transaction((txn) async {
        for (final memory in editing) {
          final value = _corrections[memory.id]?.trim();
          if (value == null || value == memory.text) continue;
          await CompanionMemoryStore.confirmOn(
            database: txn,
            source: memory.source,
            text: value,
            original: memory,
          );
        }
      });
      if (mounted) {
        _cancelCorrection();
        widget.repository.notifyChanged();
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _change(String id, Future<void> Function() action) async {
    if (_handling.contains(id)) return;
    setState(() => _handling.add(id));
    try {
      await action();
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _handling.remove(id));
    }
  }

  void _openSource(String id) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => RecordDetail(repository: widget.repository, entryId: id),
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<_MemoryView>(
    future: items,
    builder: (context, snapshot) {
      if (widget._management) return _manager(context, snapshot);
      final view = snapshot.data;
      final refreshing = snapshot.connectionState != ConnectionState.done;
      final active =
          view?.memories.where((memory) => memory.isCurrent).toList() ??
          const <CompanionMemory>[];
      return TianlaiSpaceScaffold(
        appBar: tianlaiSectionBar(
          context,
          '记忆',
          actions: [
            if (_editing != null)
              TextButton(
                onPressed: _saving ? null : _saveCorrections,
                child: const Text('完成'),
              )
            else ...[
              IconButton(
                tooltip: '定时回顾计划',
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                icon: const Icon(Icons.schedule_outlined),
                onPressed: () => showAgentScheduleSheet(
                  context,
                  widget.repository.scheduler,
                ),
              ),
              IconButton(
                tooltip: '从记录添加记忆',
                onPressed: edit,
                icon: const Icon(Icons.add_rounded),
              ),
              TextButton(
                onPressed: active.isEmpty
                    ? null
                    : () => _beginCorrection(active),
                child: const Text('纠正'),
              ),
            ],
          ],
        ),
        body: SafeArea(
          top: false,
          child: Builder(
            builder: (context) {
              if (snapshot.hasError) {
                return LoadFailure(error: snapshot.error!, onRetry: reload);
              }
              if (view == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return _memoryPage(context, active, view, refreshing);
            },
          ),
        ),
      );
    },
  );

  Widget _memoryPage(
    BuildContext context,
    List<CompanionMemory> active,
    _MemoryView view,
    bool refreshing,
  ) {
    final text = Theme.of(context).textTheme;
    final memoriesById = {
      for (final memory in view.memories) memory.id: memory,
    };
    final proposals = view.proposals.where(
      (item) => switch (item.proposal.status) {
        AgentMemoryProposalStatus.pending ||
        AgentMemoryProposalStatus.rejected => true,
        AgentMemoryProposalStatus.confirmed ||
        AgentMemoryProposalStatus.cancelled => memoriesById.containsKey(
          item.proposal.id,
        ),
      },
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('我对你的了解', style: text.headlineSmall),
                  if (active.isNotEmpty)
                    Text(
                      '${active.length} 条记忆 · 来自 ${active.map((m) => m.source.id).toSet().length} 份手札',
                      style: text.bodySmall,
                    ),
                  if (_editing == null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                      ),
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => MemoryScreen._manager(
                            repository: widget.repository,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.bookmarks_outlined, size: 17),
                      label: const Text('管理已保存的记忆'),
                    ),
                ],
              ),
            ),
            if (MediaQuery.textScalerOf(context).scale(16) < 22)
              Image.asset(
                TianlaiVisualAssets.objectMemoryEnvelope,
                width: 108,
                height: 88,
                excludeFromSemantics: true,
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (active.isEmpty && _editing == null) ...[
          Text('我还没有记住你的偏好。', style: text.bodyLarge),
          const SizedBox(height: 6),
          Text(
            '从手札里选一句你希望我记住的话。只有你确认后，才会用于以后的对话。',
            style: text.bodyMedium?.copyWith(color: context.tianlai.muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: edit,
                icon: const Icon(Icons.bookmark_add_outlined, size: 19),
                label: const Text('选择一份来源记录'),
              ),
              TextButton.icon(
                onPressed: _write,
                icon: const Icon(Icons.edit_outlined, size: 19),
                label: const Text('写手札'),
              ),
            ],
          ),
        ],
        if (_editing == null && active.isNotEmpty)
          ..._timeline(active, refreshing ? const {} : view.origins),
        for (final memory in _editing ?? const <CompanionMemory>[])
          TextFormField(
            key: ValueKey(memory.id),
            initialValue: _corrections[memory.id] ?? memory.text,
            enabled: !_saving,
            maxLines: null,
            style: text.bodyLarge,
            decoration: const InputDecoration(
              labelText: '纠正这条记忆',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
            onChanged: (value) => _corrections[memory.id] = value,
          ),
        if (_editing != null)
          TextButton(
            onPressed: _saving ? null : _cancelCorrection,
            child: const Text('取消纠正'),
          ),
        if (active.isEmpty || _editing != null) const TianlaiRule(),
        const SizedBox(height: 16),
        if (active.isEmpty &&
            view.memories.isEmpty &&
            proposals.isEmpty &&
            _editing == null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule_outlined),
            title: const Text('定时回顾'),
            subtitle: const Text('每天或每周，看看生活指标的变化'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                showAgentScheduleSheet(context, widget.repository.scheduler),
          )
        else if (proposals.isEmpty)
          Row(
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 20,
                color: context.tianlai.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '目前没有待确认的提议。',
                  style: text.bodyMedium?.copyWith(
                    color: context.tianlai.muted,
                  ),
                ),
              ),
            ],
          )
        else ...[
          Text(
            proposals.any(
                  (p) => p.proposal.status == AgentMemoryProposalStatus.pending,
                )
                ? '待确认'
                : '提议记录',
            style: text.titleLarge,
          ),
          const SizedBox(height: 8),
        ],
        for (final item in proposals)
          if (view.conflicts.any((c) => c.proposalId == item.proposal.id))
            for (final conflict in view.conflicts.where(
              (c) => c.proposalId == item.proposal.id,
            ))
              _conflictCard(
                conflict,
                item,
                memoriesById[conflict.existingMemoryId],
              )
          else
            _proposalCard(context, item, memoriesById[item.proposal.id]),
      ],
    );
  }

  List<Widget> _timeline(
    List<CompanionMemory> active,
    Map<String, MemoryOrigin> origins,
  ) {
    final text = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final groups = <String, List<CompanionMemory>>{};
    for (final memory in active) {
      final origin = origins[memory.id];
      if (origin == null || origin.revision != memory.revision) continue;
      final group = _bySource ? memory.source.id : dateLabel(origin.updatedAt);
      (groups[group] ??= []).add(memory);
    }
    final ordered = groups.values.toList();
    if (_bySource) {
      ordered.sort(
        (a, b) =>
            origins[b.first.id]!.date.compareTo(origins[a.first.id]!.date),
      );
    }
    return [
      ToolChoices(
        first: '最近更新',
        second: '按手札',
        secondSelected: _bySource,
        onSelect: (bySource) => setState(() => _bySource = bySource),
      ),
      const SizedBox(height: 8),
      for (final items in ordered) ...[
        if (_bySource)
          InkWell(
            key: ValueKey('source-group-${items.first.source.id}'),
            onTap: () => _openSource(items.first.source.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.bookmark_border_rounded,
                    color: colors.accentText,
                    size: 21,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          origins[items.first.id]!.title.trim().isEmpty
                              ? '查看来源'
                              : origins[items.first.id]!.title,
                          style: text.titleMedium,
                        ),
                        Text(
                          '${dateLabel(origins[items.first.id]!.date)} · ${items.length} 条记忆',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 20),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Row(
              children: [
                Icon(Icons.history_rounded, color: colors.accentText, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dateLabel(origins[items.first.id]!.updatedAt),
                    style: text.titleMedium?.copyWith(color: colors.accentText),
                  ),
                ),
              ],
            ),
          ),
        for (final memory in items) _note(memory, origins[memory.id]!),
      ],
    ];
  }

  Widget _note(CompanionMemory memory, MemoryOrigin origin) {
    final expanded = _selected == memory.id;
    final text = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final label = origin.title.trim().isEmpty ? '查看来源' : origin.title;
    final stamp = origin.updatedAt.toString().substring(11, 16);
    final updated = memory.revision == 1 ? '确认' : '更新';
    return Stack(
      key: ValueKey(memory.id),
      children: [
        Positioned(
          left: 8,
          top: 0,
          bottom: 0,
          width: 1,
          child: ColoredBox(color: colors.accentText.withValues(alpha: .22)),
        ),
        Positioned(
          left: 3,
          top: 19,
          child: AnimatedContainer(
            duration: tianlaiMotionDuration(context),
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: expanded ? colors.accentText : colors.surface,
              border: Border.all(color: colors.accentText, width: 1.4),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                expanded: expanded,
                child: InkWell(
                  key: ValueKey('memory-note:${memory.id}'),
                  onTap: () =>
                      setState(() => _selected = expanded ? null : memory.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                memory.text,
                                style: text.titleMedium?.copyWith(height: 1.5),
                              ),
                              const SizedBox(height: 5),
                              if (_bySource)
                                Text(
                                  '${dateLabel(origin.updatedAt)} $stamp $updated',
                                  style: text.bodySmall,
                                )
                              else
                                Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '$stamp $updated',
                                      style: text.bodySmall,
                                    ),
                                    Text(
                                      label,
                                      style: text.bodySmall?.copyWith(
                                        color: colors.accentText,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        AnimatedRotation(
                          turns: expanded ? .5 : 0,
                          duration: tianlaiMotionDuration(context),
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: colors.accentText,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (expanded)
                InkWell(
                  key: ValueKey('memory-origin:${memory.id}'),
                  onTap: () => _openSource(memory.source.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (origin.excerpt.isNotEmpty)
                        Text(
                          '“${origin.excerpt}${origin.excerpt.runes.length == 120 ? '…' : ''}”',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(color: colors.muted),
                        ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Wrap(
                          spacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '手札 · ${dateLabel(origin.date)}',
                              style: text.bodySmall,
                            ),
                            Text(
                              '回到记录  ↗',
                              style: text.labelLarge?.copyWith(
                                color: colors.accentText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const TianlaiRule(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _conflictCard(
    AgentMemoryConflict conflict,
    _Proposal item,
    CompanionMemory? memory,
  ) {
    final id = item.proposal.id;
    final busy = _handling.contains(id);
    final canReplace = item.source != null && memory?.isCurrent == true;
    final category = switch (conflict.category) {
      AgentMemoryCategory.preference => '偏好',
      AgentMemoryCategory.habit => '习惯',
      AgentMemoryCategory.milestone => '重要时刻',
      AgentMemoryCategory.healthNote => '健康记录',
      AgentMemoryCategory.relationship => '人际关系',
      AgentMemoryCategory.general => '一般记忆',
    };
    Future<void> resolve(MemoryConflictResolution choice) => _change(
      id,
      () async {
        String? merged;
        if (choice == MemoryConflictResolution.merge) {
          var value = '${memory!.text}\n${item.proposal.text}';
          merged = await showDialog<String>(
            context: context,
            builder: (dialog) => AlertDialog(
              scrollable: true,
              title: const Text('编辑合并'),
              content: TextFormField(
                initialValue: value,
                maxLines: null,
                decoration: const InputDecoration(labelText: '合并后的记忆'),
                onChanged: (text) => value = text,
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, value.trim()),
                  child: const Text('保存合并'),
                ),
              ],
            ),
          );
          if (merged == null) return;
        }
        final governance = widget.repository.memoryGovernance;
        try {
          await governance.resolveConflict(
            conflict.id,
            resolution: choice,
            mergedText: merged,
          );
        } on RecordConflict {
          // Refresh the compared revision if another screen edited the memory.
          if (item.source != null) {
            await governance.detectConflicts(
              proposalId: id,
              text: item.proposal.text,
              category: conflict.category,
              topicKey: conflict.topicKey,
            );
          }
          rethrow;
        }
      },
    );
    return Padding(
      key: ValueKey(conflict.id),
      padding: const EdgeInsets.only(bottom: 12),
      child: TianlaiGlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$category · ${conflict.reason}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            const Text('原有记忆'),
            Text(memory?.usable == true ? memory!.text : '来源已失效'),
            const SizedBox(height: 12),
            const Text('新提议'),
            Text(item.source == null ? '来源已变化，请重新核对。' : item.proposal.text),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, choice) in const [
                  ('保留旧的', MemoryConflictResolution.keepExisting),
                  ('用新的替换', MemoryConflictResolution.replaceWithNew),
                  ('编辑合并', MemoryConflictResolution.merge),
                ])
                  TextButton(
                    onPressed:
                        busy ||
                            (!canReplace &&
                                choice != MemoryConflictResolution.keepExisting)
                        ? null
                        : () => resolve(choice),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(label),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _proposalCard(
    BuildContext context,
    _Proposal item,
    CompanionMemory? memory,
  ) {
    final proposal = item.proposal;
    final id = proposal.id;
    final agent = widget.repository.agent;
    final busy = _handling.contains(id);
    final status = proposal.status;
    final remembered =
        status == AgentMemoryProposalStatus.confirmed &&
        memory?.enabled == true;
    return Padding(
      key: ValueKey('memory-proposal:$id'),
      padding: const EdgeInsets.only(bottom: 8),
      child: TianlaiReveal(
        child: status == AgentMemoryProposalStatus.pending
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.source != null
                                ? proposal.text
                                : '这份来源已变化，请重新核对。',
                          ),
                          if (item.source case final source?)
                            TextButton(
                              onPressed: () => _openSource(source.id),
                              child: Text(
                                source.title.isEmpty ? '查看来源' : source.title,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filledTonal(
                      tooltip: '忽略提议',
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(48),
                        shape: const CircleBorder(),
                      ),
                      onPressed: busy
                          ? null
                          : () => _change(id, () => agent.rejectMemory(id)),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    IconButton.filled(
                      tooltip: '确认记住',
                      style: IconButton.styleFrom(
                        foregroundColor: context.tianlai.onAccent,
                        backgroundColor: context.tianlai.accent,
                        minimumSize: const Size.square(48),
                        shape: const CircleBorder(),
                      ),
                      onPressed: busy || item.source == null
                          ? null
                          : () => _change(id, () async {
                              // Newly detected conflicts replace this card in place.
                              await agent.confirmMemoryIfConsistent(id);
                            }),
                      icon: const Icon(Icons.check_rounded),
                    ),
                  ],
                ),
              )
            : AgentDecisionStatus(
                label: switch (status) {
                  AgentMemoryProposalStatus.confirmed
                      when remembered && memory?.usable == false =>
                    '来源已变化',
                  AgentMemoryProposalStatus.confirmed =>
                    !remembered
                        ? '已停止使用'
                        : memory?.isCurrent == true
                        ? '已记住'
                        : memory?.supersededBy != null
                        ? '已是过去'
                        : '已过期',
                  AgentMemoryProposalStatus.rejected => '已忽略',
                  _ => '已撤回',
                },
                success: remembered && memory?.isCurrent == true,
                actionLabel: status == AgentMemoryProposalStatus.rejected
                    ? '恢复'
                    : '撤回',
                onAction: busy
                    ? null
                    : switch (status) {
                        AgentMemoryProposalStatus.rejected => () => _change(
                          id,
                          () => agent.restoreMemoryProposal(id),
                        ),
                        AgentMemoryProposalStatus.confirmed
                            when memory?.enabled == true =>
                          () => _change(id, () => agent.withdrawMemory(id)),
                        _ => null,
                      },
              ),
      ),
    );
  }

  Widget _manager(BuildContext context, AsyncSnapshot<_MemoryView> snapshot) {
    final view = snapshot.data;
    return TianlaiSpaceScaffold(
      appBar: tianlaiDetailBar(
        context,
        '记忆管理',
        actions: [
          IconButton(
            tooltip: '从记录添加记忆',
            icon: const Icon(Icons.add_rounded),
            onPressed: edit,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Builder(
          builder: (context) {
            if (snapshot.hasError) {
              return LoadFailure(error: snapshot.error!, onRetry: reload);
            }
            if (view == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final t = Theme.of(context).textTheme;
            final colors = context.tianlai;
            final all = view.memories;
            final paused = all.where((m) => !m.isCurrent).toList();
            final hasHistory = paused.any(
              (m) => m.supersededBy != null && m.enabled,
            );
            final visible = _onlyPaused ? paused : all;
            final selected = _selected == ''
                ? ''
                : visible.any((m) => m.id == _selected)
                ? _selected
                : visible.firstOrNull?.id;
            final refreshing = snapshot.connectionState != ConnectionState.done;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            all.isEmpty
                                ? '还没有保存的记忆'
                                : '正在参考 ${all.length - paused.length} 条',
                            style: t.headlineSmall,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            all.isEmpty
                                ? '从手札里选一句话，确认后就能在这里查看和修正。'
                                : '停止使用后，陪伴会跳过这句话。手札原文会保留。',
                            style: t.bodyMedium?.copyWith(color: colors.muted),
                          ),
                        ],
                      ),
                    ),
                    if (MediaQuery.textScalerOf(context).scale(16) < 22)
                      Image.asset(
                        TianlaiVisualAssets.objectMemoryEnvelope,
                        width: 96,
                        height: 92,
                        excludeFromSemantics: true,
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                if (all.isEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: edit,
                      icon: const Icon(Icons.bookmark_add_outlined, size: 20),
                      label: const Text('选择一份来源记录'),
                    ),
                  )
                else ...[
                  ToolChoices(
                    first: '全部 ${all.length}',
                    second: hasHistory
                        ? '历史与暂停 ${paused.length}'
                        : '暂停中 ${paused.length}',
                    secondSelected: _onlyPaused,
                    onSelect: (v) => setState(() {
                      _onlyPaused = v;
                      _selected = null;
                    }),
                  ),
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Text('没有暂停参考的记忆。', style: t.bodyMedium),
                    ),
                  for (final memory in visible)
                    _manage(
                      memory,
                      refreshing ? null : view.origins[memory.id],
                      selected == memory.id,
                      refreshing,
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _manage(
    CompanionMemory m,
    MemoryOrigin? origin,
    bool expanded,
    bool refreshing,
  ) {
    final t = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final active = m.isCurrent;
    final label = !m.usable
        ? '来源已修订或撤回'
        : !m.enabled
        ? '已停止使用'
        : m.supersededBy != null
        ? '过去的情况'
        : !active
        ? '已过期'
        : '本人确认';
    final busy = refreshing || _handling.contains(m.id);
    final tint = active ? colors.accentText : colors.muted;
    final source = origin?.revision == m.revision ? origin : null;
    return Column(
      key: ValueKey(m.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          child: InkWell(
            key: ValueKey('manage-note-${m.id}'),
            onTap: () => setState(() => _selected = expanded ? '' : m.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    active
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    color: tint,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          refreshing
                              ? '正在核对来源…'
                              : m.usable && (!active || source != null)
                              ? m.text
                              : '这条记忆需要重新核对',
                          style: t.titleMedium,
                          maxLines: expanded ? null : 2,
                          overflow: expanded ? null : TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 10,
                          children: [
                            Text(
                              label,
                              style: t.bodySmall?.copyWith(color: tint),
                            ),
                            if (source != null)
                              Text(dateLabel(source.date), style: t.bodySmall),
                          ],
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? .5 : 0,
                    duration: tianlaiMotionDuration(context),
                    curve: TianlaiMotion.curve,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: tint,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        TianlaiReveal(
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.only(left: 30, bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (source != null)
                        Text(
                          source.title.trim().isEmpty ? '未命名手札' : source.title,
                          style: t.bodyLarge,
                        ),
                      if (source != null && source.excerpt.isNotEmpty)
                        Text(
                          '“${source.excerpt}”',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyMedium?.copyWith(color: colors.muted),
                        ),
                      if (!m.usable)
                        Text('请先查看原文，核对内容和参考权限。', style: t.bodyMedium),
                      Wrap(
                        spacing: 2,
                        children: [
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => _openSource(m.source.id),
                            child: const Text('查看来源'),
                          ),
                          if (active)
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _change(m.id, () => _updateFact(m)),
                              child: const Text('更新近况'),
                            ),
                          if (m.supersededBy == null &&
                              (m.expiresAt == null ||
                                  m.expiresAt!.isAfter(DateTime.now())))
                            TextButton(
                              onPressed: busy ? null : () => edit(m),
                              child: Text(active ? '修正' : '核对并恢复'),
                            ),
                          if (m.enabled)
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _change(m.id, () async {
                                      await store.stop(m);
                                      widget.repository.notifyChanged();
                                    }),
                              child: const Text('停止使用'),
                            ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: colors.error,
                            ),
                            onPressed: busy ? null : () => remove(m),
                            child: const Text('删除'),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        const TianlaiRule(),
      ],
    );
  }
}
