import 'package:flutter/material.dart';

import '../ui/app_theme.dart';

typedef PlanMoment = ({
  String title,
  DateTime at,
  String source,
  DateTime? end,
});
typedef AgendaHint = ({String headline, String reason, String action});
typedef AgendaContext = ({
  List<String> memories,
  ({String tip, String source})? weather,
  int records,
  int completed,
  Future<void> Function() dismiss,
  VoidCallback write,
});

const agendaDismissId = 'agenda-suggestion-today';

String _time(DateTime time) => time.toString().substring(11, 16);
String _basis(PlanMoment plan) =>
    '${plan.source} · ${plan.at.month}月${plan.at.day}日 ${_time(plan.at)}  ${plan.title}';

/// Calendar intervals are half-open. A task has a start time and no duration.
/// Return indices so two identically named tasks stay independently editable.
({int first, int second})? firstConflict(DateTime now, List<PlanMoment> plans) {
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final order = [
    for (final (i, p) in plans.indexed)
      if (p.at.isBefore(tomorrow) &&
          (p.end?.isAfter(now) ?? !p.at.isBefore(now)))
        i,
  ]..sort((a, b) => plans[a].at.compareTo(plans[b].at));
  for (var i = 1; i < order.length; i++) {
    final a = plans[order[i - 1]];
    final b = plans[order[i]];
    if (a.at.isAtSameMomentAs(b.at) || a.end?.isAfter(b.at) == true) {
      return (first: order[i - 1], second: order[i]);
    }
  }
  return null;
}

/// All inputs are local display data. Suggestions do not start tools or send notifications.
AgendaHint? suggestNext(
  DateTime now,
  List<PlanMoment> plans,
  AgendaContext context, {
  AgendaHint? external,
  Set<String> visibleTitles = const {},
}) {
  final upcoming =
      plans
          .where((p) => p.at.isAfter(now) && DateUtils.isSameDay(p.at, now))
          .toList()
        ..sort((a, b) => a.at.compareTo(b.at));
  final next = upcoming.firstOrNull;
  final clash = firstConflict(now, plans);
  if (clash != null) {
    final a = plans[clash.first];
    final b = plans[clash.second];
    return (
      headline: '${_time(b.at)} 的安排有重叠，看看时间',
      reason: '${_basis(a)}\n${_basis(b)}',
      action: '查看安排',
    );
  }
  if (next != null) {
    final minutes = (next.at.difference(now).inSeconds / 60).ceil().clamp(
      1,
      1440,
    );
    if (minutes <= 90) {
      final evidence = <String>[_basis(next)];
      final outside = RegExp(
        '出门|散步|跑步|出发|接送|骑行|爬山|取件|接孩子|去车站|户外',
      ).hasMatch(next.title);
      if (outside && context.weather != null) {
        evidence.add(context.weather!.source);
      }
      final topic = RegExp(
        '跑步|散步|骑行|游泳|接孩子|读书|阅读|钢琴|取件|复诊|晨练|摄影|爬山',
      ).firstMatch(next.title)?.group(0);
      if (topic != null) {
        final match = context.memories
            .where((m) => m.contains(topic))
            .firstOrNull;
        if (match != null) evidence.add('已确认记忆 · $match');
      }
      final tip = outside && context.weather != null
          ? context.weather!.tip
          : evidence.length > 1
          ? '有一条相关记忆'
          : null;
      return (
        headline: tip == null
            ? '${visibleTitles.contains(next.title) ? '下一项' : next.title} · $minutes 分钟后'
            : '还有 $minutes 分钟，$tip',
        reason: evidence.join('\n'),
        action: '查看安排',
      );
    }
  }
  if (external != null) return external;
  final overdue =
      plans.where((p) => p.end == null && !p.at.isAfter(now)).toList()
        ..sort((a, b) => b.at.compareTo(a.at));
  if (overdue.isNotEmpty) {
    return (
      headline: '有 ${overdue.length} 项已到时间，完成或改期',
      reason: _basis(overdue.first),
      action: '处理待办',
    );
  }
  if (now.hour >= 18 && context.completed > 0 && context.records == 0) {
    return (
      headline: '今天完成了 ${context.completed} 项，记两句吧',
      reason: '本机待办 · 今日完成 ${context.completed} 项\n生活记录 · 今天还没有记录',
      action: '写今天',
    );
  }
  return null;
}

class AgendaSuggestion extends StatefulWidget {
  const AgendaSuggestion({
    super.key,
    required this.hint,
    required this.open,
    required this.dismiss,
  });
  final AgendaHint hint;
  final VoidCallback open;
  final Future<void> Function() dismiss;
  @override
  State<AgendaSuggestion> createState() => _AgendaSuggestionState();
}

class _AgendaSuggestionState extends State<AgendaSuggestion> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final accent = context.tianlai.accentText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => setState(() => expanded = !expanded),
                child: Row(
                  children: [
                    Icon(Icons.schedule_rounded, color: accent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.hint.headline,
                        maxLines: expanded ? null : 2,
                        overflow: expanded ? null : TextOverflow.ellipsis,
                        style: t.bodyMedium?.copyWith(
                          color: accent,
                          fontWeight: TianlaiType.emphasis,
                        ),
                      ),
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: '今天收起建议',
              onPressed: widget.dismiss,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
        if (expanded) ...[
          Text(widget.hint.reason, style: t.bodyMedium),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: widget.open,
              child: Text(widget.hint.action),
            ),
          ),
        ],
        const TianlaiRule(),
      ],
    );
  }
}
