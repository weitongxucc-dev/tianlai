import 'package:flutter/material.dart';

import '../connectors/connector_contract.dart';
import '../records/record.dart';
import '../ui/app_theme.dart';
import 'external_brief.dart';
import 'follow_ups.dart';

class ExternalBriefView extends StatefulWidget {
  const ExternalBriefView({
    super.key,
    required this.store,
    required this.items,
    required this.now,
    required this.edit,
    required this.importTask,
  });
  final FollowUpStore store;
  final List<FollowUp> items;
  final DateTime now;
  final Future<void> Function(FollowUp) edit;
  final Future<void> Function(ConnectorAccount, ConnectorItem) importTask;
  @override
  State<ExternalBriefView> createState() => _ExternalBriefViewState();
}

class _ExternalBriefViewState extends State<ExternalBriefView> {
  ExternalBrief get brief => widget.store.runtime.externalBrief;
  Future<List<BriefSource>>? sources;
  final busy = <String>{};
  final refreshing = <String>{};
  final notes = <String, String>{};
  final previews = <String, List<ConnectorItem>>{};
  @override
  void didUpdateWidget(ExternalBriefView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items != widget.items) sources = null;
  }

  Future<void> refresh(BriefSource source) async {
    final id = source.account.id;
    if (!busy.add(id)) return;
    setState(() {
      refreshing.add(id);
      notes.remove(id);
      previews.remove(id);
    });
    try {
      final result = await brief.refresh(source);
      if (!mounted) return;
      previews[id] = result.choices;
      final github = source.account.kind == ConnectorKind.githubIssues;
      notes[id] = [
        if (result.missing > 0)
          github
              ? '有 ${result.missing} 项未在最近 20 条中，状态未知。'
              : '有 ${result.missing} 项未找到，状态未知。',
        if (brief.pending(source).isEmpty && result.missing == 0)
          source.linked.isEmpty && result.choices.isEmpty
              ? '没有未完成的任务。'
              : source.linked.isNotEmpty
              ? '关联事项暂无变化。'
              : '',
      ].join();
    } on ConnectorFailure catch (e) {
      notes[id] = e.message;
    } catch (_) {
      notes[id] = '未能核对，请稍后重试。';
    } finally {
      if (mounted) {
        setState(() {
          busy.remove(id);
          refreshing.remove(id);
          sources = null;
        });
      }
    }
  }

  Future<void> decide(TaskChange change, bool apply) async {
    final id = change.remote.connectorId;
    if (!busy.add(id)) return;
    setState(() {});
    try {
      if (apply) {
        final done = change.remote.completed;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text(done ? '完成本机待办？' : '更新本机待办？'),
            content: Text(
              '${change.local.task.title}\n${done ? "将从待办中移除。" : diff(change)}\n${change.local.remind ? "到时提醒将随本机安排调整，没有具体时间时关闭。\n" : ""}不会修改外部来源。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('返回'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(done ? '确认完成' : '确认更新'),
              ),
            ],
          ),
        );
        if (!mounted || ok != true) return;
      }
      await brief.decide(change, apply: apply);
      notes[id] = apply ? '已处理本机待办。' : '已保留本机版本。';
    } catch (e) {
      if (mounted) {
        showFailure(context, e is RecordConflict ? e.message : '请重新核对来源和待办。');
      }
    } finally {
      if (mounted) setState(() => busy.remove(id));
    }
  }

  String diff(TaskChange change) {
    final local = change.local;
    final link = local.issue!;
    final item = change.remote;
    return [
      if (link.completed != item.completed)
        '状态  ${link.completed ? "已结束" : "进行中"} → ${item.completed ? (link.github ? "已关闭" : "已完成") : "重新开放"}',
      if (link.renamed(item)) '外部标题  ${item.title}',
      if (link.rescheduled(item)) ...[
        '到期  ${dueLabel(link.dueDay, link.dueAt)} → ${dueLabel(item.dueDay, item.dueAt)}',
        '本机  ${dueLabel(local.day, local.at)}',
      ],
    ].join('\n');
  }

  Widget group(BriefSource source) {
    final a = source.account;
    final working = busy.contains(a.id);
    final changes = brief.pending(source);
    final t = Theme.of(context).textTheme;
    final linked = source.linked.map((l) => l.issue!.externalId).toSet();
    final choices =
        previews[a.id]?.where((i) => !linked.contains(i.externalId)) ??
        <ConnectorItem>[];
    final today = widget.now.toString().substring(0, 10);
    final sections = <String, List<ConnectorItem>>{
      '今天到期': [],
      '已逾期': [],
      '未定时间': [],
      '之后到期': [],
    };
    for (final i in choices) {
      final d = i.dueDay ?? i.dueAt?.toString().substring(0, 10);
      final key = d == null
          ? '未定时间'
          : d.compareTo(today) < 0 || i.dueAt?.isBefore(widget.now) == true
          ? '已逾期'
          : d == today
          ? '今天到期'
          : '之后到期';
      sections[key]!.add(i);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TianlaiRule(),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.displayName, style: t.titleMedium),
            if (source.available)
              TextButton.icon(
                onPressed: working ? null : () => refresh(source),
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('核对外部事项'),
              ),
          ],
        ),
        if (!source.available)
          Text(
            a.status == ConnectorStatus.revoked
                ? '已撤销授权，保留本机待办。'
                : '来源已暂停或失效，保留本机待办。',
          )
        else ...[
          Text(
            [
              if (a.kind == ConnectorKind.githubIssues) '最近 20 条 · 含已关闭',
              if (source.last != null)
                '上次成功 ${followUpTime(source.last)}'
              else
                '仅手动读取',
            ].join('  '),
            style: t.bodySmall?.copyWith(color: context.tianlai.muted),
          ),
          if (refreshing.contains(a.id)) const LinearProgressIndicator(),
          if (notes[a.id] case final note? when note.isNotEmpty) Text(note),
          for (final change in changes) ...[
            const SizedBox(height: 10),
            Text(
              changeLabel(change),
              style: t.labelLarge?.copyWith(color: context.tianlai.accentText),
            ),
            Text(change.local.task.title, style: t.titleMedium),
            Text(diff(change)),
            Wrap(
              children: [
                TextButton(
                  onPressed: working ? null : () => widget.edit(change.local),
                  child: const Text('查看出处'),
                ),
                TextButton(
                  onPressed: working ? null : () => decide(change, false),
                  child: const Text('保留本机'),
                ),
                if (change.remote.completed ||
                    change.local.issue!.renamed(change.remote) ||
                    change.local.issue!.rescheduled(change.remote))
                  FilledButton.tonal(
                    onPressed: working ? null : () => decide(change, true),
                    child: Text(change.remote.completed ? '完成待办' : '更新待办'),
                  ),
              ],
            ),
          ],
          for (final entry in sections.entries)
            if (entry.value.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                key: PageStorageKey('${a.id}-${entry.key}'),
                initiallyExpanded: entry.key == '今天到期' || entry.key == '已逾期',
                title: Text('${entry.key} · ${entry.value.length}'),
                children: [
                  for (final i in entry.value)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(i.title),
                      subtitle: Text(dueLabel(i.dueDay, i.dueAt)),
                      trailing: const Icon(Icons.add_task_rounded),
                      onTap: working ? null : () => widget.importTask(a, i),
                    ),
                ],
              ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<BriefSource>>(
    // 重试时让 FutureBuilder 立即接收读取结果，包括下一帧前发生的失败。
    future: sources ??= brief.sources(widget.items),
    builder: (_, s) {
      if (s.connectionState == ConnectionState.waiting && s.hasError) {
        return const LinearProgressIndicator();
      }
      if (s.hasError) {
        return TextButton(
          onPressed: () {
            setState(() {
              sources = null;
            });
          },
          child: const Text('重新读取外部连接'),
        );
      }
      final rows = s.data ?? [];
      if (rows.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final row in rows) group(row), const TianlaiRule()],
      );
    },
  );
}
