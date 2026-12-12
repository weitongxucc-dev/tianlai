import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_config_device.dart';
import '../ui/app_theme.dart';
import 'agent_provider.dart';
import 'follow_ups.dart';
import 'phone_sources_screen.dart';

Future<bool> _confirm(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('返回'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class FollowUpScreen extends StatefulWidget {
  const FollowUpScreen({super.key, required this.store, required this.draft});
  final FollowUpStore store;
  final String draft;

  @override
  State<FollowUpScreen> createState() => _FollowUpScreenState();
}

class _FollowUpScreenState extends State<FollowUpScreen> {
  late Future<List<FollowUp>> items = widget.store.active();
  late final Timer clock;
  final _busy = <String>{};
  @override
  void initState() {
    super.initState();
    widget.store.runtime.repository.addListener(_reload);
    clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    clock.cancel();
    widget.store.runtime.repository.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    final next = widget.store.active();
    setState(() {
      items = next;
    });
  }

  Future<void> _edit([FollowUp? item]) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Editor(
          store: widget.store,
          draft: item == null ? widget.draft : '',
          item: item,
        ),
      ),
    );
  }

  Future<void> _act(FollowUp item, String action) async {
    final id = item.task.id;
    if (!_busy.add(id)) return;
    setState(() {});
    try {
      if (action == 'calendar') {
        final at = item.at!;
        if (!await _confirm(
              context,
              '交给系统日历？',
              '${item.task.title}\n${followUpTime(at)} 开始，预填 30 分钟。\n\n只传标题和时间。请在日历里选择提醒并保存。修改或取消待办不会更改日历。',
              '打开日历',
            ) ||
            !mounted) {
          return;
        }
        if (!at.isAfter(DateTime.now())) {
          _notice('请先把待办改到未来时间。');
          return;
        }
        final current = await widget.store.runtime.task(id);
        if (!mounted) return;
        if (current.status != item.task.status ||
            current.title != item.task.title ||
            current.inputJson != item.task.inputJson) {
          _notice('待办已变化，请重新核对。');
          _reload();
          return;
        }
        await phoneChannel.invokeMethod<void>('calendarDraft', {
          'title': current.title,
          'start': at.millisecondsSinceEpoch,
        });
        if (mounted) _notice('是否保存请在系统日历中核对。');
      } else {
        final done = action == 'done';
        if (!await _confirm(
              context,
              done ? '标记为已完成？' : '取消这条待办？',
              '${item.task.title}\n将从待办列表移除，系统日历不受影响。',
              done ? '确认完成' : '确认取消',
            ) ||
            !mounted) {
          return;
        }
        await widget.store.finish(item, done: done);
      }
    } on PlatformException {
      if (mounted) _notice('无法打开日历，请检查设备是否提供日历编辑器。');
    } on MissingPluginException {
      if (mounted) _notice('此设备不支持系统日历。');
    } catch (_) {
      if (mounted) {
        _notice('待办未能更新，请重新核对。');
        _reload();
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: AppBar(title: const Text('我的待办')),
    body: SafeArea(
      child: FutureBuilder<List<FollowUp>>(
        future: items,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadFailure(error: '待办读取失败', onRetry: _reload);
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.requireData;
          final now = DateTime.now();
          final groups = <String, List<FollowUp>>{};
          for (final row in rows) {
            (groups[row.group(now)] ??= []).add(row);
          }
          final theme = Theme.of(context).textTheme;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Text('${now.month} 月 ${now.day} 日', style: theme.labelLarge),
              const SizedBox(height: 8),
              Text(
                '今天 ${groups['今天']?.length ?? 0} 项，已到时间 ${groups['已到时间']?.length ?? 0} 项',
                style: theme.headlineSmall,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add),
                label: Text(widget.draft.trim().isEmpty ? '新建待办' : '用当前草稿建待办'),
              ),
              const SizedBox(height: 12),
              const Text('待办保存在应用中。如需系统提醒，可将定好时间的待办交给日历。'),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 32),
                  child: Text('还没有待办。可以先在陪伴对话中输入文字或引用手机资料。'),
                ),
              for (final entry in groups.entries) ...[
                const SizedBox(height: 24),
                Text(entry.key, style: theme.titleMedium),
                for (final item in entry.value) ...[
                  const SizedBox(height: 12),
                  Text(item.task.title, style: theme.titleLarge),
                  Text(
                    '${followUpTime(item.at)} · ${item.source}',
                    style: theme.bodyMedium,
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: _busy.contains(item.task.id)
                            ? null
                            : () => _act(item, 'done'),
                        child: const Text('完成'),
                      ),
                      TextButton(
                        onPressed: _busy.contains(item.task.id)
                            ? null
                            : () => _edit(item),
                        child: const Text('修改'),
                      ),
                      if (item.at?.isAfter(now) == true)
                        TextButton(
                          onPressed: _busy.contains(item.task.id)
                              ? null
                              : () => _act(item, 'calendar'),
                          child: const Text('交给日历'),
                        ),
                      TextButton(
                        onPressed: _busy.contains(item.task.id)
                            ? null
                            : () => _act(item, 'cancel'),
                        child: const Text('取消待办'),
                      ),
                    ],
                  ),
                  const Divider(),
                ],
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.store, required this.draft, this.item});
  final FollowUpStore store;
  final String draft;
  final FollowUp? item;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final title = TextEditingController(text: widget.item?.task.title);
  late final excerpt = TextEditingController(text: widget.draft.trim());
  late DateTime? at = widget.item?.at;
  final token = AgentCancellationToken();
  String? notice;
  bool busy = false;
  bool saving = false;

  String get source {
    if (widget.item != null) return widget.item!.source;
    final text = excerpt.text.trim();
    if (text.isEmpty) return '手动填写';
    return RegExp(r'【(短信|当前通知|联系人)摘录】').firstMatch(text)?.group(1) ?? '对话草稿';
  }

  @override
  void dispose() {
    token.cancelled = true;
    title.dispose();
    excerpt.dispose();
    super.dispose();
  }

  Future<void> _time() async {
    final now = DateTime.now();
    final current = at?.isAfter(now) == true ? at! : now;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(2099, 12, 31),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (!mounted || time == null) return;
    setState(() {
      at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      notice = null;
    });
  }

  Future<void> _extract() async {
    final text = excerpt.text.trim();
    if (text.isEmpty || text.length > 500) {
      setState(() => notice = '请把要识别的文字调整为 1 到 500 个字。');
      return;
    }
    final config = await AiConfigDevice.read();
    if (!mounted || busy) return;
    if (!config.deepseekConfigured) {
      setState(() => notice = '未配置 DeepSeek，可直接填写标题与时间。');
      return;
    }
    final model = DeepSeekAgentProvider(
      apiKey: config.deepseekApiKey,
      model: config.deepseekPolishModel,
      baseUrl: config.deepseekBaseUrl,
      endpointOverride: config.deepseekEndpoint,
      maxRetries: 0,
    );
    final uri = Uri.tryParse(model.endpoint);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      setState(() => notice = '请先检查 DeepSeek 的 HTTPS 地址。');
      return;
    }
    if (!await _confirm(
          context,
          '交给 DeepSeek 提取？',
          '以下文字和本机时间会发送到 ${uri.host}，可能产生费用。结果会替换下方标题和时间，请核对后保存。\n\n$text',
          '确认提取',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      final result = await suggestFollowUp(
        model,
        text,
        now: DateTime.now(),
        cancellation: token,
      );
      if (!mounted) return;
      setState(() {
        if (result == null) {
          notice = '未识别到明确待办，可手动填写。';
        } else {
          title.text = result.title;
          at = result.at;
          notice = at == null ? '未找到明确时间，可手动选择。' : '请核对识别出的标题和时间。';
        }
      });
    } catch (_) {
      if (mounted) setState(() => notice = '这次没有提取成功，可手动填写或重试。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    if (busy || saving) return;
    if (title.text.trim().isEmpty || title.text.length > 80) {
      setState(() => notice = '请填写 1 到 80 个字的标题。');
      return;
    }
    if (at != null && !at!.isAfter(DateTime.now())) {
      setState(() => notice = '时间已过，请修改或清除时间。');
      return;
    }
    setState(() => saving = true);
    try {
      await widget.store.save(
        (title: title.text, at: at),
        source: source,
        original: widget.item,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          notice = '未能保存待办，请返回列表核对。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.tool,
      appBar: AppBar(title: Text(widget.item == null ? '新建待办' : '修改待办')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            if (widget.draft.trim().isNotEmpty) ...[
              TextField(
                controller: excerpt,
                enabled: !busy && !saving,
                minLines: 2,
                maxLines: 5,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: '要提取的文字',
                  helperText: '可删去隐私内容，原草稿不变',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy || saving ? null : _extract,
                icon: const Icon(Icons.auto_awesome_outlined),
                label: const Text('用 DeepSeek 提取'),
              ),
              if (busy) const LinearProgressIndicator(),
              const SizedBox(height: 24),
            ],
            TextField(
              controller: title,
              enabled: !busy && !saving,
              maxLength: 80,
              decoration: const InputDecoration(labelText: '待办标题'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(followUpTime(at)),
              onTap: busy || saving ? null : _time,
              trailing: at == null
                  ? const Icon(Icons.chevron_right)
                  : IconButton(
                      onPressed: busy || saving
                          ? null
                          : () => setState(() => at = null),
                      tooltip: '清除时间',
                      icon: const Icon(Icons.clear),
                    ),
            ),
            if (notice != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(notice!),
              ),
            const SizedBox(height: 12),
            const Text('仅保存标题、时间和来源类型。不会发送对话，也不会自动写入日历。'),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy || saving ? null : _save,
              child: const Text('确认保存'),
            ),
          ],
        ),
      ),
    ),
  );
}
