import 'package:flutter/material.dart';

import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_editor.dart';
import 'agent_contract.dart';
import 'task_journal.dart';

String journalActionStatus(AgentTaskStatus status) => switch (status) {
  AgentTaskStatus.succeeded => '已完成',
  AgentTaskStatus.cancelled => '已取消',
  _ => '待跟进',
};

class TaskDeliveryEditor extends StatefulWidget {
  const TaskDeliveryEditor({
    super.key,
    required this.journal,
    required this.materials,
    required this.hasJournal,
  });
  final TaskJournal journal;
  final List<JournalExcerpt> materials;
  final bool hasJournal;

  @override
  State<TaskDeliveryEditor> createState() => _TaskDeliveryEditorState();
}

class _TaskDeliveryEditorState extends State<TaskDeliveryEditor> {
  late final summary = TextEditingController(
    text: TaskJournal.extractSummary(widget.materials),
  );
  final newAction = TextEditingController();
  late final actions = {
    for (final idea in TaskJournal.suggestedActions(widget.materials))
      widget.journal.actionId(idea.original): (
        original: idea.original,
        text: TextEditingController(text: idea.title),
      ),
  };
  late Future<List<SavedJournalAction>> saved = widget.journal.savedActions();
  final selected = <String>{};
  bool busy = false;
  late bool hasJournal = widget.hasJournal;
  bool edited = false;
  Future<void> _back(bool popped, Object? result) async {
    if (popped || busy || !edited) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('放弃未保存的修改？'),
        content: const Text('已经加入的待办会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('放弃修改'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续编辑'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  void _edited(String _) {
    if (!edited) setState(() => edited = true);
  }

  String? notice;

  @override
  void dispose() {
    summary.dispose();
    newAction.dispose();
    for (final action in actions.values) {
      action.text.dispose();
    }
    super.dispose();
  }

  void _add() {
    final text = newAction.text.trim();
    if (text.isEmpty) return;
    final id = widget.journal.actionId(text);
    setState(() {
      actions.putIfAbsent(
        id,
        () => (original: text, text: TextEditingController(text: text)),
      );
      newAction.clear();
      edited = true;
    });
  }

  Future<void> _saveActions(Set<String> pending) async {
    final chosen = [
      for (final (id, action) in actions.entries.map((e) => (e.key, e.value)))
        if (pending.contains(id))
          (original: action.original, title: action.text.text.trim()),
    ];
    if (chosen.isEmpty) return;
    if (newAction.text.trim().isNotEmpty) {
      setState(() => notice = '请先点加号把新事项放入清单，再勾选要保存的待办。');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('加入本机待办？'),
        scrollable: true,
        content: Text(
          [
            for (final action in chosen) '• ${action.title}',
            '',
            '保存为未定时间的待办，可稍后安排时间。',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('保存这些待办'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    await _act(() async {
      final count = await widget.journal.saveActions(widget.materials, chosen);
      selected.clear();
      notice = count == 0 ? '这些待办已保存。' : '已加入 $count 项本机待办。';
    });
  }

  Future<void> _saveJournal() => _act(() async {
    if (!hasJournal && newAction.text.trim().isNotEmpty) _add();
    final journal = widget.journal;
    // A saved item replaces its original suggestion, even after reopening.
    // It may also be a task the person added without a matching excerpt.
    final reviewed = hasJournal ? const <SavedJournalAction>[] : await saved;
    if (!mounted) return;
    final savedIds = {for (final item in reviewed) item.id};
    final receipt = await journal.createDraft(
      widget.materials,
      summary: summary.text,
      reviewedActions: reviewed,
      actions: [
        for (final entry in actions.entries)
          if (!savedIds.contains(entry.key) &&
              entry.value.text.text.trim().isNotEmpty)
            entry.value.text.text.trim(),
        for (final item in reviewed)
          if (item.status != AgentTaskStatus.succeeded &&
              item.status != AgentTaskStatus.cancelled)
            item.title,
      ],
    );
    if (!mounted) return;
    setState(() {
      hasJournal = true;
      edited = false;
    });
    final repository = journal.runner.runtime.repository;
    if (receipt.entryId case final id?) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => RecordDetail(repository: repository, entryId: id),
        ),
      );
    } else {
      await openRecordEditor(
        context,
        repository,
        recoveredDraft: receipt.draft!,
      );
    }
  });

  Future<void> _act(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await action();
    } catch (error) {
      notice = error is RecordConflict ? error.message : '有些内容未能保存，请查看后重试。';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          saved = widget.journal.savedActions();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !edited && !busy,
    onPopInvokedWithResult: _back,
    child: Scaffold(
      appBar: AppBar(title: const Text('整理摘要和待办')),
      body: SafeArea(
        child: FutureBuilder<List<SavedJournalAction>>(
          future: saved,
          builder: (context, snapshot) {
            final delivered = {
              for (final item in snapshot.data ?? <SavedJournalAction>[])
                item.id: item,
            };
            // A batch can stop after committing some of its items. Use the
            // same receipts for the visible choices and the retry dialog.
            final ready =
                snapshot.connectionState == ConnectionState.done &&
                !snapshot.hasError;
            final pending = selected.difference(delivered.keys.toSet());
            final alreadySaved = selected.length - pending.length;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                TextField(
                  key: const Key('delivery-summary'),
                  controller: summary,
                  readOnly: hasJournal || busy,
                  onChanged: _edited,
                  minLines: 2,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: '摘要',
                    hintText: '写下想保留的重点',
                  ),
                ),
                const SizedBox(height: 20),
                Text('行动清单', style: Theme.of(context).textTheme.titleLarge),
                Text(
                  hasJournal
                      ? '手札已保留。勾选要另外加入本机待办的事项。'
                      : '未完成的事项随摘要存入手札。勾选后可另存为本机待办。',
                ),
                if (actions.isEmpty && delivered.isEmpty)
                  const Text('选中的素材里没有明确的待办。也可以自己补上。'),
                for (final entry in actions.entries)
                  if (!delivered.containsKey(entry.key))
                    Row(
                      children: [
                        Checkbox(
                          key: ValueKey('delivery-check:${entry.key}'),
                          semanticLabel: '选为待办',
                          value: selected.contains(entry.key),
                          onChanged: busy
                              ? null
                              : (value) => setState(() {
                                  if (value == true) {
                                    selected.add(entry.key);
                                  } else {
                                    selected.remove(entry.key);
                                  }
                                }),
                        ),
                        Expanded(
                          child: TextField(
                            controller: entry.value.text,
                            onChanged: _edited,
                            maxLength: 80,
                            enabled: !busy,
                            decoration: const InputDecoration(
                              labelText: '行动项',
                              counterText: '',
                            ),
                          ),
                        ),
                      ],
                    ),
                for (final item in delivered.values)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.title),
                    subtitle: Text(
                      '本机待办 · ${journalActionStatus(item.status)}',
                    ),
                  ),
                TextField(
                  controller: newAction,
                  onChanged: _edited,
                  maxLength: 80,
                  enabled: !busy,
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(
                    labelText: '自己补一项',
                    suffixIcon: IconButton(
                      tooltip: '加入行动清单',
                      onPressed: busy ? null : _add,
                      icon: const Icon(Icons.add),
                    ),
                  ),
                ),
                if (snapshot.hasError)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            saved = widget.journal.savedActions();
                          }),
                    child: const Text('没能核对已保存的待办，点此重新查看'),
                  ),
                if (ready && alreadySaved > 0 && pending.isNotEmpty)
                  Text('已保存 $alreadySaved 项，还有 ${pending.length} 项未保存。'),
                if (notice != null) Text(notice!),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: busy || !ready || pending.isEmpty
                          ? null
                          : () => _saveActions(pending),
                      child: const Text('加入所选待办'),
                    ),
                    OutlinedButton(
                      onPressed: busy || (!hasJournal && !ready)
                          ? null
                          : _saveJournal,
                      child: Text(hasJournal ? '打开已有手札' : '保存摘要与行动清单到手札'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
