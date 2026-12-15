import 'package:flutter/material.dart';
import '../records/record.dart';
import '../ui/editor_scaffold.dart';
import 'agent_provider.dart';
import 'agent_runtime.dart';
import 'agent_tools.dart';
import 'task_revision.dart';

class TaskRevisionScreen extends StatefulWidget {
  const TaskRevisionScreen({
    super.key,
    required this.initial,
    required this.plan,
  });
  final TaskRevision plan;
  final TaskRemainder initial;

  @override
  State<TaskRevisionScreen> createState() => _RevisionScreenState();
}

class _RevisionScreenState extends State<TaskRevisionScreen> {
  late TaskRemainder draft = widget.initial;
  final request = TextEditingController();
  final scroll = ScrollController();
  final cancel = AgentCancellationToken();
  String? error;
  bool busy = false, saving = false;
  TaskRevision get plan => widget.plan;
  @override
  void dispose() {
    cancel.cancelled = true;
    request.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _change(
    Future<TaskRemainder> Function() action, {
    bool online = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final next = await action();
      if (!mounted) return;
      if (online && next.labels.join('\n') == draft.labels.join('\n')) {
        throw const RecordConflict('还没有改动，请补充想改哪一步。');
      }
      setState(() {
        draft = next;
        if (online) request.clear();
      });
      if (online && scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is RecordConflict
              ? e.message
              : '没有改动原计划。可以直接点选步骤调整，或稍后再试。',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    if (busy || saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await plan.save(draft);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is RecordConflict ? e.message : '未能保存，原计划已保留。';
        });
      }
    }
  }

  Future<void> _edit(int index) async {
    FocusScope.of(context).unfocus();
    final picked = await showModalBottomSheet<PlanInput>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => _ReadStep(
        sources: plan.sources(draft, index),
        input: index == draft.inputs.length ? null : draft.inputs[index],
      ),
    );
    if (picked != null && mounted) {
      await _change(() => draft.put(index, picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final online = AgentRuntime.describeProvider(plan.provider);
    final canSave = draft.changed && !busy && request.text.trim().isEmpty;
    return TianlaiEditorScaffold(
      title: '调整计划',
      changed: draft.changed || request.text.trim().isNotEmpty,
      saving: saving,
      onSave: canSave ? _save : null,
      errorText: error,
      body: ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
        children: [
          Text(plan.title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          for (final label in plan.finished)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text('已完成 · $label')),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text('接下来', style: theme.textTheme.titleMedium),
          for (final (i, label) in draft.labels.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Text(
                '${plan.done + i + 1}',
                style: theme.textTheme.titleLarge,
              ),
              title: Text(label),
              onTap: busy || saving ? null : () => _edit(i),
              trailing: IconButton(
                tooltip: '移除第 ${plan.done + i + 1} 步',
                onPressed: busy || saving || draft.labels.length == 1
                    ? null
                    : () => _change(() => draft.remove(i)),
                icon: const Icon(Icons.remove_circle_outline, size: 21),
              ),
            ),
          Row(
            children: [
              TextButton.icon(
                icon: const Icon(Icons.add, size: 19),
                onPressed: busy || saving
                    ? null
                    : () => _edit(draft.inputs.length),
                label: const Text('加一步'),
              ),
              const Spacer(),
              if (draft.changed)
                TextButton(
                  onPressed: busy || saving
                      ? null
                      : () => setState(() {
                          draft = widget.initial;
                          error = null;
                        }),
                  child: const Text('恢复原计划'),
                ),
            ],
          ),
          if (online.configured) ...[
            const Divider(height: 30),
            Text('也可以说说想怎么改', style: theme.textTheme.titleMedium),
            TextField(
              controller: request,
              minLines: 1,
              maxLines: 4,
              enabled: !busy && !saving,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '例如，去掉照片，换成前一天的步数',
                border: InputBorder.none,
              ),
            ),
            Text(
              '只把这句话和步骤类型、顺序及范围发给${online.customDestination ?? online.name}。手札和查找结果留在本机。',
              style: theme.textTheme.bodySmall,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: busy || saving || request.text.trim().isEmpty
                    ? null
                    : () {
                        FocusScope.of(context).unfocus();
                        _change(
                          () => plan.propose(draft, request.text, cancel),
                          online: true,
                        );
                      },
                child: Text(busy ? '正在调整…' : '预览调整'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            draft.changed
                ? '请核对上方的新安排。保存后回到对话，点运行或继续才会开始。'
                : '点步骤可修改。已完成的内容会保留。',
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _ReadStep extends StatefulWidget {
  const _ReadStep({required this.sources, this.input});
  final List<int> sources;
  final PlanInput? input;
  @override
  State<_ReadStep> createState() => _ReadStepState();
}

class _ReadStepState extends State<_ReadStep> {
  late String tool = widget.input?['tool'] as String? ?? 'search_records';
  late int? ref = widget.input?['fromStep'] as int?;
  late final query = TextEditingController(
    text: widget.input?['query'] as String?,
  );
  late int offset = widget.input?['dayOffset'] as int? ?? 0;
  late int days = widget.input?['days'] as int? ?? 7;
  late int limit =
      widget.input?['limit'] as int? ?? (tool == 'search_music_notes' ? 8 : 6);
  bool get media =>
      tool == 'search_album_photos' || tool == 'search_music_notes';
  bool get metrics => tool == 'query_life_metrics';

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Widget _count(
    String label,
    int value,
    int min,
    int max,
    ValueChanged<int> change,
    String caption,
  ) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        tooltip: '减少$label',
        onPressed: value > min ? () => setState(() => change(value - 1)) : null,
        icon: const Icon(Icons.remove),
      ),
      Text(caption),
      IconButton(
        tooltip: '增加$label',
        onPressed: value < max ? () => setState(() => change(value + 1)) : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final tools = AgentToolRegistry.readOnlyToolNames.where(
      (t) => t != 'get_record' || widget.sources.isNotEmpty || t == tool,
    );
    final hasQuery = tool != 'get_record' && !metrics;
    final canAdd =
        (tool != 'search_records' || query.text.trim().isNotEmpty) &&
        (tool != 'get_record' || ref != null);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.input == null ? '加一步' : '修改这一步',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            DropdownButton<String>(
              isExpanded: true,
              value: tool,
              items: [
                for (final name in tools)
                  DropdownMenuItem(
                    value: name,
                    child: Text(AgentToolRegistry.taskLabel(name)!),
                  ),
              ],
              onChanged: (value) {
                if (value == null || value == tool) return;
                setState(() {
                  tool = value;
                  query.clear();
                  offset = 0;
                  limit = tool == 'search_music_notes' ? 8 : 6;
                  days = 7;
                  if (tool == 'search_records') ref = null;
                  if (tool == 'get_record') ref ??= widget.sources.first;
                });
              },
            ),
            if (widget.sources.isNotEmpty && tool != 'search_records')
              DropdownButton<int>(
                isExpanded: true,
                value: ref ?? 0,
                items: [
                  if (tool != 'get_record')
                    const DropdownMenuItem(value: 0, child: Text('单独查找')),
                  for (final n in widget.sources)
                    DropdownMenuItem(value: n, child: Text('跟随第 $n 步选定的手札')),
                ],
                onChanged: (v) => setState(() {
                  ref = v == 0 ? null : v;
                  offset = 0;
                }),
              ),
            if (tool == 'get_record' && ref == null)
              const Text('可换成其他查找方式，或返回保留原手札。'),
            if (hasQuery)
              TextField(
                controller: query,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tool == 'search_records' ? '想查找什么？' : '关键词（可不填）',
                  border: InputBorder.none,
                ),
              ),
            if (ref != null && (media || metrics))
              _count(
                '查找日期',
                offset,
                -90,
                90,
                (v) => offset = v,
                offset == 0
                    ? '当天'
                    : offset < 0
                    ? '提前 ${-offset} 天'
                    : '往后 $offset 天',
              ),
            if (metrics && ref == null)
              _count('最近天数', days, 1, 90, (v) => days = v, '$days 天'),
            if (media)
              _count('最多查看', limit, 1, 12, (v) => limit = v, '$limit 条'),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: canAdd
                    ? () => Navigator.pop(context, <String, Object?>{
                        'tool': tool,
                        if (ref != null) 'fromStep': ref,
                        if (ref != null && (metrics || media) && offset != 0)
                          'dayOffset': offset,
                        if (hasQuery && query.text.trim().isNotEmpty)
                          'query': query.text.trim(),
                        if (metrics && ref == null) 'days': days,
                        if (media) 'limit': limit,
                      })
                    : null,
                child: const Text('放入计划'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
