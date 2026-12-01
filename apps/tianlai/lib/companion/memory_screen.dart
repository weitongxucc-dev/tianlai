import 'package:flutter/material.dart';

import '../records/record_detail.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'companion_memory.dart';

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key, required this.repository});
  final RecordRepository repository;
  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  late final store = CompanionMemoryStore(widget.repository.database);
  late var items = store.list();
  void reload() => setState(() {
    items = store.list();
  });
  @override
  void initState() {
    super.initState();
    widget.repository.addListener(reload);
  }

  @override
  void dispose() {
    widget.repository.removeListener(reload);
    super.dispose();
  }

  Future<void> edit([CompanionMemory? original]) async {
    try {
      String? id = original?.source.id;
      if (id == null) {
        final entries = (await widget.repository.list())
            .where((e) => e.allowAi)
            .toList();
        if (!mounted) return;
        id = await showModalBottomSheet<String>(
          context: context,
          builder: (sheet) => SafeArea(
            child: entries.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('还没有允许供 AI 参考的记录。'),
                  )
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(entries[i].displayTitle),
                      subtitle: Text(dateLabel(entries[i].occurredAt)),
                      onTap: () => Navigator.pop(sheet, entries[i].id),
                    ),
                  ),
          ),
        );
      }
      if (id == null) return;
      final source = await CompanionMemoryStore.sourceOn(
        widget.repository.database,
        id,
      );
      final entry = await widget.repository.get(id);
      if (!mounted) return;
      var text = original?.text ?? '';
      final answer = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('确认记忆'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.body.isEmpty ? entry.displayTitle : entry.body),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: text,
                  maxLines: null,
                  decoration: const InputDecoration(labelText: '我想记住的内容'),
                  onChanged: (v) => text = v,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, text),
              child: const Text('确认使用'),
            ),
          ],
        ),
      );
      if (answer == null) return;
      await store.confirm(source, answer, original: original);
      if (mounted) reload();
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> remove(CompanionMemory m) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('删除这条记忆？'),
        content: const Text('作为来源的记录仍保存在记录页。'),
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
    if (yes != true) return;
    try {
      await store.remove(m);
      if (mounted) reload();
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('陪伴记忆'),
      actions: [
        IconButton(
          tooltip: '从记录添加记忆',
          onPressed: edit,
          icon: const Icon(Icons.add),
        ),
      ],
    ),
    body: FutureBuilder<List<CompanionMemory>>(
      future: items,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: reload);
        }
        final memories = snapshot.data;
        if (memories == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (memories.isEmpty) {
          return Center(
            child: TextButton(onPressed: edit, child: const Text('选择第一份来源记录')),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: memories.length,
          separatorBuilder: (_, _) => const Divider(),
          itemBuilder: (_, i) {
            final m = memories[i];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.text, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  !m.enabled
                      ? '已停止使用'
                      : m.usable
                      ? '本人确认'
                      : '来源已修订或撤回',
                ),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RecordDetail(
                            repository: widget.repository,
                            entryId: m.source.id,
                          ),
                        ),
                      ),
                      child: const Text('查看来源'),
                    ),
                    TextButton(
                      onPressed: () => edit(m),
                      child: const Text('修正'),
                    ),
                    if (m.enabled)
                      TextButton(
                        onPressed: () async {
                          try {
                            await store.stop(m);
                            if (mounted) reload();
                          } catch (e) {
                            if (context.mounted) showFailure(context, e);
                          }
                        },
                        child: const Text('停止使用'),
                      )
                    else
                      TextButton(
                        onPressed: () => edit(m),
                        child: const Text('核对并恢复'),
                      ),
                    TextButton(
                      onPressed: () => remove(m),
                      child: const Text('删除'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    ),
  );
}
