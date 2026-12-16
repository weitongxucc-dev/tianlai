import 'package:flutter/material.dart';

import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_editor.dart';
import 'agent_task_runner.dart';
import 'follow_up_screen.dart';
import 'follow_ups.dart';
import 'task_delivery_editor.dart';
import 'task_journal.dart';
import 'task_repeat.dart';

class TaskOutputActions extends StatefulWidget {
  const TaskOutputActions({
    super.key,
    required this.runner,
    required this.threadId,
    required this.taskId,
    required this.sections,
  });
  final AgentTaskRunner runner;
  final String threadId, taskId;
  final List<LookupSection> sections;

  @override
  State<TaskOutputActions> createState() => _TaskOutputActionsState();
}

class _TaskOutputActionsState extends State<TaskOutputActions> {
  TaskJournal get journal =>
      TaskJournal(widget.runner, widget.threadId, widget.taskId);
  TaskRepeat get repeat => TaskRepeat(widget.runner.runtime);
  bool busy = false;
  String? error;

  Future<
    ({
      TaskJournalReceipt receipt,
      List<CheckedJournal> checked,
      TaskRepeatPlan? plan,
      List<SavedJournalAction> actions,
    })
  >
  _load() async => (
    receipt: await journal.receipt(),
    checked: await journal.checkedCopies(),
    plan: await repeat.preview(widget.threadId, widget.taskId),
    actions: await journal.savedActions(),
  );
  late var info = _load();

  Future<void> _act(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        error = e is RecordConflict ? e.message : '这次没能完成，请重新查看整理结果。';
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          info = _load();
        });
      }
    }
  }

  Future<void> _journal([String? checkedId]) async {
    final target = journal;
    final repo = widget.runner.runtime.repository;
    var receipt = checkedId == null
        ? await target.receipt()
        : (await target.checkedCopies())
              .singleWhere(
                (item) => item.id == checkedId,
                orElse: () => throw const RecordConflict('这份手札有变化，请重新查看。'),
              )
              .receipt;
    if (!mounted) return;
    if (receipt.entryId == null && receipt.draft == null) {
      final chosen = await _choose(target);
      if (chosen == null || !mounted) return;
      receipt = await target.createDraft(chosen);
      if (!mounted) return;
    }
    if (receipt.entryId case final id?) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => RecordDetail(repository: repo, entryId: id),
        ),
      );
    } else {
      await openRecordEditor(context, repo, recoveredDraft: receipt.draft!);
    }
  }

  Future<List<JournalExcerpt>?> _choose(
    TaskJournal target, {
    String label = '生成草稿',
  }) async {
    final parts = await target.availableExcerpts();
    if (!mounted) return null;
    if (parts.isEmpty) throw const RecordConflict('没有可用的文字，请重新查看整理结果。');
    return showModalBottomSheet<List<JournalExcerpt>>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      builder: (_) => _ExcerptPicker(parts: parts, label: label),
    );
  }

  Future<void> _assemble(TaskJournalReceipt receipt) async {
    final target = journal;
    final materials = await _choose(target, label: '整理所选素材');
    if (materials == null || !mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskDeliveryEditor(
          journal: target,
          materials: materials,
          hasJournal: receipt.entryId != null || receipt.draft != null,
        ),
      ),
    );
  }

  Future<void> _openFollowUps() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => FollowUpScreen(
        store: FollowUpStore(widget.runner.runtime),
        draft: '',
      ),
    ),
  );

  Future<void> _repeat(TaskRepeatPlan plan) async {
    final service = repeat;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('按这些步骤再整理一次？'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(plan.title, style: Theme.of(dialog).textTheme.titleMedium),
            for (final (index, label) in plan.labels.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('${index + 1}. $label'),
              ),
            const SizedBox(height: 16),
            const Text('只查看现在允许使用的本机资料。会新建一项任务，原来的任务和手札会保留。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('开始整理'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final sheet = ModalRoute.of(context);
    final nav = Navigator.of(context);
    final id = await service.confirm(plan);
    if (nav.mounted && sheet?.isCurrent == true) nav.pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final parts = TaskJournal.excerpts(widget.sections);
    return FutureBuilder(
      future: info,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.hasError) {
          return TextButton(
            onPressed: () => setState(() {
              info = _load();
            }),
            child: const Text('重新查看可用操作'),
          );
        }
        if (data == null) return const SizedBox.shrink();
        final receipt = data.receipt;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final copy in data.checked)
              TextButton.icon(
                onPressed: busy ? null : () => _act(() => _journal(copy.id)),
                icon: Icon(
                  copy.receipt.draft == null
                      ? Icons.menu_book_outlined
                      : Icons.edit_note_rounded,
                  size: 19,
                ),
                label: Text(
                  '${copy.receipt.draft == null ? '打开核对手札' : '继续写核对手札'} · ${copy.title.trim().isEmpty ? '未命名手札' : copy.title}',
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (parts.isNotEmpty ||
                    receipt.entryId != null ||
                    receipt.draft != null)
                  TextButton.icon(
                    icon: Icon(
                      receipt.entryId != null
                          ? Icons.menu_book_outlined
                          : Icons.edit_note_rounded,
                      size: 19,
                    ),
                    label: Text(
                      receipt.entryId != null
                          ? '打开手札'
                          : receipt.draft != null
                          ? '继续写手札'
                          : '选入手札',
                    ),
                    onPressed: busy ? null : () => _act(_journal),
                  ),
                if (parts.isNotEmpty)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _act(() => _assemble(receipt)),
                    child: const Text('整理摘要和待办'),
                  ),
                if (data.actions.isNotEmpty)
                  TextButton(
                    onPressed: busy ? null : _openFollowUps,
                    child: const Text('查看本机待办'),
                  ),
                if (data.plan case final plan? when plan.existingId == null)
                  TextButton.icon(
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                    label: const Text('再整理一次'),
                    onPressed: busy ? null : () => _act(() => _repeat(plan)),
                  ),
              ],
            ),
            for (final action in data.actions)
              Text('${action.title} · ${journalActionStatus(action.status)}'),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        );
      },
    );
  }
}

class _ExcerptPicker extends StatefulWidget {
  const _ExcerptPicker({required this.parts, required this.label});
  final Map<JournalExcerpt, String> parts;
  final String label;
  @override
  State<_ExcerptPicker> createState() => _ExcerptPickerState();
}

class _ExcerptPickerState extends State<_ExcerptPicker> {
  final selected = <int>{};
  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final groups = TaskJournal.group(widget.parts.keys);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('选入手札', style: styles.titleLarge),
            const SizedBox(height: 8),
            Text(
              '选中的文字会连同出处复制到草稿，原文改动后草稿仍会保留。默认只给自己看，编辑后再保存。',
              style: styles.bodyMedium,
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: groups.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final group = groups[index];
                  final labels = {
                    for (final part in group) widget.parts[part]!,
                  };
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: selected.contains(index),
                    title: Text(group.first.heading, style: styles.titleMedium),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(group.first.text, style: styles.bodyMedium),
                        for (final label in labels)
                          Text(label, style: styles.bodySmall),
                      ],
                    ),
                    onChanged: (value) => setState(() {
                      if (value == true) {
                        selected.add(index);
                      } else {
                        selected.remove(index);
                      }
                    }),
                  );
                },
              ),
            ),
            const Divider(),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(context, [
                            for (final (index, group) in groups.indexed)
                              if (selected.contains(index)) ...group,
                          ]),
                    child: Text(
                      selected.isEmpty
                          ? widget.label
                          : '${widget.label}（${selected.length}）',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
