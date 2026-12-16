import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';
import '../ui/action_sheet.dart';
import '../ui/dialog_actions.dart';
import '../ui/tool_choices.dart';
import 'agent_artifact_cards.dart';
import 'agent_contract.dart';
import 'agent_scheduler.dart';
import 'agent_workbench_screen.dart';
import 'clock_wheels.dart';
import 'review_reminders.dart';

Future<void> showAgentScheduleSheet(
  BuildContext context,
  AgentScheduler scheduler,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ScheduleSheet(scheduler: scheduler),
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
  late var schedules = widget.scheduler.listProgress();
  bool busy = false;
  String? reminder;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.scheduler.runtime.repository.addListener(reload);
    refreshReminder();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.scheduler.runtime.repository.removeListener(reload);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) {
      reload();
      refreshReminder();
    }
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
    final next = widget.scheduler.listProgress();
    setState(() {
      schedules = next;
    });
  }

  Future<void> change(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) {
        busy = false;
        reload();
      }
    }
  }

  Future<void> review(AgentScheduleProgress item) async {
    final metrics = await widget.scheduler.reviewMetrics(item);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => ActionSheet(
        title: item.plan.title,
        cancel: '关闭',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('按当前允许查看的本机生活记录整理。'),
            AgentArtifactCard(artifact: {'kind': 'life_metrics', ...metrics}),
          ],
        ),
      ),
    );
  }

  Future<void> openConversation() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: AgentWorkbenchScreen.routeName),
      builder: (_) => AgentWorkbenchScreen(runtime: widget.scheduler.runtime),
    ),
  );

  Widget progress(AgentScheduleProgress item) {
    final text = Theme.of(context).textTheme;
    final status = item.taskStatus;
    final local = item.metricDays != null;
    final state = switch (status) {
      AgentTaskStatus.pending => '待处理',
      AgentTaskStatus.running => '正在整理',
      AgentTaskStatus.paused => '本次已暂停',
      AgentTaskStatus.waitingForUser => '等你在对话里做选择',
      AgentTaskStatus.failed => '本次没有完成',
      AgentTaskStatus.cancelled => '本次已取消',
      AgentTaskStatus.succeeded => '已完成',
      AgentTaskStatus.partiallyCompleted => '已完成一部分',
      null => switch (item.runStatus) {
        AgentScheduleRunStatus.failed => '未能创建回顾，请核对计划和资料权限',
        AgentScheduleRunStatus.deferredQuiet => '静默时段，已顺延',
        AgentScheduleRunStatus.triggered => '暂时找不到原任务',
        null => '还没到第一次回顾',
      },
    };
    final action = switch (status) {
      AgentTaskStatus.pending when local => '在本机回顾',
      AgentTaskStatus.paused when local => '继续本次回顾',
      AgentTaskStatus.failed when local => '在本机重试',
      AgentTaskStatus.succeeded when local => '查看最新记录',
      AgentTaskStatus.pending ||
      AgentTaskStatus.paused ||
      AgentTaskStatus.failed ||
      AgentTaskStatus.waitingForUser ||
      AgentTaskStatus.partiallyCompleted => '去对话处理',
      _ => null,
    };
    final conversation =
        !local ||
        status == AgentTaskStatus.waitingForUser ||
        status == AgentTaskStatus.partiallyCompleted;
    final at = item.runAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          at == null ? state : '${dateLabel(at, time: true)} · $state',
          style: text.bodyMedium,
        ),
        if (item.plan.enabled)
          Text(
            '下次检查 ${dateLabel(item.nextCheck, time: true)}',
            style: text.bodySmall,
          ),
        if (action != null)
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!conversation) Text('近 ${item.metricDays} 天的生活记录'),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => change(
                        conversation ? openConversation : () => review(item),
                      ),
                icon: Icon(
                  conversation
                      ? Icons.chat_bubble_outline
                      : status == AgentTaskStatus.succeeded
                      ? Icons.visibility_outlined
                      : Icons.play_arrow_rounded,
                ),
                label: Text(action),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> editQuiet(AgentSchedule plan) async {
    final hours = await _pickQuiet(
      context,
      plan.quietStartHour,
      plan.quietEndHour,
    );
    if (!mounted || hours == null) return;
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
      builder: (_) => ToolConfirmation(
        title: '删除「${plan.title}」？',
        icon: Icons.delete_outline,
        destructive: true,
        body: const Text('以后不再按这个计划回顾。已记录的生活数据会保留。'),
        confirm: '删除',
      ),
    );
    if (yes == true && mounted) await widget.scheduler.deleteSchedule(plan.id);
  }

  Future<void> create() => change(
    () => showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _NewSchedule(scheduler: widget.scheduler),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FutureBuilder<List<AgentScheduleProgress>>(
      future: schedules,
      builder: (_, snapshot) {
        final plans = snapshot.data;
        return ActionSheet(
          title: '定时回顾计划',
          cancel: '关闭',
          action: plans == null || plans.isEmpty
              ? null
              : IconButton(
                  tooltip: '新建回顾计划',
                  onPressed: busy ? null : create,
                  icon: const Icon(Icons.add_rounded),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (snapshot.hasError)
                LoadFailure(error: snapshot.error!, onRetry: reload)
              else if (plans == null)
                const Center(child: CircularProgressIndicator())
              else if (plans.isEmpty) ...[
                const SizedBox(height: 8),
                Text('还没有回顾计划。', style: text.titleLarge),
                const SizedBox(height: 6),
                Text('选一个方便的时间，看看一天或一周的步数、体重和血压变化。', style: text.bodyLarge),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('新建回顾计划'),
                    onPressed: busy ? null : create,
                  ),
                ),
              ] else
                for (final item in plans) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.plan.title),
                    subtitle: Text(
                      '${switch (item.plan.cadence) {
                        AgentScheduleCadence.daily => '每日',
                        AgentScheduleCadence.weekly => '每${_weekdays[item.plan.weekday! - 1]}',
                        AgentScheduleCadence.intervalDays => '每 ${item.plan.intervalDays} 天',
                      }} ${_clock(item.plan.hour, item.plan.minute)}${item.plan.enabled ? '' : ' · 已暂停'}',
                      style: numerals(text.titleMedium!),
                    ),
                    value: item.plan.enabled,
                    onChanged: busy
                        ? null
                        : (v) => change(
                            () => widget.scheduler.setEnabled(item.plan.id, v),
                          ),
                  ),
                  _Daylight(
                    hour: item.plan.hour,
                    minute: item.plan.minute,
                    start: item.plan.quietStartHour,
                    end: item.plan.quietEndHour,
                  ),
                  progress(item),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => change(() => editQuiet(item.plan)),
                        child: Wrap(
                          spacing: 8,
                          children: [
                            const Text('静默时段'),
                            Text(
                              _quiet(
                                item.plan.quietStartHour,
                                item.plan.quietEndHour,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => change(() => remove(item.plan)),
                        style: TextButton.styleFrom(
                          foregroundColor: context.tianlai.error,
                        ),
                        child: const Text('删除计划'),
                      ),
                    ],
                  ),
                  const TianlaiRule(),
                ],
              const SizedBox(height: 10),
              Text(
                '错过的回顾会在下次打开时合并。上次还没处理完，就保留原任务，等你继续。',
                style: text.bodySmall,
              ),
              const SizedBox(height: 12),
              const TianlaiRule(),
              if (reminder != null)
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('后台提醒', style: text.titleMedium),
                    TextButton(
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
                  ],
                ),
              if (reminder != null)
                Text(switch (reminder) {
                  'blocked' => '通知未获允许。请在系统设置中允许通知，回到应用后检查开关。',
                  'on' => '只提示有回顾待看。系统省电可能延迟提醒。',
                  _ => '通知不显示私人内容，后台不调用模型。',
                }),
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
            ],
          ),
        );
      },
    );
  }
}

Future<(int, int)?> _pickQuiet(BuildContext context, int start, int end) =>
    showModalBottomSheet<(int, int)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _QuietHours(start: start, end: end),
    );

class _QuietHours extends StatefulWidget {
  const _QuietHours({required this.start, required this.end});
  final int start, end;
  @override
  State<_QuietHours> createState() => _QuietHoursState();
}

class _QuietHoursState extends State<_QuietHours> {
  late final first = FixedExtentScrollController(initialItem: widget.start);
  late final second = FixedExtentScrollController(initialItem: widget.end);
  @override
  void dispose() {
    first.dispose();
    second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = first.hasClients ? first.selectedItem : widget.start;
    final end = second.hasClients ? second.selectedItem : widget.end;
    return ActionSheet(
      title: '静默时段',
      action: TextButton(
        onPressed: () =>
            Navigator.pop(context, (first.selectedItem, second.selectedItem)),
        child: const Text('确定'),
      ),
      child: Column(
        children: [
          ClockWheels(
            first: first,
            second: second,
            range: true,
            prefix: 'quiet',
            onChanged: () => setState(() {}),
          ),
          Text(
            start == end
                ? '起止时间相同，静默已关闭。'
                : '静默 ${(end - start + 24) % 24} 小时，回顾顺延到${start > end ? '次日' : ''}${_clock(end)}。',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (start != end)
            TextButton(
              onPressed: () => Navigator.pop(context, (
                first.selectedItem,
                first.selectedItem,
              )),
              child: const Text('关闭静默'),
            ),
        ],
      ),
    );
  }
}

class _NewSchedule extends StatefulWidget {
  const _NewSchedule({required this.scheduler});
  final AgentScheduler scheduler;
  @override
  State<_NewSchedule> createState() => _NewScheduleState();
}

class _NewScheduleState extends State<_NewSchedule> {
  bool weekly = false;
  var weekday = DateTime.now().weekday;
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

  late final hours = FixedExtentScrollController(initialItem: 18);
  final minutes = FixedExtentScrollController();
  TimeOfDay get time => TimeOfDay(
    hour: hours.hasClients ? hours.selectedItem : 18,
    minute: minutes.hasClients ? minutes.selectedItem : 0,
  );

  @override
  void dispose() {
    hours.dispose();
    minutes.dispose();
    super.dispose();
  }

  Future<void> keyboard() async {
    FocusScope.of(context).unfocus();
    final value = await inputClock(context, time);
    if (!mounted || value == null) return;
    hours.jumpToItem(value.hour);
    minutes.jumpToItem(value.minute);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final text = Theme.of(context).textTheme;
    return PopScope(
      canPop: !saving,
      child: ActionSheet(
        title: '新建回顾计划',
        inset: 12,
        busy: saving,
        action: TextButton(
          onPressed: saving ? null : save,
          child: Text(saving ? '保存中' : '创建计划'),
        ),
        child: AbsorbPointer(
          absorbing: saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ToolChoices(
                first: '每日',
                second: '每周',
                secondSelected: weekly,
                onSelect: (v) => setState(() => weekly = v),
              ),
              LayoutBuilder(
                builder: (context, box) {
                  // 七个 48dp 热区，宽度不足时拆成四加三，避免只剩周日独占一行。
                  final compact = box.maxWidth < 7 * 48;
                  return IndexedStack(
                    index: weekly ? 1 : 0,
                    alignment: Alignment.center,
                    children: [
                      Text(
                        '回顾当天的生活指标',
                        style: text.bodyMedium?.copyWith(color: colors.muted),
                      ),
                      Center(
                        child: SizedBox(
                          width: compact ? 4 * 48 : 7 * 48,
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              for (final (i, name) in _weekdays.indexed)
                                Semantics(
                                  selected: weekday == i + 1,
                                  label: name,
                                  child: TextButton(
                                    key: ValueKey('weekday-${i + 1}'),
                                    onPressed: () =>
                                        setState(() => weekday = i + 1),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      foregroundColor: weekday == i + 1
                                          ? colors.onAccent
                                          : colors.ink,
                                      backgroundColor: weekday == i + 1
                                          ? colors.accentText
                                          : null,
                                      shape: const CircleBorder(),
                                    ),
                                    child: ExcludeSemantics(
                                      child: Text(name.substring(1)),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              Row(
                children: [
                  Expanded(child: Text('回顾时间', style: text.titleMedium)),
                  IconButton(
                    tooltip: '键盘输入',
                    icon: const Icon(Icons.keyboard_outlined),
                    onPressed: keyboard,
                  ),
                ],
              ),
              ClockWheels(
                first: hours,
                second: minutes,
                prefix: 'review',
                onChanged: () => setState(() {}),
              ),
              _Daylight(
                hour: time.hour,
                minute: time.minute,
                start: start,
                end: end,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('静默时段'),
                subtitle: Text(_quiet(start, end)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  FocusScope.of(context).unfocus();
                  final result = await _pickQuiet(context, start, end);
                  if (mounted && result != null) {
                    setState(() {
                      start = result.$1;
                      end = result.$2;
                    });
                  }
                },
              ),
              TextField(
                onChanged: (value) => title = value,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: '计划名称（选填）',
                  hintText: weekly ? '每周生活回顾' : '每日生活回顾',
                ),
              ),
              const SizedBox(height: 12),
              Text('只读取本机生活指标。', style: text.bodySmall),
              if (error != null)
                Text(
                  '计划没能保存，已保留填写的内容。请核对时间后再试。',
                  style: text.bodyMedium?.copyWith(color: colors.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一天按真实的 24 小时展开，长线标出静默，圆点标出所选时间。
class _Daylight extends StatelessWidget {
  const _Daylight({
    required this.hour,
    required this.minute,
    required this.start,
    required this.end,
  });
  final int hour, minute, start, end;

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final text = Theme.of(context).textTheme;
    final quiet = AgentScheduler.isQuiet(hour, start, end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(
              height: 32,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Row(
                    children: [
                      for (int i = 0; i < 24; i++)
                        Expanded(
                          child: Container(
                            height: 4,
                            color: AgentScheduler.isQuiet(i, start, end)
                                ? colors.muted
                                : colors.accentSoft,
                          ),
                        ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (int i = 0; i <= 24; i++)
                        Container(
                          width: 1,
                          height: i % 6 == 0 ? 16 : 8,
                          color: colors.muted.withValues(alpha: .55),
                        ),
                    ],
                  ),
                  AnimatedAlign(
                    duration: tianlaiMotionDuration(context),
                    curve: TianlaiMotion.curve,
                    alignment: Alignment((hour + minute / 60) / 12 - 1, 0),
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.accentText,
                        border: Border.all(
                          color: colors.surfaceRaised,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final label in ['00', '06', '12', '18', '24'])
              Text(label, style: numerals(text.bodySmall!)),
          ],
        ),
        if (quiet)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '在静默时段内，将顺延到${hour >= end ? '次日' : ''}${_clock(end)}。',
              style: text.bodyMedium?.copyWith(color: colors.accentText),
            ),
          ),
      ],
    );
  }
}
