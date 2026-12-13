import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'external_brief.dart';
import 'day_arc.dart';

/// A day without a time must stay a calendar date, never midnight.
class FollowUpSchedule extends StatelessWidget {
  const FollowUpSchedule({
    super.key,
    required this.day,
    required this.at,
    required this.onChanged,
  });
  final String? day;
  final DateTime? at;
  final void Function(DateTime? date, TimeOfDay? time) onChanged;

  DateTime? get selected =>
      at ?? (day == null ? null : DateTime.tryParse(day!));

  void _selectDate(DateTime date) {
    FocusManager.instance.primaryFocus?.unfocus();
    onChanged(date, at == null ? null : TimeOfDay.fromDateTime(at!));
  }

  Future<void> _calendar(BuildContext context, DateTime today) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final end = DateTime(2099, 12, 31);
    final date = selected;
    final result = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: end,
      initialDate: date == null || date.isBefore(today) || date.isAfter(end)
          ? today
          : date,
    );
    if (result != null && context.mounted) _selectDate(result);
  }

  Future<void> _pickTime(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day, now.hour + 1);
    final date = selected ?? next;
    final result = await showModalBottomSheet<TimeOfDay>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) =>
          _ClockSheet(initial: TimeOfDay.fromDateTime(at ?? next), date: date),
    );
    if (context.mounted && result != null) onChanged(date, result);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    final today = DateUtils.dateOnly(DateTime.now());
    final date = selected;
    final start =
        date != null && date.isAfter(DateUtils.addDaysToDate(today, 6))
        ? date
        : today;
    final end = DateUtils.addDaysToDate(start, 6);
    final month = '${start.year} 年 ${start.month} 月';
    final monthLabel = end.month == start.month || end.year > 2099
        ? month
        : end.year == start.year
        ? '$month – ${end.month} 月'
        : '$month – ${end.year} 年 ${end.month} 月';
    final scale = MediaQuery.textScalerOf(context);
    final large = scale.scale(16) > 21;
    final width = scale.scale(32).clamp(48.0, 110.0);
    final summary = dueLabel(day, at);
    Widget dayItem(DateTime d) {
      final active = DateUtils.isSameDay(d, date);
      final color = active ? tokens.accentText : tokens.ink;
      final weekday = DateUtils.isSameDay(d, today)
          ? '今天'
          : DateUtils.isSameDay(d, DateUtils.addDaysToDate(today, 1))
          ? '明天'
          : '周${'一二三四五六日'[d.weekday - 1]}';
      return Semantics(
        button: true,
        selected: active,
        label: '${dateLabel(d)} $weekday',
        excludeSemantics: true,
        onTap: () => _selectDate(d),
        child: InkWell(
          key: ValueKey('due-date-${d.toString().substring(0, 10)}'),
          onTap: () => _selectDate(d),
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: tianlaiMotionDuration(context),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: active ? tokens.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  weekday,
                  style: text.bodySmall?.copyWith(
                    color: active ? color : tokens.muted,
                  ),
                ),
                Text(
                  '${d.day}',
                  style: numerals(text.headlineSmall!).copyWith(color: color),
                ),
                const SizedBox(height: 4),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active ? tokens.accentText : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('哪一天', style: text.titleLarge),
            TextButton.icon(
              onPressed: () => _calendar(context, today),
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: Text(monthLabel),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, box) {
            final week = Row(
              children: [
                for (var i = 0; i < 7; i++)
                  if (DateUtils.addDaysToDate(start, i).year <= 2099)
                    SizedBox(
                      width: (box.maxWidth / 7).clamp(width, double.infinity),
                      child: dayItem(DateUtils.addDaysToDate(start, i)),
                    ),
              ],
            );
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: week,
            );
          },
        ),
        const SizedBox(height: 18),
        DayArc(
          at: at,
          onPick: (hour) {
            FocusManager.instance.primaryFocus?.unfocus();
            final now = DateTime.now();
            final candidate = DateTime(now.year, now.month, now.day, hour);
            final target =
                selected ??
                (candidate.isAfter(now)
                    ? today
                    : DateUtils.addDaysToDate(today, 1));
            onChanged(target, TimeOfDay(hour: hour, minute: 0));
          },
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              key: const Key('due-time'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 48),
              ),
              onPressed: () => _pickTime(context),
              icon: Icon(
                at == null
                    ? Icons.schedule_rounded
                    : at!.hour >= 18 || at!.hour < 6
                    ? Icons.nights_stay_outlined
                    : Icons.wb_sunny_outlined,
                size: 22,
              ),
              label: Text(
                at == null ? '添加时刻' : at!.toString().substring(11, 16),
                style: at == null
                    ? text.bodyLarge?.copyWith(color: tokens.accentText)
                    : numerals(
                        text.headlineLarge!,
                      ).copyWith(color: tokens.accentText, fontSize: 32),
              ),
            ),
            if (at != null)
              TextButton(
                onPressed: () => onChanged(at, null),
                child: const Text('仅日期'),
              ),
            if (date != null)
              IconButton(
                onPressed: () => onChanged(null, null),
                tooltip: '清除时间',
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
          ],
        ),
        Semantics(
          liveRegion: true,
          child: Text(summary, style: large ? text.bodyMedium : text.bodySmall),
        ),
      ],
    );
  }
}

class _ClockSheet extends StatefulWidget {
  const _ClockSheet({required this.initial, required this.date});
  final TimeOfDay initial;
  final DateTime date;
  @override
  State<_ClockSheet> createState() => _ClockSheetState();
}

class _ClockSheetState extends State<_ClockSheet> {
  late final hours = FixedExtentScrollController(
    initialItem: widget.initial.hour,
  );
  late final minutes = FixedExtentScrollController(
    initialItem: widget.initial.minute,
  );
  TimeOfDay get selected =>
      TimeOfDay(hour: hours.selectedItem, minute: minutes.selectedItem);

  @override
  void dispose() {
    hours.dispose();
    minutes.dispose();
    super.dispose();
  }

  Future<void> _input() async {
    final time = await showTimePicker(
      context: context,
      initialTime: selected,
      initialEntryMode: TimePickerEntryMode.input,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (mounted && time != null) Navigator.pop(context, time);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget clock(
      String label,
      FixedExtentScrollController controller,
      int count,
    ) => Expanded(
      child: Semantics(
        label: label,
        child: CupertinoPicker.builder(
          key: ValueKey('due-clock-$count'),
          scrollController: controller,
          itemExtent: 62,
          onSelectedItemChanged: null,
          selectionOverlay: null,
          childCount: count,
          itemBuilder: (context, i) => Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                i.toString().padLeft(2, '0'),
                style: numerals(
                  text.headlineLarge!,
                ).copyWith(fontSize: 36, height: 1),
              ),
            ),
          ),
        ),
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  Expanded(
                    child: Text(
                      shortDate(widget.date),
                      textAlign: TextAlign.center,
                      style: text.titleMedium,
                    ),
                  ),
                  TextButton(
                    key: const Key('due-time-done'),
                    onPressed: () => Navigator.pop(context, selected),
                    child: const Text('完成'),
                  ),
                ],
              ),
              SizedBox(
                height: 200,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      height: 62,
                      decoration: BoxDecoration(
                        border: Border.symmetric(
                          horizontal: BorderSide(
                            color: context.tianlai.accentSoft,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        clock('小时', hours, 24),
                        Text(':', style: text.headlineLarge),
                        clock('分钟', minutes, 60),
                      ],
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _input,
                icon: const Icon(Icons.keyboard_outlined),
                label: const Text('键盘输入'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
