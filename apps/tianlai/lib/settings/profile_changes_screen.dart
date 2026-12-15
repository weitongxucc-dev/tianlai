import 'package:flutter/material.dart';

import '../records/personal_profile.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';

class ProfileChangesScreen extends StatefulWidget {
  const ProfileChangesScreen({super.key, required this.repository});
  final RecordRepository repository;

  @override
  State<ProfileChangesScreen> createState() => _ProfileChangesScreenState();
}

class _ProfileChangesScreenState extends State<ProfileChangesScreen> {
  late Future<List<ProfileChange>> changes = ProfileChange.list(
    widget.repository.database,
  );

  void _reload() => setState(() {
    changes = ProfileChange.list(widget.repository.database);
  });

  Future<void> _remove(ProfileChange item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('删除这条调整记录？'),
        content: const Text('现在的称呼和回复方式都不会改变。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await item.remove(widget.repository.database);
      if (mounted) _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('这条记录没能删除，请重试。')));
      }
    }
  }

  String _title(ProfileChange item) {
    if (item.field == ProfileField.address) {
      return item.choice == 'cleared' ? '已清除称呼' : '已更改称呼';
    }
    final scene = item.field == ProfileField.chatStyle ? '日常对话' : '记录对话';
    final style = switch (ReplyStyle.values.byName(item.choice)) {
      ReplyStyle.automatic => '自动',
      ReplyStyle.concise => '简短',
      ReplyStyle.detailed => '详细',
    };
    return '$scene · $style';
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.daylight,
    appBar: tianlaiDetailBar(context, '调整记录'),
    body: SafeArea(
      child: FutureBuilder<List<ProfileChange>>(
        future: changes,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadFailure(error: snapshot.error!, onRetry: _reload);
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snapshot.requireData;
          final text = Theme.of(context).textTheme;
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    items.isEmpty
                        ? '还没有调整记录。更改并保存称呼或回复方式后，会显示在这里。'
                        : '点选以前的回复方式，保存后生效。这里不保留旧称呼和聊天内容。',
                    style: text.bodyMedium,
                  ),
                );
              }
              final item = items[index - 1];
              final date = item.savedAt;
              final time = MaterialLocalizations.of(context).formatTimeOfDay(
                TimeOfDay.fromDateTime(date),
                alwaysUse24HourFormat: true,
              );
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => Navigator.pop(context, item),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_title(item), style: text.bodyLarge),
                                const SizedBox(height: 4),
                                Text(
                                  '${date.year}年${date.month}月${date.day}日  $time',
                                  style: text.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '删除这条调整记录',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                        ),
                        onPressed: () => _remove(item),
                      ),
                    ],
                  ),
                  const TianlaiRule(),
                ],
              );
            },
          );
        },
      ),
    ),
  );
}
