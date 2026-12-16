import 'package:flutter/material.dart';

import '../agent/follow_up_screen.dart';
import '../agent/follow_ups.dart';
import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';

class FollowUpLink extends StatelessWidget {
  const FollowUpLink({super.key, required this.store, required this.item});
  final FollowUpStore store;
  final FollowUp item;

  @override
  Widget build(BuildContext context) => ListTile(
    key: ValueKey('follow-up:${item.task.id}'),
    contentPadding: EdgeInsets.zero,
    title: Text(item.task.title),
    subtitle: Text('${item.scheduleLabel} · ${item.source}'),
    trailing: const Icon(Icons.edit_outlined, size: 19),
    onTap: () {
      FocusScope.of(context).unfocus();
      editFollowUp(context, store, item);
    },
  );
}

typedef _Review = ({
  List<CompletedFollowUp> done,
  List<RecordEntry> records,
  List<FollowUp> pending,
  List<FollowUp> next,
});

/// Keep the date the user opened, including when midnight passes while reading.
class DayReviewScreen extends StatefulWidget {
  const DayReviewScreen({
    super.key,
    required this.repository,
    required this.day,
  });
  final RecordRepository repository;
  final DateTime day;

  @override
  State<DayReviewScreen> createState() => _DayReviewScreenState();
}

class _DayReviewScreenState extends State<DayReviewScreen> {
  late final store = FollowUpStore(widget.repository.agent);
  Future<_Review>? content;

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    setState(() {
      content = null;
    });
  }

  DateTime get next => DateUtils.addDaysToDate(widget.day, 1);
  Future<_Review> _read() async {
    final end = next.toString().substring(0, 10);
    final active = await store.active();
    return (
      done: await store.completedOn(widget.day),
      records: await widget.repository.recordsInRange(
        from: widget.day,
        until: next,
      ),
      pending: active
          .where((item) => (item.dueDay?.compareTo(end) ?? -1) < 0)
          .toList(),
      next: active.where((item) => item.dueDay == end).toList(),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('回顾')),
    body: SafeArea(
      child: FutureBuilder<_Review>(
        // 在 FutureBuilder 接手时才开始读取，避免重试立即失败时无人接收错误。
        future: content ??= _read(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return LoadFailure(error: '没能读到这一天的待办和记录，请再试一次。', onRetry: _reload);
          }
          final data = snapshot.requireData;
          final text = Theme.of(context).textTheme;
          Widget heading(String title, int count) => Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 4),
            child: Text(
              '$title  ·  $count',
              style: text.titleMedium?.copyWith(
                color: context.tianlai.accentText,
              ),
            ),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Text(dateLabel(widget.day), style: text.headlineSmall),
              heading('已完成', data.done.length),
              if (data.done.isEmpty) const Text('这一天没有完成待办。'),
              for (final item in data.done)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.title),
                  subtitle: Text(
                    '${followUpTime(item.finished).substring(11)} · ${item.source}',
                  ),
                  trailing: Icon(
                    Icons.check_rounded,
                    color: context.tianlai.accentText,
                  ),
                ),
              const TianlaiRule(),
              heading('新增记录', data.records.length),
              if (data.records.isEmpty) const Text('这一天没有新增记录。'),
              for (final record in data.records)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(record.displayTitle),
                  subtitle: Text(followUpTime(record.createdAt).substring(11)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RecordDetail(
                        repository: widget.repository,
                        entryId: record.id,
                      ),
                    ),
                  ),
                ),
              const TianlaiRule(),
              heading('还需跟进', data.pending.length),
              if (data.pending.isEmpty) const Text('没有遗留的待办。'),
              for (final item in data.pending)
                FollowUpLink(store: store, item: item),
              if (data.next.isNotEmpty) ...[
                const TianlaiRule(),
                heading('${next.month}月${next.day}日安排', data.next.length),
                for (final item in data.next)
                  FollowUpLink(store: store, item: item),
              ],
            ],
          );
        },
      ),
    ),
  );
}
