import 'package:flutter/material.dart';

import '../companion/companion_memory.dart';
import '../ui/app_theme.dart';
import 'local_follow_up.dart';

typedef PlanMoment = ({
  String title,
  DateTime at,
  String source,
  DateTime? end,
});
typedef AgendaHint = ({String headline, String reason, String action});
typedef AgendaContext = ({
  Iterable<String> memories,
  ({String tip, String source})? weather,
  int records,
  int completed,
  Future<void> Function() dismiss,
  VoidCallback write,
});

const agendaDismissId = 'agenda-suggestion-today';
const agendaOverduePrefix = 'agenda-overdue:';

String agendaOverdueId(String taskId, DateTime at) =>
    '$agendaOverduePrefix$taskId:${at.millisecondsSinceEpoch}';

enum AgendaKind {
  weather('天气'),
  schedule('日程'),
  overdue('待办'),
  review('回顾'),
  external('关联事项');

  const AgendaKind(this.label);
  final String label;
  String get pauseId => 'agenda-pause-$name';
}

typedef AgendaChoice = ({
  AgendaKind kind,
  AgendaHint hint,
  String? memory,
  CompanionMemory? memoryRecord,
  String? overdueId,
});

String _time(DateTime time) => time.toString().substring(11, 16);
String _basis(PlanMoment plan) =>
    '${plan.source} · ${plan.at.month}月${plan.at.day}日 ${_time(plan.at)}  ${plan.title}';

// A time, a scheduling verb or a generic event label cannot identify a topic.
final _boilerplate = RegExp(
  r'今天|明天|今晚|明早|早上|早晨|上午|中午|下午|晚上|周末|(?:星期|周)[一二三四五六日天]|'
  r'\d{1,2}[:：]\d{2}|\d+点(?:半|\d+分)?|'
  r'记得|提醒|准备|安排|参加|计划|待办|事项|活动|会议|开会|例会|跟进|处理|完成|出门|出发|'
  r'\b(?:today|tomorrow|morning|evening|meeting|reminder|task)\b',
);
final _preference = RegExp(r'(?:喜欢|偏爱|习惯)([一-鿿]{2,})[。！!？?，,、\s]*$');
final _lineBreak = RegExp(r'[\r\n]');

/// Keep evidence intact. A shortened paragraph could lose a qualification or
/// display an unrelated private detail beside a calendar event.
bool isBriefAgendaMemory(String text) =>
    text.length <= 80 && !text.contains(_lineBreak);

String? _relatedMemory(
  PlanMoment plan,
  List<PlanMoment> plans,
  Iterable<String> memories,
) {
  final title = plan.title.trim().toLowerCase();
  if (plans.any(
    (other) =>
        other != plan &&
        DateUtils.isSameDay(other.at, plan.at) &&
        other.title.trim().toLowerCase() == title,
  )) {
    return null;
  }
  final topic = title
      .replaceAll(_boilerplate, ' ')
      .trim()
      .replaceFirst(RegExp('^去'), '')
      .trim();
  if (!RegExp(r'[一-鿿]{2}|[a-z]{2}').hasMatch(topic)) return null;
  final parts = topic.split(RegExp(r'\s+'));
  var best = 0;
  String? evidence;
  for (final memory in memories) {
    if (!isBriefAgendaMemory(memory)) continue;
    final text = memory.toLowerCase();
    // Require the qualified subject, not just a shared venue or activity.
    // A general preference can also apply to a more specific outing.
    if (!parts.every(text.contains)) {
      final preference = _preference.firstMatch(text)?[1];
      if (preference == null || !topic.endsWith(preference)) continue;
    }
    if (text.contains('《$topic》') && !title.contains('《$topic》')) continue;
    final score = CompanionMemoryStore.relevance(topic, memory);
    if (score == 0 || score < best) continue;
    if (score > best) {
      best = score;
      evidence = memory;
    } else {
      // Even identical words can belong to two different sources.
      evidence = null;
    }
  }
  return evidence;
}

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
}) => chooseAgendaSuggestion(
  now,
  plans,
  context,
  external: external,
  visibleTitles: visibleTitles,
)?.hint;

AgendaChoice? chooseAgendaSuggestion(
  DateTime now,
  List<PlanMoment> plans,
  AgendaContext context, {
  AgendaHint? external,
  Set<String> visibleTitles = const {},
  Map<AgendaKind, DateTime> pausedUntil = const {},
  Map<int, FollowUpMemory> linkedMemories = const {},
  Iterable<CompanionMemory> currentMemories = const [],
  Map<int, String> overdueIds = const {},
  Set<String> stoppedOverdue = const {},
  Map<String, DateTime> snoozedOverdue = const {},
}) {
  bool allowed(AgendaKind kind) => pausedUntil[kind]?.isAfter(now) != true;
  AgendaChoice choice(
    AgendaKind kind,
    AgendaHint hint, {
    String? memory,
    CompanionMemory? memoryRecord,
    String? overdueId,
  }) => (
    kind: kind,
    hint: hint,
    memory: memory,
    memoryRecord: memoryRecord,
    overdueId: overdueId,
  );
  final upcoming = [
    for (final (i, p) in plans.indexed)
      if (p.at.isAfter(now) && DateUtils.isSameDay(p.at, now)) i,
  ]..sort((a, b) => plans[a].at.compareTo(plans[b].at));
  final nextIndex = upcoming.firstOrNull;
  final next = nextIndex == null ? null : plans[nextIndex];
  final clash = firstConflict(now, plans);
  if (clash != null && allowed(AgendaKind.schedule)) {
    final a = plans[clash.first];
    final b = plans[clash.second];
    return choice(AgendaKind.schedule, (
      headline: '${_time(b.at)} 的安排有重叠，看看时间',
      reason: '${_basis(a)}\n${_basis(b)}',
      action: '查看安排',
    ));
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
      final weather = outside && allowed(AgendaKind.weather)
          ? context.weather
          : null;
      if (weather != null || allowed(AgendaKind.schedule)) {
        if (weather != null) evidence.add(weather.source);
        String? match;
        CompanionMemory? memoryRecord;
        if (allowed(AgendaKind.schedule)) {
          final bound = linkedMemories[nextIndex];
          if (bound != null) {
            memoryRecord = currentMemories
                .where(
                  (m) =>
                      m.id == bound.id &&
                      m.revision == bound.revision &&
                      m.enabled &&
                      m.usable &&
                      m.supersededBy == null &&
                      m.expiresAt?.isAfter(now) != false &&
                      isBriefAgendaMemory(m.text),
                )
                .singleOrNull;
            match = memoryRecord?.text;
          } else {
            match = _relatedMemory(next, plans, context.memories);
            if (match != null) {
              memoryRecord = currentMemories
                  .where((m) => m.text == match)
                  .singleOrNull;
            }
          }
        }
        if (match != null) evidence.add('已确认记忆 · $match');
        final tip = weather?.tip ?? (match == null ? null : '有一条相关记忆');
        return choice(
          weather == null ? AgendaKind.schedule : AgendaKind.weather,
          (
            headline: tip == null
                ? '${visibleTitles.contains(next.title) ? '下一项' : next.title} · $minutes 分钟后'
                : '还有 $minutes 分钟，$tip',
            reason: evidence.join('\n'),
            action: '查看安排',
          ),
          memory: match,
          memoryRecord: memoryRecord,
        );
      }
    }
  }
  if (external != null && allowed(AgendaKind.external)) {
    return choice(AgendaKind.external, external);
  }
  final overdue = [
    for (final (i, p) in plans.indexed)
      if (p.end == null &&
          !p.at.isAfter(now) &&
          snoozedOverdue[overdueIds[i]]?.isAfter(now) != true &&
          !stoppedOverdue.contains(overdueIds[i]))
        i,
  ]..sort((a, b) => plans[b].at.compareTo(plans[a].at));
  if (overdue.isNotEmpty && allowed(AgendaKind.overdue)) {
    return choice(AgendaKind.overdue, (
      headline: '有 ${overdue.length} 项已到时间，完成或改期',
      reason: _basis(plans[overdue.first]),
      action: '处理待办',
    ), overdueId: overdueIds[overdue.first]);
  }
  if (allowed(AgendaKind.review) &&
      now.hour >= 18 &&
      now.hour < 22 &&
      context.completed > 0 &&
      context.records == 0) {
    return choice(AgendaKind.review, (
      headline: '今天完成了 ${context.completed} 项，记两句吧',
      reason: '本机待办 · 今日完成 ${context.completed} 项\n生活记录 · 今天还没有记录',
      action: '写今天',
    ));
  }
  return null;
}

class AgendaSuggestion extends StatefulWidget {
  const AgendaSuggestion({
    super.key,
    required this.hint,
    required this.open,
    required this.dismiss,
    required this.kind,
    this.pause,
    this.openMemory,
    this.stopOverdue,
    this.snoozeOverdue,
  });
  final VoidCallback? stopOverdue;
  final VoidCallback? snoozeOverdue;
  final VoidCallback? openMemory;
  final AgendaKind kind;
  final ValueChanged<AgendaKind>? pause;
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
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: widget.open,
                child: Text(widget.hint.action),
              ),
              if (widget.openMemory case final openMemory?)
                TextButton(onPressed: openMemory, child: const Text('查看记忆原文')),
              if (widget.snoozeOverdue case final snooze?)
                TextButton(onPressed: snooze, child: const Text('稍后')),
              if (widget.stopOverdue case final stop?)
                TextButton(onPressed: stop, child: const Text('不再提示这项待办')),
              if (widget.pause case final pause?)
                TextButton(
                  onPressed: () => pause(widget.kind),
                  child: Text('暂停${widget.kind.label}建议 7 天'),
                ),
            ],
          ),
        ],
        const TianlaiRule(),
      ],
    );
  }
}

Future<DateTime?> pickOverdueSuggestionTime(
  BuildContext context, {
  required DateTime Function() clock,
  required String title,
}) async {
  final option = await showDialog<int>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('什么时候再提示？'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text('「$title」仍未完成时，到时会在首页重新提示。'),
        ),
        for (final (index, text) in ['30 分钟后', '明天 09:00', '选择日期和时间'].indexed)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, index),
            child: Text(text),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('取消'),
        ),
      ],
    ),
  );
  if (!context.mounted || option == null) return null;
  final now = clock();
  final soon = now.add(const Duration(minutes: 30));
  if (option == 0) return soon;
  if (option == 1) return DateTime(now.year, now.month, now.day + 1, 9);
  final last = DateTime(now.year > 2099 ? now.year : 2099, 12, 31);
  final initialDay = DateUtils.dateOnly(soon);
  final day = await showDatePicker(
    context: context,
    firstDate: DateUtils.dateOnly(now),
    lastDate: last,
    initialDate: initialDay.isAfter(last)
        ? DateUtils.dateOnly(now)
        : initialDay,
    currentDate: DateUtils.dateOnly(now),
    helpText: '选择再次提示的日期',
    cancelText: '取消',
    confirmText: '选时间',
  );
  if (!context.mounted || day == null) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(soon),
    helpText: '选择再次提示的时间',
    cancelText: '取消',
    confirmText: '确认延后',
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (time == null) return null;
  return DateTime(day.year, day.month, day.day, time.hour, time.minute);
}
