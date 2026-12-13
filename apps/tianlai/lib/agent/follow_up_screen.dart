import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_config_device.dart';
import '../companion/companion_memory.dart';
import '../companion/memory_screen.dart';
import '../connectors/connector_contract.dart';
import '../records/record.dart';
import '../share/shared_text.dart';
import '../ui/app_theme.dart';
import '../ui/editor_scaffold.dart';
import 'daily_agenda.dart';
import 'external_brief.dart';
import 'external_brief_view.dart';
import 'review_reminders.dart';
import 'weekly_steps.dart';
import 'agent_provider.dart';
import 'follow_ups.dart';
import 'follow_up_schedule.dart';
import 'linked_issue.dart';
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

Future<void> editFollowUp(
  BuildContext context,
  FollowUpStore store,
  FollowUp item,
) async {
  try {
    final current = FollowUp.fromTask(await store.runtime.task(item.task.id));
    if (current == null) throw const RecordConflict('这项待办已结束。');
    if (!context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Editor(store: store, draft: '', item: current),
      ),
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
  }
}

class FollowUpScreen extends StatefulWidget {
  static const routeName = '/daily-brief';
  const FollowUpScreen({
    super.key,
    required this.store,
    required this.draft,
    this.now,
  });
  final DateTime Function()? now;
  final FollowUpStore store;
  final String draft;

  @override
  State<FollowUpScreen> createState() => _FollowUpScreenState();
}

class _FollowUpScreenState extends State<FollowUpScreen> {
  late Future<List<FollowUp>> items = widget.store.active();
  Future<List<CompanionMemory>> _recent() =>
      CompanionMemoryStore(widget.store.runtime.database).list(forModel: true);
  late Future<List<CompanionMemory>> recent = _recent();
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
      recent = _recent();
    });
  }

  Future<void> _edit([FollowUp? item]) async {
    if (ModalRoute.of(context)?.isCurrent == false ||
        _busy.contains(item?.task.id)) {
      return;
    }
    if (item != null) return editFollowUp(context, widget.store, item);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Editor(store: widget.store, draft: widget.draft),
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

  Future<void> _remind(FollowUp item) async {
    if (!_busy.add(item.task.id)) return;
    setState(() {});
    try {
      if (!item.remind) {
        if (!await _confirm(
              context,
              '到时提示这条待办？',
              '${item.task.title}\n${followUpTime(item.at)}\n\n后台仅提示有待办到期，22:00 至次日 09:00 顺延到早上。系统省电可能延迟通知。',
              '开启提醒',
            ) ||
            !mounted) {
          return;
        }
        if (!await ReviewReminders.allowTask()) {
          if (mounted) _notice('未获通知权限，待办仍保留。');
          return;
        }
      }
      if (!mounted) return;
      await widget.store.save(
        (title: item.task.title, at: item.at),
        source: item.source,
        original: item,
        remind: !item.remind,
      );
    } catch (_) {
      if (mounted) _notice('未能更改提醒，请检查系统通知权限。');
    } finally {
      if (mounted) setState(() => _busy.remove(item.task.id));
    }
  }

  Widget _controls(FollowUp item) {
    final future = item.at?.isAfter((widget.now ?? DateTime.now)()) == true;
    return PopupMenuButton<String>(
      tooltip: '管理待办',
      enabled: !_busy.contains(item.task.id),
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: (action) {
        switch (action) {
          case 'edit':
            _edit(item);
          case 'alert':
            _remind(item);
          default:
            _act(item, action);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'done', child: Text('完成')),
        PopupMenuItem(
          value: 'edit',
          child: Text(item.issue == null ? '修改' : '查看出处与修改'),
        ),
        if (future || item.remind)
          PopupMenuItem(
            value: 'alert',
            child: Text(item.remind ? '关闭提醒' : '到时提醒'),
          ),
        if (future) const PopupMenuItem(value: 'calendar', child: Text('交给日历')),
        const PopupMenuItem(value: 'cancel', child: Text('取消待办')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    appBar: tianlaiDetailBar(context, '每日简报'),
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
          final now = (widget.now ?? DateTime.now)();
          final draft = widget.draft.trim().isNotEmpty;
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _BriefDate(day: now, draft: draft, add: () => _edit()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ExternalBriefView(
                      store: widget.store,
                      items: rows,
                      now: (widget.now ?? DateTime.now)(),
                      edit: _edit,
                      importTask: (a, i) =>
                          reviewExternalTask(context, widget.store, a, i),
                    ),
                    DailyAgenda(
                      items: rows,
                      controls: _controls,
                      edit: _edit,
                      now: widget.now,
                      summary: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          WeeklySteps(
                            repository: widget.store.runtime.repository,
                            now: (widget.now ?? DateTime.now)(),
                          ),
                          FutureBuilder<List<CompanionMemory>>(
                            future: recent,
                            builder: (context, s) {
                              if (s.hasError) {
                                return TextButton(
                                  onPressed: _reload,
                                  child: const Text('重新读取近期记忆'),
                                );
                              }
                              if (s.connectionState != ConnectionState.done ||
                                  s.data?.isNotEmpty != true) {
                                return const SizedBox.shrink();
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const TianlaiRule(),
                                  TextButton.icon(
                                    onPressed: () async {
                                      await Navigator.of(context).push<void>(
                                        MaterialPageRoute(
                                          builder: (_) => MemoryScreen(
                                            repository:
                                                widget.store.runtime.repository,
                                          ),
                                        ),
                                      );
                                      if (mounted) _reload();
                                    },
                                    icon: const Icon(
                                      Icons.bookmark_outline_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('最近确认的记忆'),
                                  ),
                                  for (final memory in s.requireData.take(2))
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Text(
                                        memory.text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _BriefDate extends StatelessWidget {
  const _BriefDate({required this.day, required this.draft, required this.add});
  final DateTime day;
  final bool draft;
  final VoidCallback add;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    final scene = day.hour < 5 || day.hour >= 18
        ? 'evening'
        : day.hour < 11
        ? 'morning'
        : 'noon';
    return TianlaiSceneBand(
      asset: 'assets/visuals/companion-$scene.webp',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 12, 16),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              label: briefDate(day),
              excludeSemantics: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    day.day.toString().padLeft(2, '0'),
                    style: numerals(t.headlineLarge!).copyWith(
                      fontSize: large ? 32 : 48,
                      height: 1.15,
                      color: context.tianlai.accentText,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${day.month} 月', style: t.titleMedium),
                        Text(
                          briefDate(day).split('  ').last,
                          style: t.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: add,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(draft ? '用当前草稿建待办' : '新建待办'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> reviewExternalTask(
  BuildContext context,
  FollowUpStore store,
  ConnectorAccount account,
  ConnectorItem item,
) async {
  try {
    final db = store.runtime.database;
    final issue = await LinkedIssue.fromItem(db, account, item);
    final previous = await issue.previous(db);
    if (!context.mounted) return;
    FollowUp? existing;
    if (previous != null) {
      if (previous.active) {
        existing = FollowUp.fromTask(await store.runtime.task(previous.id));
        if (existing == null) throw const RecordConflict('待办状态已变化，请重新查看。');
      } else if (!await _confirm(
        context,
        '这条事项曾经处理过',
        '上次的待办已完成或取消。要为同一事项再建一条待办吗？',
        '重新创建',
      )) {
        return;
      }
    }
    if (!context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Editor(
          store: store,
          draft: '',
          item: existing,
          issue: existing?.issue ?? issue,
          issueTitle: item.title,
          confirmedPrevious: previous?.id,
        ),
      ),
    );
  } on ConnectorFailure catch (e) {
    if (context.mounted) showFailure(context, e);
  } on RecordConflict catch (e) {
    if (context.mounted) showFailure(context, e);
  }
}

Future<void> reviewSharedTask(
  BuildContext context,
  FollowUpStore store,
  String text,
) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => _Editor(store: store, draft: text, shared: true),
  ),
);

class _IssueSource extends StatefulWidget {
  const _IssueSource(this.issue, this.store);
  final LinkedIssue issue;
  final FollowUpStore store;
  @override
  State<_IssueSource> createState() => _IssueSourceState();
}

class _IssueSourceState extends State<_IssueSource>
    with WidgetsBindingObserver {
  late Future<bool> access = check();
  Future<bool> check() => widget.issue.available(widget.store.runtime.database);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() => access = check());
  }

  Future<void> open() async {
    final issue = widget.issue;
    try {
      if (!await check()) {
        if (mounted) setState(() => access = Future.value(false));
        return;
      }
      if (!mounted) return;
      await phoneChannel.invokeMethod<void>('openIssue', {
        'repo': issue.scope,
        'number': int.parse(issue.externalId),
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法打开原项，请检查连接和浏览器。')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: access,
    builder: (context, s) {
      final allowed =
          s.connectionState == ConnectionState.done && s.data == true;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            allowed
                ? widget.issue.label
                : s.connectionState == ConnectionState.done
                ? '来源已失效或暂停，本机待办仍可编辑。'
                : '正在核对来源…',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('核对时间  ${followUpTime(widget.issue.checkedAt)}'),
          if (allowed && !widget.issue.github) ...[
            FutureBuilder<ConnectorAccount?>(
              future: widget.store.runtime.repository.connectors.account(
                widget.issue.connection,
              ),
              builder: (_, account) =>
                  Text(account.data?.displayName ?? '正在核对清单…'),
            ),
            Text('原项到期  ${dueLabel(widget.issue.dueDay, widget.issue.dueAt)}'),
          ],
          if (allowed && widget.issue.github)
            TextButton.icon(
              onPressed: open,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('查看原项'),
            ),
          const SizedBox(height: 12),
        ],
      );
    },
  );
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.store,
    required this.draft,
    this.item,
    this.issueTitle,
    this.issue,
    this.confirmedPrevious,
    this.shared = false,
  });
  final LinkedIssue? issue;
  final String? confirmedPrevious;
  final bool shared;
  final String? issueTitle;
  final FollowUpStore store;
  final String draft;
  final FollowUp? item;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final title = TextEditingController(
    text: widget.item?.task.title ?? widget.issueTitle,
  );
  late final excerpt = TextEditingController(text: widget.draft.trim());
  late DateTime? at = widget.item == null
      ? widget.issue?.dueAt
      : widget.item!.at;
  late String? day = widget.item == null
      ? widget.issue?.dueDay
      : widget.item!.day;
  final token = AgentCancellationToken();
  String? notice;
  bool busy = false;
  bool saving = false;
  bool _checking = false;
  String? _error;

  bool get _changed =>
      title.text != (widget.item?.task.title ?? widget.issueTitle ?? '') ||
      excerpt.text != widget.draft.trim() ||
      at != (widget.item == null ? widget.issue?.dueAt : widget.item!.at) ||
      day != (widget.item == null ? widget.issue?.dueDay : widget.item!.day);

  void _changedText(String _) => setState(() {
    _error = null;
    notice = null;
  });

  String get source {
    if (widget.shared) return '系统分享';
    if (widget.issueTitle != null) return widget.issue!.source;
    if (widget.item != null) return widget.item!.source;
    final text = excerpt.text.trim();
    if (text.isEmpty) return '手动填写';
    return RegExp(r'【(短信|当前通知|联系人|文件|系统分享)摘录】').firstMatch(text)?.group(1) ??
        '对话草稿';
  }

  @override
  void dispose() {
    token.cancelled = true;
    title.dispose();
    excerpt.dispose();
    super.dispose();
  }

  void _schedule(DateTime? date, TimeOfDay? time) {
    if (busy || saving) return;
    setState(() {
      at = date == null || time == null
          ? null
          : DateTime(date.year, date.month, date.day, time.hour, time.minute);
      day = time == null ? date?.toString().substring(0, 10) : null;
      _error = null;
      notice = null;
    });
  }

  Future<void> _extract() async {
    final text = excerpt.text.trim();
    if (widget.shared && sharedTextProblem(text) != null) {
      setState(() => notice = sharedTextProblem(text));
      return;
    }
    if (text.isEmpty || text.length > 500) {
      setState(() => notice = '请把要识别的文字调整为 1 到 500 个字。');
      return;
    }
    if (busy || saving || _checking) return;
    _checking = true;
    try {
      await _confirmExtraction(text);
    } catch (_) {
      if (mounted) setState(() => notice = '暂时无法使用在线服务，可直接填写标题与时间。');
    } finally {
      _checking = false;
    }
  }

  Future<void> _confirmExtraction(String text) async {
    final config = await AiConfigDevice.read();
    if (!mounted ||
        busy ||
        saving ||
        excerpt.text.trim() != text ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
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
          '以下文字和本机时间会发送到 ${uri.host}，可能产生费用。结果会替换当前标题和时间，请核对后保存。\n\n$text',
          '确认提取',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      _error = null;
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
          day = null;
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
    FocusScope.of(context).unfocus();
    notice = null;
    if (title.text.trim().isEmpty || title.text.length > 80) {
      setState(() => _error = '请填写 1 到 80 个字的标题。');
      return;
    }
    if (at != null && !at!.isAfter(DateTime.now())) {
      setState(() => _error = '时间已过，请修改或清除时间。');
      return;
    }
    setState(() {
      _error = null;
      saving = true;
    });
    try {
      await widget.store.save(
        (title: title.text, at: at),
        source: source,
        original: widget.item,
        issue: widget.issue,
        clearDay: day == null,
        selectedDay: day,
        confirmedPrevious: widget.confirmedPrevious,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          _error = e is RecordConflict ? e.message : '待办未能保存，输入已保留，请重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => TianlaiEditorScaffold(
    title: widget.item == null ? '新建待办' : '修改待办',
    saving: saving,
    changed: _changed,
    saveLabel: '确认保存',
    errorText: _error,
    onSave: busy ? null : _save,
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.radio_button_unchecked_rounded,
                  color: context.tianlai.accentText,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const Key('follow-up-title'),
                    controller: title,
                    onChanged: _changedText,
                    enabled: !busy && !saving,
                    maxLength: 80,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.done,
                    style: Theme.of(context).textTheme.headlineLarge,
                    decoration: InputDecoration(
                      hintText: '想做的一件事',
                      hintStyle: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(color: context.tianlai.placeholder),
                      counterText: title.text.characters.length < 65
                          ? ''
                          : null,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 12),
            IgnorePointer(
              ignoring: busy || saving,
              child: FollowUpSchedule(day: day, at: at, onChanged: _schedule),
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 14),
            if (widget.issueTitle != null && widget.item != null)
              const Text('已关联这条事项，正在查看已有待办。'),
            if (widget.item?.issue ?? widget.issue case final issue?)
              _IssueSource(issue, widget.store),
            if (widget.draft.trim().isNotEmpty) ...[
              TextField(
                controller: excerpt,
                enabled: !busy && !saving,
                onChanged: _changedText,
                minLines: 2,
                maxLines: 5,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: '要提取的文字',
                  helperText: '可删去隐私内容，原草稿不变',
                  helperMaxLines: 3,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: busy || saving ? null : _extract,
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('用 DeepSeek 提取'),
                ),
              ),
              if (busy) const LinearProgressIndicator(),
              const SizedBox(height: 20),
            ],
            if (widget.draft.trim().isEmpty &&
                (widget.item?.issue ?? widget.issue) == null)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  Icon(
                    Icons.edit_calendar_outlined,
                    size: 17,
                    color: context.tianlai.muted,
                  ),
                  Text(source, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            if (notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(liveRegion: true, child: Text(notice!)),
              ),
            const SizedBox(height: 12),
            Text(
              (widget.item?.issue ?? widget.issue) != null
                  ? '会保存标题、时间和事项出处，不修改 $source。'
                  : '仅保存标题、时间和来源类型。不会发送对话，也不会自动写入日历。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}
