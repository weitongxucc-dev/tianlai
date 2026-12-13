import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'record_repository.dart';

/// 月历选择结果；[date] 为 null 表示回到全部日期。
class RecordCalendarResult {
  const RecordCalendarResult.day(this.date);

  const RecordCalendarResult.all() : date = null;

  final DateTime? date;
}

Future<RecordCalendarResult?> showRecordCalendar(
  BuildContext context, {
  required RecordRepository repository,
  String? songId,
  String search = '',
  required DateTime initialMonth,
  DateTime? selectedDate,
}) => showDialog<RecordCalendarResult>(
  context: context,
  builder: (_) => _RecordCalendarDialog(
    repository: repository,
    songId: songId,
    search: search,
    initialMonth: initialMonth,
    selectedDate: selectedDate,
  ),
);

class _RecordCalendarDialog extends StatefulWidget {
  const _RecordCalendarDialog({
    required this.repository,
    required this.songId,
    required this.search,
    required this.initialMonth,
    required this.selectedDate,
  });

  final RecordRepository repository;
  final String? songId;
  final String search;
  final DateTime initialMonth;
  final DateTime? selectedDate;

  @override
  State<_RecordCalendarDialog> createState() => _RecordCalendarDialogState();
}

class _RecordCalendarDialogState extends State<_RecordCalendarDialog> {
  late DateTime _month;
  late Future<Set<DateTime>> _marked;

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
    _marked = _loadMarks();
  }

  Future<Set<DateTime>> _loadMarks() => widget.repository.recordedDaysInMonth(
    month: _month,
    songId: widget.songId,
    search: widget.search,
  );

  void _moveMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _marked = _loadMarks();
    });
  }

  void _retry() {
    // 箭头写法会把 Future 当返回值交给 setState，debug 下触发断言。
    setState(() {
      _marked = _loadMarks();
    });
  }

  void _select(DateTime date) {
    Navigator.pop(context, RecordCalendarResult.day(date));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tianlai;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => _moveMonth(-1),
                    tooltip: '上个月',
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      '${_month.year}年${_month.month}月',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _moveMonth(1),
                    tooltip: '下个月',
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  for (final label in const ['一', '二', '三', '四', '五', '六', '日'])
                    Expanded(
                      child: Center(
                        child: Text(
                          label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.muted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              FutureBuilder<Set<DateTime>>(
                future: _marked,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('日历暂时无法加载', style: theme.textTheme.bodyMedium),
                          TextButton(
                            onPressed: _retry,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  }
                  return _monthGrid(snapshot.data!);
                },
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: tokens.line),
              Row(
                children: [
                  DialogCancelButton(onPressed: () => Navigator.pop(context)),
                  const Spacer(),
                  TextButton(
                    key: const Key('calendar-all-dates'),
                    onPressed: () => Navigator.pop(
                      context,
                      const RecordCalendarResult.all(),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.accentText,
                    ),
                    child: const Text('全部日期'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _monthGrid(Set<DateTime> marked) {
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final leading =
        DateTime(_month.year, _month.month, 1).weekday - DateTime.monday;
    final cells = <DateTime?>[
      for (var index = 0; index < leading; index++) null,
      for (var day = 1; day <= days; day++)
        DateTime(_month.year, _month.month, day),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    return Column(
      children: [
        for (var row = 0; row < cells.length; row += 7)
          Row(
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: switch (cells[row + column]) {
                    final date? => _dayCell(date, marked.contains(date)),
                    null => const SizedBox.shrink(),
                  },
                ),
            ],
          ),
      ],
    );
  }

  Widget _dayCell(DateTime date, bool marked) {
    final selected =
        widget.selectedDate != null &&
        DateUtils.isSameDay(widget.selectedDate, date);
    final theme = Theme.of(context);
    final tokens = context.tianlai;
    return Semantics(
      button: true,
      selected: selected,
      label: '${dateLabel(date)}${marked ? '，有记录' : ''}',
      onTap: () => _select(date),
      excludeSemantics: true,
      child: InkWell(
        key: Key('calendar-day-${date.year}-${date.month}-${date.day}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _select(date),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: selected
                ? BoxDecoration(
                    color: tokens.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  )
                : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: selected ? tokens.accentText : tokens.ink,
                    fontWeight: selected ? TianlaiType.emphasis : TianlaiType.body,
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  key: marked
                      ? Key(
                          'calendar-marked-${date.year}-${date.month}-${date.day}',
                        )
                      : null,
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: marked ? tokens.accentText : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
