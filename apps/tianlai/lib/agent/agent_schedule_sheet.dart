import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';
import 'agent_scheduler.dart';
import 'review_reminders.dart';

Future<void> showAgentScheduleSheet(
  BuildContext context,
  AgentScheduler scheduler,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => FractionallySizedBox(
    heightFactor: .85,
    child: _ScheduleSheet(scheduler: scheduler),
  ),
);

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _clock(int hour, [int minute = 0]) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

String _quiet(int start, int end) =>
    start == end ? '已关闭' : '${_clock(start)}–${_clock(end)}';

class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({required this.scheduler});
  final AgentScheduler scheduler;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet>
    with WidgetsBindingObserver {
  late var schedules = widget.scheduler.listSchedules();
  bool busy = false;
  String? reminder;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshReminder();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) refreshReminder();
  }

  Future<void> refreshReminder() async {
    try {
      final value = await ReviewReminders.status();
      if (mounted && !busy) setState(() => reminder = value);
    } on MissingPluginException {
      // Android notifications are unavailable on other platforms.
    } on PlatformException catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  void reload() {
    final next = widget.scheduler.listSchedules();
    setState(() {
      schedules = next;
    });
  }

  Future<void> change(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      if (mounted) reload();
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editQuiet(AgentSchedule plan) async {
    final hours = await _pickQuiet(
      context,
      plan.quietStartHour,
      plan.quietEndHour,
    );
    if (hours == null) return;
    final runtime = widget.scheduler.runtime;
    await runtime.database.update(
      'agent_schedules',
      {
        'quiet_start_hour': hours.$1,
        'quiet_end_hour': hours.$2,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [plan.id],
    );
    runtime.repository.notifyChanged();
  }

  Future<void> remove(AgentSchedule plan) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('删除「${plan.title}」？'),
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
    if (yes == true) await widget.scheduler.deleteSchedule(plan.id);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: FutureBuilder<List<AgentSchedule>>(
      future: schedules,
      builder: (_, snapshot) => ListView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
        children: [
          Text('定时回顾计划', style: Theme.of(context).textTheme.titleLarge),
          const Text('回顾到期后会出现在工作台。静默时段顺延，回到应用时补查错过的计划。'),
          if (reminder != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('后台提醒'),
              subtitle: Text(switch (reminder) {
                'blocked' => '通知未获允许。请在系统设置中允许通知，回到应用后检查开关。',
                'on' => '只提示有回顾待看。系统省电可能延迟提醒。',
                _ => '通知不显示私人内容，后台不调用模型。',
              }),
              trailing: TextButton(
                onPressed: busy
                    ? null
                    : () => change(() async {
                        final next = await ReviewReminders.setEnabled(
                          reminder == 'off',
                        );
                        if (mounted) setState(() => reminder = next);
                      }),
                child: Text(reminder == 'off' ? '开启提醒' : '关闭提醒'),
              ),
            ),
          if (reminder == 'blocked')
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  if (!await ReviewReminders.openSettings() &&
                      context.mounted) {
                    showFailure(context, '请到系统设置中开启天籁的通知。');
                  }
                },
                child: const Text('检查通知设置'),
              ),
            ),
          const SizedBox(height: 12),
          if (snapshot.hasError)
            LoadFailure(error: snapshot.error!, onRetry: reload)
          else if (!snapshot.hasData)
            const Center(child: CircularProgressIndicator())
          else ...[
            if (snapshot.data!.isEmpty) const Text('还没有回顾计划。'),
            for (final plan in snapshot.data!) ...[
              const TianlaiRule(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(plan.title),
                subtitle: Text(
                  '${switch (plan.cadence) {
                    AgentScheduleCadence.daily => '每日',
                    AgentScheduleCadence.weekly => '每${_weekdays[plan.weekday! - 1]}',
                    AgentScheduleCadence.intervalDays => '每 ${plan.intervalDays} 天',
                  }} ${_clock(plan.hour, plan.minute)}',
                ),
                value: plan.enabled,
                onChanged: busy
                    ? null
                    : (v) =>
                          change(() => widget.scheduler.setEnabled(plan.id, v)),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('静默时段'),
                subtitle: Text(_quiet(plan.quietStartHour, plan.quietEndHour)),
                onTap: busy ? null : () => change(() => editQuiet(plan)),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: busy ? null : () => change(() => remove(plan)),
                  child: const Text('删除计划'),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('新建回顾计划'),
              onPressed: busy
                  ? null
                  : () => change(
                      () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            _NewSchedule(scheduler: widget.scheduler),
                      ),
                    ),
            ),
          ],
        ],
      ),
    ),
  );
}

Future<(int, int)?> _pickQuiet(BuildContext context, int start, int end) =>
    showDialog<(int, int)>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (_, update) => AlertDialog(
          scrollable: true,
          title: const Text('静默时段'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final isStart in [true, false])
                DropdownButtonFormField<int>(
                  decoration: InputDecoration(
                    labelText: isStart ? '开始时间' : '结束时间',
                  ),
                  initialValue: isStart ? start : end,
                  items: [
                    for (var h = 0; h < 24; h++)
                      DropdownMenuItem(value: h, child: Text(_clock(h))),
                  ],
                  onChanged: (v) => update(() {
                    if (isStart) {
                      start = v!;
                    } else {
                      end = v!;
                    }
                  }),
                ),
              if (start == end) const Text('开始和结束相同时关闭静默。'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, (start, end)),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );

class _NewSchedule extends StatefulWidget {
  const _NewSchedule({required this.scheduler});
  final AgentScheduler scheduler;
  @override
  State<_NewSchedule> createState() => _NewScheduleState();
}

class _NewScheduleState extends State<_NewSchedule> {
  bool weekly = false;
  var weekday = DateTime.now().weekday;
  var time = const TimeOfDay(hour: 18, minute: 0);
  var start = 22;
  var end = 9;
  var title = '';
  bool saving = false;
  Object? error;

  Future<void> save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await widget.scheduler.createSchedule(
        title: title.trim().isEmpty ? (weekly ? '每周生活回顾' : '每日生活回顾') : title,
        cadence: weekly
            ? AgentScheduleCadence.weekly
            : AgentScheduleCadence.daily,
        weekday: weekly ? weekday : null,
        hour: time.hour,
        minute: time.minute,
        quietStartHour: start,
        quietEndHour: end,
        toolName: 'query_life_metrics',
        input: {'days': weekly ? 7 : 1},
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('新建回顾计划'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          decoration: const InputDecoration(labelText: '计划名称（选填）'),
          onChanged: (v) => title = v,
        ),
        DropdownButtonFormField<bool>(
          initialValue: weekly,
          decoration: const InputDecoration(labelText: '回顾频率'),
          items: const [
            DropdownMenuItem(value: false, child: Text('每日')),
            DropdownMenuItem(value: true, child: Text('每周')),
          ],
          onChanged: (v) => setState(() => weekly = v!),
        ),
        if (weekly)
          DropdownButtonFormField<int>(
            initialValue: weekday,
            decoration: const InputDecoration(labelText: '星期'),
            items: [
              for (var i = 1; i <= 7; i++)
                DropdownMenuItem(value: i, child: Text(_weekdays[i - 1])),
            ],
            onChanged: (v) => setState(() => weekday = v!),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('回顾时间'),
          subtitle: Text(_clock(time.hour, time.minute)),
          onTap: () async {
            final selected = await showTimePicker(
              context: context,
              initialTime: time,
            );
            if (mounted && selected != null) setState(() => time = selected);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('静默时段'),
          subtitle: Text(_quiet(start, end)),
          onTap: () async {
            final selected = await _pickQuiet(context, start, end);
            if (mounted && selected != null) {
              setState(() {
                start = selected.$1;
                end = selected.$2;
              });
            }
          },
        ),
        const Text('只读回顾本机生活指标。'),
        if (error != null) Text('计划未保存。$error'),
      ],
    ),
    actions: [
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: saving ? null : save, child: const Text('创建计划')),
    ],
  );
}
