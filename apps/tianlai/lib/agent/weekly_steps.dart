import 'package:flutter/material.dart';
import '../records/record_repository.dart';
import '../life/life_store.dart';
import '../ui/app_theme.dart';

class WeeklySteps extends StatefulWidget {
  const WeeklySteps({
    super.key,
    required this.repository,
    required this.now,
    this.values,
  });
  final RecordRepository repository;
  final DateTime now;
  final Map<DateTime, int>? values;
  @override
  State<WeeklySteps> createState() => _WeeklyStepsState();
}

class _WeeklyStepsState extends State<WeeklySteps> {
  Future<Map<DateTime, int>>? _future;
  bool details = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(WeeklySteps oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!DateUtils.isSameDay(widget.now, oldWidget.now) ||
        widget.repository != oldWidget.repository) {
      _load();
    }
  }

  void _load() {
    if (widget.values != null) return;
    _future = LifeStore.of(widget.repository)
        .history(days: 7, endDay: widget.now)
        .then(
          (items) => {
            for (final item in items)
              if (item.metrics.steps case final steps?) item.day: steps.value,
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.values != null) return _chart(widget.values!);
    return FutureBuilder<Map<DateTime, int>>(
      future: _future,
      builder: (_, snapshot) {
        if (snapshot.hasError) {
          return TextButton(
            onPressed: () => setState(_load),
            child: const Text('重新读取步数'),
          );
        }
        return _chart(snapshot.data ?? const {});
      },
    );
  }

  Widget _chart(Map<DateTime, int> values) {
    if (values.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final c = context.tianlai;
    final now = widget.now;
    final days = List.generate(
      7,
      (i) => DateTime(now.year, now.month, now.day - 6 + i),
    );
    final latest = days.reversed.where(values.containsKey).firstOrNull;
    if (latest == null) return const SizedBox.shrink();
    final peak = values.values.fold(1, (best, v) => v > best ? v : best);
    final data = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          latest == days.last ? '今天步数' : '${latest.month}月${latest.day}日步数',
          style: t.bodySmall?.copyWith(color: c.muted),
        ),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${values[latest]}',
                style: numerals(t.titleLarge!),
              ),
              TextSpan(text: ' 步', style: t.bodyMedium),
            ],
          ),
        ),
      ],
    );
    final bars = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final day in days)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Container(
              width: 10,
              height: values[day] == null ? 3 : 5 + 30 * values[day]! / peak,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                color: day == latest
                    ? c.accent
                    : values[day] == null
                    ? c.line
                    : c.accent.withValues(alpha: 0.35),
              ),
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => details = !details),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                data,
                Semantics(label: '七天步数趋势', child: bars),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('近七天', style: t.bodySmall?.copyWith(color: c.muted)),
                    Icon(
                      details
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (details)
          for (final day in days)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Wrap(
                spacing: 16,
                children: [
                  Text('${day.month}月${day.day}日'),
                  Text(values[day] == null ? '未记录' : '${values[day]} 步'),
                ],
              ),
            ),
      ],
    );
  }
}
