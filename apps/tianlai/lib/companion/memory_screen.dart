import 'package:flutter/material.dart';

import '../agent/agent_companion_controls.dart';
import '../agent/agent_contract.dart';
import '../agent/agent_memory_governance.dart';
import '../agent/agent_schedule_sheet.dart';
import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'companion_memory.dart';

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key, required this.repository});
  final RecordRepository repository;
  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

typedef _Proposal = ({AgentMemoryProposal proposal, AgentRecordResult? source});
typedef _MemoryView = ({
  List<CompanionMemory> memories,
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

  Future<_MemoryView> _load() async {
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

  Future<void> edit([CompanionMemory? original]) async {
    try {
      String? id = original?.source.id;
      if (id == null) {
        final entries = (await widget.repository.list())
            .where((e) => e.allowAi)
            .toList();
        if (!mounted) return;
        id = await showModalBottomSheet<String>(
          context: context,
          builder: (sheet) => SafeArea(
            child: entries.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('还没有允许供 AI 参考的记录。'),
                  )
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(entries[i].displayTitle),
                      subtitle: Text(dateLabel(entries[i].occurredAt)),
                      onTap: () => Navigator.pop(sheet, entries[i].id),
                    ),
                  ),
          ),
        );
      }
      if (id == null) return;
      final source = await CompanionMemoryStore.sourceOn(
        widget.repository.database,
        id,
      );
      final entry = await widget.repository.get(id);
      if (!mounted) return;
      var text = original?.text ?? '';
      final answer = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('确认记忆'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.body.isEmpty ? entry.displayTitle : entry.body),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: text,
                  maxLines: null,
                  decoration: const InputDecoration(labelText: '我想记住的内容'),
                  onChanged: (v) => text = v,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, text),
              child: const Text('确认使用'),
            ),
          ],
        ),
      );
      if (answer == null) return;
      await store.confirm(source, answer, original: original);
      if (mounted) widget.repository.notifyChanged();
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> remove(CompanionMemory m) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('删除这条记忆？'),
        content: const Text('作为来源的记录仍保存在记录页。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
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
      final view = snapshot.data;
      final active =
          view?.memories
              .where((memory) => memory.enabled && memory.usable)
              .toList() ??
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
              return _memoryPage(context, active, view);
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
        TianlaiGlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.bookmark_rounded,
                    size: 20,
                    color: context.tianlai.accentText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text('我对你的了解', style: text.titleLarge)),
                  if (active.isNotEmpty)
                    Text('${active.length} 条', style: text.bodySmall),
                ],
              ),
              const SizedBox(height: 12),
              if (active.isEmpty && _editing == null) ...[
                const Text('我还没有记住你的偏好。'),
                TextButton(onPressed: edit, child: const Text('选择一份来源记录')),
              ],
              for (final memory in _editing ?? active)
                Padding(
                  key: ValueKey(memory.id),
                  padding: const EdgeInsets.only(top: 6, bottom: 6),
                  child: _editing == null
                      ? Text(memory.text, style: text.bodyLarge)
                      : TextFormField(
                          initialValue: _corrections[memory.id] ?? memory.text,
                          enabled: !_saving,
                          maxLines: null,
                          decoration: const InputDecoration(
                            labelText: '纠正这条记忆',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                          onChanged: (value) => _corrections[memory.id] = value,
                        ),
                ),
              if (_editing != null)
                TextButton(
                  onPressed: _saving ? null : _cancelCorrection,
                  child: const Text('取消纠正'),
                ),
              if (active.isNotEmpty || _editing != null) ...[
                const TianlaiRule(),
                Wrap(
                  children: [
                    for (final id
                        in (_editing ?? active)
                            .map((memory) => memory.source.id)
                            .toSet())
                      TextButton.icon(
                        onPressed: () => _openSource(id),
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: FutureBuilder<RecordEntry>(
                          future: widget.repository.get(id),
                          builder: (context, snapshot) =>
                              Text(snapshot.data?.displayTitle ?? '查看来源'),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (proposals.isEmpty)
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
          Text('待确认', style: text.titleLarge),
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
        if (view.memories.isNotEmpty) ...[
          const SizedBox(height: 16),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            shape: const Border(),
            collapsedShape: const Border(),
            title: const Text('管理已保存的记忆'),
            children: [for (final memory in view.memories) _manage(memory)],
          ),
        ],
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
    final canReplace = item.source != null && memory?.usable == true;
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
      child: _animateDecision(
        context,
        status == AgentMemoryProposalStatus.pending
            ? TianlaiGlassCard(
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
                    remembered ? '已记住' : '已停止使用',
                  AgentMemoryProposalStatus.rejected => '已忽略',
                  _ => '已撤回',
                },
                success: remembered && memory?.usable == true,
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

  Widget _animateDecision(BuildContext context, Widget child) {
    final duration = tianlaiMotionDuration(context);
    if (duration == Duration.zero) return child;
    return AnimatedSize(
      duration: duration,
      alignment: Alignment.topCenter,
      child: child,
    );
  }

  Widget _manage(CompanionMemory memory) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const TianlaiRule(),
      const SizedBox(height: 8),
      Text(memory.text, style: Theme.of(context).textTheme.titleMedium),
      Text(
        !memory.enabled
            ? '已停止使用'
            : memory.usable
            ? '本人确认'
            : '来源已修订或撤回',
      ),
      Wrap(
        children: [
          TextButton(
            onPressed: () => _openSource(memory.source.id),
            child: const Text('查看来源'),
          ),
          if (memory.enabled && memory.usable)
            TextButton(onPressed: () => edit(memory), child: const Text('修正'))
          else
            TextButton(
              onPressed: () => edit(memory),
              child: const Text('核对并恢复'),
            ),
          if (memory.enabled)
            TextButton(
              onPressed: () => _change(memory.id, () async {
                await store.stop(memory);
                widget.repository.notifyChanged();
              }),
              child: const Text('停止使用'),
            ),
          TextButton(onPressed: () => remove(memory), child: const Text('删除')),
        ],
      ),
    ],
  );
}
