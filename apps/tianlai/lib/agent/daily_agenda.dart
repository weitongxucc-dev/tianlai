import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../companion/companion_memory.dart';
import '../ui/app_theme.dart';
import 'agenda_suggestion.dart';
import 'daylight_scale.dart';
import 'follow_ups.dart';
import 'phone_agenda.dart';
import 'review_reminders.dart';

String briefDate(DateTime day) =>
    '${day.month}月${day.day}日  星期${'一二三四五六日'[day.weekday - 1]}';

typedef _Line = ({
  String title,
  DateTime? at,
  DateTime? end,
  FollowUp? task,
  String group,
  String hint,
});

class DailyAgenda extends StatefulWidget {
  const DailyAgenda({
    super.key,
    required this.items,
    this.open,
    this.controls,
    this.edit,
    this.summary,
    this.suggestion,
    this.pausedUntil = const {},
    this.onPauseSuggestion,
    this.onOpenMemory,
    this.currentMemories = const [],
    this.stoppedOverdue = const {},
    this.snoozedOverdue = const {},
    this.onStopOverdue,
    this.onSnoozeOverdue,
    this.onResumeOverdue,
    this.externalHint,
    this.agendaDate,
    this.now,
  });
  final List<FollowUp> items;
  final Widget? summary;
  final AgendaContext? suggestion;
  final Map<AgendaKind, DateTime> pausedUntil;
  final ValueChanged<AgendaKind>? onPauseSuggestion;
  final ValueChanged<CompanionMemory>? onOpenMemory;
  final Iterable<CompanionMemory> currentMemories;
  final Set<String> stoppedOverdue;
  final Map<String, DateTime> snoozedOverdue;
  final ValueChanged<FollowUp>? onStopOverdue;
  final ValueChanged<FollowUp>? onSnoozeOverdue;
  final void Function(FollowUp, DateTime)? onResumeOverdue;
  final AgendaHint? externalHint;
  final DateTime? agendaDate;
  final Future<void> Function()? open;
  final Widget Function(FollowUp item)? controls;
  final ValueChanged<FollowUp>? edit;
  final DateTime Function()? now;
  @override
  State<DailyAgenda> createState() => _DailyAgendaState();
}

class _DailyAgendaState extends State<DailyAgenda> with WidgetsBindingObserver {
  bool enabled = false;
  bool busy = false;
  String? error;
  bool? taskAccess;
  int accessEpoch = 0;
  bool get hasReminders => widget.items.any((item) => item.remind);

  Future<void> _checkAccess() async {
    final request = ++accessEpoch;
    if (!hasReminders) return;
    final value = await ReviewReminders.taskAccess();
    if (mounted && request == accessEpoch) setState(() => taskAccess = value);
  }

  @override
  void didUpdateWidget(DailyAgenda oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (hasReminders != oldWidget.items.any((t) => t.remind)) {
      taskAccess = null;
      _checkAccess();
    }
  }

  List<CalendarEntry> events = [];
  DateTime? calendarDay;
  DateTime? _requestedDay;
  int epoch = 0;
  late final Timer clock;
  DateTime get now => (widget.now ?? DateTime.now)();
  bool get compact => widget.open != null;
  Object? _expanded;
  final _folded = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    agendaChanges.addListener(_read);
    _read();
    clock = Timer.periodic(const Duration(minutes: 1), (_) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (!mounted ||
          lifecycle == AppLifecycleState.hidden ||
          lifecycle == AppLifecycleState.paused) {
        return;
      }
      if (!DateUtils.isSameDay(_requestedDay, now) && !busy) {
        _read();
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    clock.cancel();
    epoch++;
    WidgetsBinding.instance.removeObserver(this);
    agendaChanges.removeListener(_read);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      epoch++;
      setState(() {
        calendarDay = null;
        events = [];
      });
    } else if (state == AppLifecycleState.resumed && !busy) {
      _read();
    }
  }

  Future<void> _read() async {
    // During a home day change the old agenda is replaced by the new day's
    // snapshot. Let the new agenda read the calendar when it mounts.
    if (widget.agendaDate != null &&
        !DateUtils.isSameDay(widget.agendaDate, now)) {
      return;
    }
    _checkAccess();
    final ticket = ++epoch;
    final day = now;
    _requestedDay = day;
    try {
      final on = await agendaEnabled();
      if (!mounted || ticket != epoch) return;
      setState(() {
        enabled = on;
        calendarDay = null;
        events = [];
        error = null;
      });
      if (!on) return;
      final rows = await todayCalendar();
      if (!mounted || ticket != epoch || !DateUtils.isSameDay(day, now)) return;
      setState(() {
        calendarDay = day;
        events = rows;
      });
    } on MissingPluginException {
      if (mounted && ticket == epoch) {
        setState(() {
          enabled = false;
          events = [];
        });
      }
    } on PlatformException catch (e) {
      if (mounted && ticket == epoch) {
        setState(() {
          events = [];
          if (e.code == 'denied') enabled = false;
          error = '暂时无法查看日历，请检查系统权限。';
        });
      }
    }
  }

  Future<void> _toggle() async {
    if (busy) return;
    if (!enabled) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('显示今日日历？'),
          scrollable: true,
          content: const Text(
            '系统会授予日历读取权限。陪伴首页、简报和连接应用只查今天可见的日程标题与时间，留在本机，不交给模型。可随时停止显示，系统授权可在应用设置中撤回。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('继续'),
            ),
          ],
        ),
      );
      if (!mounted || yes != true) return;
    }
    setState(() {
      busy = true;
      events = [];
    });
    epoch++;
    try {
      if (!await setAgendaEnabled(!enabled) && mounted) {
        setState(() => error = '未获得日历权限，待办仍可使用。');
      }
    } on PlatformException {
      if (mounted) setState(() => error = '日历暂不可用，请检查系统权限。');
    } on MissingPluginException {
      if (mounted) setState(() => error = '设备暂不支持日历。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<_Line> _lines(DateTime time) {
    final lines = <_Line>[
      for (final item in widget.items)
        (
          title: item.task.title,
          at: item.at,
          end: null,
          task: item,
          group: item.group(time),
          hint: item.source,
        ),
      for (final event in events.take(50))
        if (DateUtils.isSameDay(calendarDay, time))
          if (event.start.isBefore(
                DateTime(time.year, time.month, time.day + 1),
              ) &&
              event.end.isAfter(DateUtils.dateOnly(time)))
            (
              title: event.title,
              at: event.start,
              end: event.end,
              task: null,
              group: event.all
                  ? '全天'
                  : !event.end.isAfter(time)
                  ? '已结束'
                  : !event.start.isAfter(time)
                  ? '进行中'
                  : '今天',
              hint: '日历',
            ),
    ];
    final order = compact && (time.hour >= 11 || time.hour < 5)
        ? const ['进行中', '今天', '已到时间', '全天', '未定时间', '接下来', '已结束']
        : const ['进行中', '今天', '全天', '已到时间', '接下来', '未定时间', '已结束'];
    lines.sort((a, b) {
      final group = order.indexOf(a.group).compareTo(order.indexOf(b.group));
      if (group != 0) return group;
      final at = (a.at?.millisecondsSinceEpoch ?? 0).compareTo(
        b.at?.millisecondsSinceEpoch ?? 0,
      );
      return a.group == '已到时间' ? -at : at;
    });
    if (compact && (time.hour >= 11 || time.hour < 5)) {
      final due = lines.indexWhere((line) => line.group == '已到时间');
      if (due > 1) lines.insert(1, lines.removeAt(due));
    }
    return lines;
  }

  Future<void> _open() async {
    await widget.open!();
    if (mounted) await _read();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final time = now;
    final all = _lines(time);
    final scope = widget.suggestion;
    final timed = all
        .where(
          (line) =>
              line.at != null && line.group != '全天' && line.group != '已结束',
        )
        .toList();
    final plans = <PlanMoment>[
      for (final line in timed)
        (
          at: line.at!,
          title: line.title,
          source: line.task == null ? '日历' : '待办 · ${line.hint}',
          end: line.end,
        ),
    ];
    final clash = compact ? null : firstConflict(time, plans);
    final due = all.where((line) => line.group == '已到时间').length;
    final upcoming = all
        .where((line) => const ['今天', '进行中', '全天'].contains(line.group))
        .length;
    final shown = compact
        ? all.where((line) => line.group != '已结束').take(3).toList()
        : [...all];
    final choice = scope == null || !compact
        ? null
        : chooseAgendaSuggestion(
            time,
            plans,
            scope,
            external: widget.externalHint,
            pausedUntil: widget.pausedUntil,
            visibleTitles: {for (final line in shown) line.title},
            linkedMemories: {
              for (final (index, line) in timed.indexed)
                index: ?line.task?.memory,
            },
            currentMemories: widget.currentMemories,
            overdueIds: {
              for (final (index, line) in timed.indexed)
                if (line.task case final task?)
                  index: agendaOverdueId(task.task.id, line.at!),
            },
            stoppedOverdue: widget.stoppedOverdue,
            snoozedOverdue: widget.snoozedOverdue,
          );
    final overdueTask = choice?.overdueId == null
        ? null
        : timed
              .map((line) => line.task)
              .whereType<FollowUp>()
              .where(
                (task) =>
                    agendaOverdueId(task.task.id, task.at!) ==
                    choice!.overdueId,
              )
              .firstOrNull;
    if (clash != null) {
      shown.remove(timed[clash.first]);
      shown.remove(timed[clash.second]);
    }
    final large = MediaQuery.textScalerOf(context).scale(14) > 19;
    final morning = compact && time.hour >= 5 && time.hour < 11;
    final today = time.toString().substring(0, 10);
    final earlier = morning
        ? widget.items
              .where((item) => (item.dueDay?.compareTo(today) ?? 0) < 0)
              .length
        : 0;
    final header = Text(
      !compact && all.isNotEmpty
          ? '安排 · ${all.length} 项'
          : morning
          ? '今日晨报'
          : compact && time.hour >= 11 && time.hour < 18 && upcoming > 0
          ? (shown.first.group == '进行中' ? '进行中' : '接下来')
          : upcoming > 0
          ? '今天还有 $upcoming 项'
          : due > 0
          ? '$due 项待跟进'
          : '今日安排',
      style: t.titleLarge?.copyWith(fontWeight: TianlaiType.emphasis),
    );
    final action = TextButton(
      onPressed: compact ? _open : _read,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(compact ? '每日简报' : '刷新'),
          const SizedBox(width: 4),
          Icon(
            compact ? Icons.arrow_forward_rounded : Icons.refresh_rounded,
            size: 18,
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact) DaylightScale(now: time, moments: plans, open: _open),
        if (choice != null && scope != null)
          AgendaSuggestion(
            key: ValueKey((
              choice.kind,
              choice.hint.reason,
              choice.overdueId,
              choice.memoryRecord?.id,
              choice.memoryRecord?.revision,
            )),
            hint: choice.hint,
            kind: choice.kind,
            pause: widget.onPauseSuggestion,
            openMemory:
                choice.memoryRecord != null && widget.onOpenMemory != null
                ? () => widget.onOpenMemory!(choice.memoryRecord!)
                : null,
            stopOverdue: overdueTask != null && widget.onStopOverdue != null
                ? () => widget.onStopOverdue!(overdueTask)
                : null,
            snoozeOverdue: overdueTask != null && widget.onSnoozeOverdue != null
                ? () => widget.onSnoozeOverdue!(overdueTask)
                : null,
            dismiss: scope.dismiss,
            open: choice.kind == AgendaKind.review ? scope.write : _open,
          ),
        if (large)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [header, action],
          )
        else
          Row(
            children: [
              Expanded(child: header),
              if (compact && !morning && due > 0 && upcoming > 0)
                Text(
                  '$due 项待跟进',
                  style: t.bodySmall?.copyWith(color: colors.muted),
                ),
              action,
            ],
          ),
        if (morning)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                Text(
                  '今日待办 ${widget.items.where((item) => item.dueDay == today).length} 项',
                ),
                if (enabled &&
                    error == null &&
                    DateUtils.isSameDay(calendarDay, time))
                  Text(
                    events.length > 50
                        ? '日历 50+ 项'
                        : '日历 ${all.where((line) => line.task == null).length} 项',
                  ),
                if (earlier > 0)
                  Text(
                    '此前未完 $earlier 项',
                    style: t.bodyMedium?.copyWith(color: colors.accentText),
                  ),
              ],
            ),
          ),
        if (!compact && hasReminders && taskAccess == false)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '系统已关闭通知，待办仍保留',
                style: t.bodyMedium?.copyWith(color: colors.error),
              ),
              TextButton(
                onPressed: () async {
                  if (!await ReviewReminders.openSettings() && mounted) {
                    setState(() => error = '请到系统设置中开启天籁的通知。');
                  }
                },
                child: const Text('检查通知设置'),
              ),
            ],
          ),
        if (clash != null) ...[
          Text(
            '时间有重叠',
            style: t.titleMedium?.copyWith(color: colors.accentText),
          ),
          for (final i in [clash.first, clash.second])
            _overlap(plans[i], timed[i].task, time, large),
          const SizedBox(height: 10),
          const TianlaiRule(),
        ],
        if (shown.isEmpty && clash == null)
          InkWell(
            onTap: compact ? _open : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                widget.items.isEmpty
                    ? '还没有待办。${enabled ? '今天没有接下来的日程。' : '可以新建待办或连接日历。'}'
                    : '今天的安排已结束。',
                style: t.bodyMedium?.copyWith(color: colors.muted),
              ),
            ),
          ),
        if (compact)
          for (int i = 0; i < shown.length; i++)
            _row(shown[i], time, i == 0, large, i)
        else
          ..._sections(shown, time, large),
        if (!compact) ...[
          const SizedBox(height: 16),
          const TianlaiRule(),
          ?widget.summary,
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: enabled,
            onChanged: busy ? null : (_) => _toggle(),
            title: const Text('显示今日日历'),
            subtitle: Text(
              enabled
                  ? '仅本机 · ${events.length > 50 ? '前 50 项' : '${events.length} 项日程'}'
                  : '按需读取标题与时间',
            ),
          ),
          if (error != null || enabled)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  try {
                    await phoneChannel.invokeMethod<void>('appSettings');
                  } on PlatformException {
                    if (mounted) setState(() => error = '请在手机设置中管理日历权限。');
                  } on MissingPluginException {
                    if (mounted) setState(() => error = '此设备不支持系统设置入口。');
                  }
                },
                child: const Text('管理系统权限'),
              ),
            ),
        ],
        if (error != null)
          Text(error!, style: t.bodyMedium?.copyWith(color: colors.error)),
      ],
    );
  }

  Iterable<Widget> _sections(
    List<_Line> rows,
    DateTime time,
    bool large,
  ) sync* {
    final groups = <String, List<_Line>>{};
    for (final line in rows) {
      (groups[line.group] ??= []).add(line);
    }
    final t = Theme.of(context).textTheme;
    final colors = context.tianlai;
    for (final MapEntry(key: group, value: items) in groups.entries) {
      final folded = _folded.contains(group);
      yield const TianlaiRule();
      yield Semantics(
        button: true,
        expanded: !folded,
        child: InkWell(
          key: ValueKey('brief-section-$group'),
          onTap: () => setState(() {
            if (!_folded.remove(group)) _folded.add(group);
          }),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    group,
                    style: t.titleMedium?.copyWith(color: colors.accentText),
                  ),
                ),
                Text('${items.length} 项', style: t.bodySmall),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: folded ? -.25 : 0,
                  duration: tianlaiMotionDuration(context),
                  curve: TianlaiMotion.curve,
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: colors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      yield TianlaiReveal(
        key: ValueKey('brief-list-$group'),
        child: folded
            ? const SizedBox(width: double.infinity)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, line) in items.indexed)
                    _row(
                      line,
                      time,
                      line == rows.first,
                      large,
                      i,
                      last: i == items.length - 1,
                    ),
                ],
              ),
      );
    }
  }

  Widget _overlap(PlanMoment plan, FollowUp? task, DateTime time, bool large) {
    String clockOf(DateTime date) => DateUtils.isSameDay(date, time)
        ? date.toString().substring(11, 16)
        : '${date.month}/${date.day} ${date.toString().substring(11, 16)}';
    final range = plan.end == null
        ? clockOf(plan.at)
        : '${clockOf(plan.at)}–${clockOf(plan.end!)}';
    final t = Theme.of(context).textTheme;
    final detail = [
      range,
      task == null ? '日历 · 只读' : task.source,
      if (task?.remind == true) _reminderLabel(task!, time),
    ].where((s) => s.isNotEmpty).join(' · ');
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(plan.title, style: t.bodyLarge),
        Text(
          detail,
          style: t.bodySmall?.copyWith(color: context.tianlai.muted),
        ),
      ],
    );
    final actions = task == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.edit != null)
                TextButton(
                  onPressed: () => widget.edit!(task),
                  child: const Text('调整待办'),
                ),
              if (widget.controls != null) widget.controls!(task),
            ],
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [info, ?actions],
            )
          : Row(
              children: [
                Expanded(child: info),
                ?actions,
              ],
            ),
    );
  }

  String _reminderLabel(FollowUp item, DateTime time) {
    final delivery = ReviewReminders.delivery(item);
    if (delivery == null || !delivery.isAfter(time)) return '';
    if (taskAccess == false) return '通知已关闭';
    if (taskAccess == null) return '提醒权限待核对';
    if (delivery != item.at) {
      final day = DateUtils.isSameDay(time, delivery)
          ? '今天'
          : '${delivery.month}月${delivery.day}日';
      return '静默顺延至$day 09:00';
    }
    return '已设提醒';
  }

  Widget _row(
    _Line line,
    DateTime time,
    bool first,
    bool large,
    int index, {
    bool last = false,
  }) {
    final t = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final at = line.at;
    final task = line.task;
    final overdueId = task == null || at == null
        ? null
        : agendaOverdueId(task.task.id, at);
    final snooze = widget.snoozedOverdue[overdueId];
    final deferred =
        compact &&
        snooze?.isAfter(time) == true &&
        !widget.stoppedOverdue.contains(overdueId);
    final today = DateUtils.isSameDay(at, time);
    final yesterday = DateTime(time.year, time.month, time.day - 1);
    final yesterdayOnly = task?.day == yesterday.toString().substring(0, 10);
    final fromYesterday =
        task != null && (yesterdayOnly || DateUtils.isSameDay(at, yesterday));
    final clock = at?.toString().substring(11, 16);
    final stamp = compact && fromYesterday
        ? '昨天'
        : task?.day != null
        ? task!.day!.substring(5).replaceFirst('-', '/')
        : line.group == '全天'
        ? '全天'
        : at == null
        ? '待定'
        : today
        ? clock!
        : '${at.month}/${at.day}';
    final active = first && const ['今天', '进行中', '全天'].contains(line.group);
    final secondary = [
      if (task?.day != null) '仅日期',
      if (!today && at != null && line.group != '全天') clock!,
      if (compact && (line.group == '已到时间' || line.group == '进行中')) line.group,
      if (deferred) '已延后建议',
      if (task?.remind == true) _reminderLabel(task!, time),
    ].where((label) => label.isNotEmpty).join(' · ');
    final label = Text(
      stamp,
      style:
          (stamp.contains(':') || stamp.contains('/')
                  ? numerals(t.titleMedium!)
                  : t.bodyMedium!)
              .copyWith(
                color: active ? colors.accentText : colors.muted,
                fontWeight: active ? TianlaiType.emphasis : TianlaiType.body,
              ),
    );
    final identity = task?.task.id ?? (line.title, line.at, line.end, index);
    final expanded = compact && _expanded == identity;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          line.title,
          maxLines: compact && !expanded ? 2 : null,
          overflow: compact && !expanded ? TextOverflow.ellipsis : null,
          style: t.bodyLarge?.copyWith(
            fontWeight: active ? TianlaiType.emphasis : TianlaiType.body,
          ),
        ),
        if (secondary.isNotEmpty || !large && !compact && task != null)
          Text(
            [
              if (!large && !compact && task != null) line.hint,
              if (secondary.isNotEmpty) secondary,
            ].join(' · '),
            style: t.bodySmall?.copyWith(color: colors.muted),
          ),
      ],
    );
    final source = Text(
      line.hint,
      style: t.bodySmall?.copyWith(color: colors.muted),
    );
    if (compact) {
      final details = task == null
          ? (line.group == '全天'
                ? '全天'
                : '${followUpTime(line.at)} – ${followUpTime(line.end)}')
          : task.scheduleLabel;
      final accent = active || expanded ? colors.accentText : colors.muted;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: expanded,
            child: InkWell(
              key: ValueKey('agenda-moment-$index'),
              onTap: () =>
                  setState(() => _expanded = expanded ? null : identity),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 58),
                child: Row(
                  children: [
                    if (!large)
                      SizedBox(
                        width: MediaQuery.textScalerOf(context).scale(53),
                        child: label,
                      ),
                    SizedBox(
                      width: 24,
                      height: 58,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 1,
                            color: colors.accentText.withValues(alpha: .22),
                          ),
                          Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: active || expanded
                                  ? accent
                                  : colors.surface,
                              border: Border.all(color: accent, width: 1.5),
                              boxShadow: active || expanded
                                  ? [
                                      BoxShadow(
                                        color: accent.withValues(alpha: .12),
                                        spreadRadius: 4,
                                      ),
                                    ]
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (large) label,
                            content,
                            if (expanded || line.hint != '手动填写') source,
                          ],
                        ),
                      ),
                    ),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 20,
                      color: accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: EdgeInsets.only(
                left: large
                    ? 0
                    : MediaQuery.textScalerOf(context).scale(53) + 32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task == null ? '只读日历 · $details' : details,
                    style: t.bodyMedium,
                  ),
                  if (deferred) Text('首页建议延后至 ${followUpTime(snooze)}'),
                  Wrap(
                    children: [
                      if (deferred && widget.onResumeOverdue != null)
                        TextButton(
                          onPressed: () =>
                              widget.onResumeOverdue!(task!, snooze!),
                          child: const Text('恢复首页建议'),
                        ),
                      if (task != null && widget.edit != null)
                        TextButton(
                          onPressed: () => widget.edit!(task),
                          child: const Text('调整待办'),
                        ),
                      TextButton(onPressed: _open, child: const Text('查看全部安排')),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
    }
    final control = task == null ? null : widget.controls!(task);
    final marker = Icon(
      task == null
          ? Icons.calendar_today_outlined
          : active
          ? Icons.radio_button_checked_rounded
          : Icons.radio_button_unchecked_rounded,
      size: 16,
      color: active ? colors.accentText : colors.muted,
    );
    final columnWidth = MediaQuery.textScalerOf(context).scale(56);
    final railColor = colors.accentText.withValues(alpha: .26);
    return InkWell(
      key: task == null ? null : ValueKey('brief-task-${task.task.id}'),
      onTap: task == null || widget.edit == null
          ? null
          : () => widget.edit!(task),
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: EdgeInsets.symmetric(vertical: large ? 4 : 0),
        alignment: Alignment.centerLeft,
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [label, marker, source],
                        ),
                      ),
                      ?control,
                    ],
                  ),
                  content,
                ],
              )
            : Stack(
                children: [
                  Positioned(
                    left: columnWidth,
                    top: 0,
                    bottom: 0,
                    width: 20,
                    child: Column(
                      children: [
                        Expanded(
                          child: SizedBox(
                            width: 1,
                            child: ColoredBox(
                              color: index > 0 ? railColor : Colors.transparent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        marker,
                        const SizedBox(height: 3),
                        Expanded(
                          child: SizedBox(
                            width: 1,
                            child: ColoredBox(
                              color: last ? Colors.transparent : railColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        SizedBox(width: columnWidth, child: label),
                        const SizedBox(width: 30),
                        Expanded(child: content),
                        const SizedBox(width: 6),
                        control ?? source,
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
