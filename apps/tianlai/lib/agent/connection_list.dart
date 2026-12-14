import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'phone_agenda.dart';

enum AppSource {
  calendar('日历', Icons.calendar_today, 0xffff7167, 0xffef5750),
  notices('当前通知', Icons.notifications_rounded, 0xffb399ff, 0xff765ce2),
  sms('短信', Icons.sms_rounded, 0xff6ce0a8, 0xff08b473),
  contact('联系人', Icons.person_rounded, 0xffffc37b, 0xffef894c),
  file('文件', Icons.description_rounded, 0xff7fc9ff, 0xff2c7df2),
  health('健康数据', Icons.monitor_heart_rounded, 0xffff9c9e, 0xfffa5368),
  feishu('飞书', Icons.near_me_rounded, 0xff6cbaff, 0xff3261d4),
  other('其他应用', Icons.grid_view_rounded, 0xff72bdcf, 0xff387f9f);

  const AppSource(this.label, this.icon, this.start, this.end);
  final String label;
  final IconData icon;
  final int start, end;
}

class AppMark extends StatelessWidget {
  const AppMark(this.source, {super.key});
  final AppSource source;
  @override
  Widget build(BuildContext context) {
    final day = DateTime.now();
    final calendar = source == AppSource.calendar;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 44,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: calendar ? Border.all(color: context.tianlai.line) : null,
              color: calendar ? Colors.white : null,
              gradient: calendar
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(source.start), Color(source.end)],
                    ),
            ),
            child: calendar
                ? MediaQuery.withNoTextScaling(
                    child: Column(
                      children: [
                        Container(
                          width: double.infinity,
                          color: Color(source.start),
                          alignment: Alignment.center,
                          child: Text(
                            '周${'一二三四五六日'[day.weekday - 1]}',
                            style: const TextStyle(
                              fontSize: 10,
                              height: 1.5,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.day}',
                              style: const TextStyle(
                                fontSize: 21,
                                height: 1.24,
                                color: Color(0xff122033),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : Icon(source.icon, color: Colors.white, size: 28),
          ),
        ),
      ),
    );
  }
}

class AppRow extends StatelessWidget {
  const AppRow(
    this.source,
    this.description,
    this.action,
    this.open, {
    super.key,
    this.events = const [],
  });
  final AppSource source;
  final String description, action;
  final VoidCallback? open;
  final List<CalendarEntry> events;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = context.tianlai;
    final large =
        MediaQuery.textScalerOf(context).scale(16) > 21 ||
        MediaQuery.sizeOf(context).width < 350;
    final connect = action == '连接';
    final link = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: connect
              ? BoxDecoration(
                  color: c.signalSoft,
                  borderRadius: BorderRadius.circular(24),
                )
              : null,
          padding: connect
              ? const EdgeInsets.symmetric(horizontal: 16, vertical: 7)
              : EdgeInsets.zero,
          child: Text(
            action,
            style: t.labelLarge?.copyWith(color: c.accentText),
          ),
        ),
        if (!connect)
          Icon(Icons.chevron_right_rounded, size: 17, color: c.accentText),
      ],
    );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppMark(source),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(source.label, style: t.titleMedium),
                        if (description.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            description,
                            style: t.bodySmall?.copyWith(fontSize: 13),
                          ),
                        ],
                        if (large) ...[const SizedBox(height: 7), link],
                      ],
                    ),
                  ),
                  if (!large) ...[const SizedBox(width: 6), link],
                ],
              ),
              if (events.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(left: large ? 0 : 57),
                  child: Column(
                    children: [
                      for (final entry in events.take(2)) CalendarLine(entry),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class CalendarLine extends StatelessWidget {
  const CalendarLine(this.entry, {super.key});
  final CalendarEntry entry;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final colors = context.tianlai;
    final passed = !entry.all && entry.end.isBefore(DateTime.now());
    final time = entry.all
        ? '全天'
        : '${entry.start.hour.toString().padLeft(2, '0')}:${entry.start.minute.toString().padLeft(2, '0')}';
    final style = theme.bodyLarge!.copyWith(
      color: passed ? colors.muted : colors.ink,
    );
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Text(time, style: numerals(style)),
          Container(
            width: 3,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: passed ? colors.line : colors.accent,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Expanded(
            child: Text(
              entry.title,
              style: style,
              maxLines: large ? 4 : 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (passed && !large) Text('已过', style: theme.bodySmall),
        ],
      ),
    );
  }
}

class AppGroup extends StatelessWidget {
  const AppGroup(this.rows, {super.key});
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Material(
    color: context.tianlai.surfaceRaised,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: TianlaiRule(indent: 73),
            ),
          row,
        ],
      ],
    ),
  );
}

Future<T?> appSheet<T>(
  BuildContext context, {
  required String title,
  AppSource? source,
  required List<Widget> children,
  ValueChanged<BuildContext>? onOpen,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: context.tianlai.surfaceRaised,
  builder: (ctx) {
    onOpen?.call(ctx);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          18 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (source != null) ...[
              Align(alignment: Alignment.centerLeft, child: AppMark(source)),
              const SizedBox(height: 14),
            ],
            Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  },
);

class SheetChoices extends StatelessWidget {
  const SheetChoices(this.confirm, {super.key, this.cancel = '取消'});
  final String confirm, cancel;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18),
    child: Wrap(
      spacing: 10,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
}
