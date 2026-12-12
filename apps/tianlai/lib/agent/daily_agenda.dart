import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';
import 'agenda_suggestion.dart';
import 'follow_ups.dart';
import 'phone_sources_screen.dart';

String briefDate(DateTime day) =>
    '${day.month}月${day.day}日  星期${'一二三四五六日'[day.weekday - 1]}';

typedef CalendarEntry = ({
  String title,
  DateTime start,
  DateTime end,
  bool all,
});
typedef _Line = ({
  String title,
  DateTime? at,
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
    this.summary,
    this.suggestion,
    this.externalHint,
    this.now,
  });
  final List<FollowUp> items;
  final Widget? summary;
  final AgendaContext? suggestion;
  final AgendaHint? externalHint;
  final Future<void> Function()? open;
  final Widget Function(FollowUp item)? controls;
  final DateTime Function()? now;
  @override
  State<DailyAgenda> createState() => _DailyAgendaState();
}

class _DailyAgendaState extends State<DailyAgenda> with WidgetsBindingObserver {
  static final _calendarChanged = ValueNotifier<int>(0);
  bool enabled = false;
  bool busy = false;
  String? error;
  List<CalendarEntry> events = [];
  int epoch = 0;
  late final Timer clock;
  DateTime get now => (widget.now ?? DateTime.now)();
  bool get compact => widget.open != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _calendarChanged.addListener(_read);
    _read();
    var day = now;
    clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        return;
      }
      if (!DateUtils.isSameDay(day, now)) {
        day = now;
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
    _calendarChanged.removeListener(_read);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      epoch++;
      setState(() => events = []);
    } else if (state == AppLifecycleState.resumed && !busy) {
      _read();
    }
  }

  Future<void> _read() async {
    final ticket = ++epoch;
    final day = now;
    try {
      final on = await phoneChannel.invokeMethod<bool>('agendaStatus') == true;
      if (!mounted || ticket != epoch) return;
      setState(() {
        enabled = on;
        events = [];
        error = null;
      });
      if (!on) return;
      final values = await phoneChannel.invokeListMethod<Object?>(
        'agendaToday',
      );
      if (!mounted || ticket != epoch || !DateUtils.isSameDay(day, now)) return;
      final rows = <CalendarEntry>[];
      for (final value in values ?? const []) {
        if (value case {
          'title': final String title,
          'start': final int start,
          'end': final int end,
          'all': final bool all,
        }) {
          rows.add((
            title: title,
            start: DateTime.fromMillisecondsSinceEpoch(start),
            end: DateTime.fromMillisecondsSinceEpoch(end),
            all: all,
          ));
        }
      }
      setState(() => events = rows);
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
            '系统会授予日历读取权限。陪伴首页和简报只查今天可见的日程标题与时间，留在本机，不交给模型。可随时停止显示，系统授权可在应用设置中撤回。',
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
      if (enabled) {
        await phoneChannel.invokeMethod<void>('agendaOff');
      } else if (await phoneChannel.invokeMethod<bool>('agendaOn') != true) {
        if (mounted) setState(() => error = '未获得日历权限，待办仍可使用。');
        return;
      }
      _calendarChanged.value++;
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
          task: item,
          group: item.group(time),
          hint: item.source,
        ),
      for (final event in events.take(50))
        if (event.start.isBefore(
              DateTime(time.year, time.month, time.day + 1),
            ) &&
            event.end.isAfter(DateUtils.dateOnly(time)))
          (
            title: event.title,
            at: event.start,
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
    final hint = scope == null || !compact
        ? null
        : suggestNext(
            time,
            [
              for (final task in widget.items)
                if (task.at case final at?)
                  (
                    at: at,
                    title: task.task.title,
                    source: '待办 · ${task.source}',
                    end: null,
                  ),
              for (final event in events.take(50))
                if (!event.all && event.end.isAfter(time))
                  (
                    at: event.start,
                    title: event.title,
                    source: '日历',
                    end: event.end,
                  ),
            ],
            scope,
            external: widget.externalHint,
          );
    final due = all.where((line) => line.group == '已到时间').length;
    final upcoming = all
        .where((line) => const ['今天', '进行中', '全天'].contains(line.group))
        .length;
    final shown = compact
        ? all.where((line) => line.group != '已结束').take(3).toList()
        : all;
    final large = MediaQuery.textScalerOf(context).scale(14) > 19;
    final header = Text(
      compact && time.hour >= 11 && time.hour < 18 && upcoming > 0
          ? (shown.first.group == '进行中' ? '进行中' : '接下来')
          : upcoming > 0
          ? '今天还有 $upcoming 项'
          : due > 0
          ? '$due 项待跟进'
          : '今日安排',
      style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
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
        if (hint != null && scope != null)
          AgendaSuggestion(
            key: ValueKey(hint.reason.hashCode),
            hint: hint,
            dismiss: scope.dismiss,
            open: hint.action == '写今天' ? scope.write : _open,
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
              if (due > 0 && upcoming > 0)
                Text(
                  '$due 项待跟进',
                  style: t.bodySmall?.copyWith(color: colors.muted),
                ),
              action,
            ],
          ),
        if (shown.isEmpty)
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
        for (int i = 0; i < shown.length; i++) ...[
          if (!compact &&
              (i == 0
                  ? shown[i].group != '今天'
                  : shown[i].group != shown[i - 1].group))
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                shown[i].group,
                style: t.labelLarge?.copyWith(color: colors.muted),
              ),
            ),
          _row(shown[i], time, i == 0, large),
        ],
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

  Widget _row(_Line line, DateTime time, bool first, bool large) {
    final t = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final at = line.at;
    final task = line.task;
    final today = DateUtils.isSameDay(at, time);
    final clock = at?.toString().substring(11, 16);
    final stamp = task?.day != null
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
      if (line.group == '已到时间' || line.group == '进行中') line.group,
      if (task?.remind == true) '已设提醒',
    ].join(' · ');
    final label = Text(
      stamp,
      style:
          (stamp.contains(':') || stamp.contains('/')
                  ? numerals(t.titleMedium!)
                  : t.bodyMedium!)
              .copyWith(
                color: active ? colors.accentText : colors.muted,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          line.title,
          maxLines: compact ? 2 : null,
          overflow: compact ? TextOverflow.ellipsis : null,
          style: t.bodyLarge?.copyWith(
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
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
    final control = compact || task == null ? null : widget.controls!(task);
    final marker = Icon(
      task == null
          ? Icons.calendar_today_outlined
          : Icons.radio_button_unchecked_rounded,
      size: 16,
      color: active ? colors.accentText : colors.muted,
    );
    return InkWell(
      onTap: compact ? _open : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(vertical: 4),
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
            : Row(
                children: [
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(56),
                    child: label,
                  ),
                  marker,
                  const SizedBox(width: 10),
                  Expanded(child: content),
                  const SizedBox(width: 6),
                  control ?? source,
                ],
              ),
      ),
    );
  }
}
