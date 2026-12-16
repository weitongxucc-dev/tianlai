import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
import 'agent_contract.dart';
import 'follow_ups.dart';
import 'follow_up_schedule.dart';
import 'local_follow_up.dart';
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

Future<void> confirmFollowUpEnd(
  BuildContext context,
  FollowUpStore store,
  FollowUp item, {
  required bool done,
}) async {
  final accepted = await _confirm(
    context,
    done ? '标记为已完成？' : '取消这条待办？',
    '${item.task.title}\n${item.scheduleLabel}\n将从待办列表移除，系统日历不受影响。',
    done ? '确认完成' : '确认取消',
  );
  if (accepted && context.mounted) await store.finish(item, done: done);
}

Future<void> reviewMemoryTask(
  BuildContext context,
  FollowUpStore store,
  String messageId,
  FollowUpMemory memory,
) async {
  final draft = LocalFollowUpDraft.fromMemory(messageId, memory);
  try {
    final previous = await store.previousFor(draft);
    final current = await CompanionMemoryStore(
      store.runtime.database,
    ).isCurrent(memory.id, memory.revision);
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!current) throw const RecordConflict('这条记忆已更改或不再可用。');
    if (previous != null) {
      final item = FollowUp.fromTask(previous);
      if (item == null) throw const RecordConflict('从这里记下的待办已结束。');
      return editFollowUp(context, store, item);
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Editor(store: store, draft: '', localDraft: draft),
      ),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(e is RecordConflict ? e.message : '暂时打不开待办，请稍后再试。'),
      ),
    );
  }
}

Future<void> editFollowUp(
  BuildContext context,
  FollowUpStore store,
  FollowUp item, {
  String? originalText,
  bool reschedule = false,
}) async {
  try {
    final current = FollowUp.fromTask(await store.runtime.task(item.task.id));
    if (current == null) throw const RecordConflict('这项待办已结束。');
    if (!context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Editor(
          store: store,
          draft: '',
          item: current,
          originalText: originalText,
          reschedule: reschedule,
        ),
      ),
    );
  } catch (error) {
    if (!context.mounted) return;
    final text = error is RecordConflict
        ? '这条待办已不在列表里，请返回查看其他待办。'
        : '暂时打不开这条待办，请稍后再试。';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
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
    if (item != null) {
      final matches =
          item.source == '当前通知' &&
          LocalFollowUpDraft.fromText(widget.draft).operationId == item.task.id;
      return editFollowUp(
        context,
        widget.store,
        item,
        originalText: matches ? widget.draft : null,
      );
    }
    if (!_busy.add('new')) return;
    try {
      await _reviewDraft(context, widget.store, widget.draft);
    } catch (_) {
      if (mounted) _notice('暂时无法核对原待办，请稍后再试。');
    } finally {
      _busy.remove('new');
    }
  }

  bool _isFuture(FollowUp item) =>
      item.at?.isAfter((widget.now ?? DateTime.now)()) == true;

  Future<bool> _canSchedule(FollowUp item) async {
    final current = await widget.store.runtime.task(item.task.id);
    if (!mounted) return false;
    if (current.status != item.task.status ||
        current.title != item.task.title ||
        current.inputJson != item.task.inputJson) {
      _notice('待办已变化，请重新核对。');
      _reload();
      return false;
    }
    if (!_isFuture(item)) {
      _notice('请先把待办改到未来时间。');
      return false;
    }
    return true;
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
        if (!await _canSchedule(item)) return;
        await phoneChannel.invokeMethod<void>('calendarDraft', {
          'title': item.task.title,
          'start': at.millisecondsSinceEpoch,
        });
        if (mounted) _notice('是否保存请在系统日历中核对。');
      } else {
        await confirmFollowUpEnd(
          context,
          widget.store,
          item,
          done: action == 'done',
        );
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
        if (!await _canSchedule(item)) return;
        if (!await ReviewReminders.allowTask()) {
          if (mounted) _notice('未获通知权限，待办仍保留。');
          return;
        }
        if (!mounted) return;
        if (!_isFuture(item)) {
          _notice('请先把待办改到未来时间。');
          return;
        }
      }
      await widget.store.save(
        (title: item.task.title, at: item.at),
        source: item.source,
        original: item,
        remind: !item.remind,
      );
    } on RecordConflict catch (error) {
      if (mounted) {
        _notice(error.message);
        _reload();
      }
    } catch (_) {
      if (mounted) _notice('未能更改提醒，请检查系统通知权限。');
    } finally {
      if (mounted) setState(() => _busy.remove(item.task.id));
    }
  }

  Widget _controls(FollowUp item) {
    final future = _isFuture(item);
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
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('暂时无法核对这条事项，请刷新列表后再试。')));
    }
  }
}

Future<void> reviewSharedTask(
  BuildContext context,
  FollowUpStore store,
  String text, {
  required String batchId,
}) => _reviewDraft(context, store, text, batchId: batchId);

String _reviewSchedule(FollowUp item) {
  final day = item.day;
  final date = day == null ? item.at?.toLocal() : DateTime.tryParse(day);
  if (date == null) return '未定时间';
  return _scheduleLabel(date, timed: day == null);
}

String _scheduleLabel(DateTime date, {required bool timed}) {
  final label = '${date.year}年${date.month}月${date.day}日';
  if (!timed) return label;
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '$label $hour:$minute';
}

Future<void> _reviewDraft(
  BuildContext context,
  FollowUpStore store,
  String text, {
  String? batchId,
}) async {
  final original = LocalFollowUpDraft.fromText(text, batchId: batchId);
  var draft = original;
  while (draft.source == '当前通知' || batchId != null) {
    final previous = await store.previousFor(draft);
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    if (previous == null) break;
    final item = FollowUp.fromTask(previous);
    final status = switch (previous.status) {
      AgentTaskStatus.succeeded => '已完成',
      AgentTaskStatus.cancelled => '已取消',
      _ => item == null ? '已结束' : _reviewSchedule(item),
    };
    final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(batchId == null ? '是同一件事吗？' : '这次分享已建过待办'),
        content: Text(
          '${previous.title}\n$status\n\n'
          '${batchId == null ? "这条通知和上次的内容一样。" : ""}'
          '${item == null ? "原待办已结束，不会重新添加。" : "你可以先看看，保存后才会修改。"}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('返回'),
          ),
          if (batchId == null)
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'next'),
              child: const Text('是另一件事'),
            ),
          if (item != null)
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'edit'),
              child: const Text('查看或修改'),
            ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (choice == 'next') {
      draft = draft.nextNotification();
      continue;
    }
    if (choice == 'edit' && item != null) {
      await editFollowUp(context, store, item, originalText: text);
    }
    return;
  }
  // A reschedule often changes both the wording and the notification time.
  // Only the user can link that new excerpt to a previous task.
  if (draft == original && draft.source == '当前通知') {
    final candidates = (await store.active())
        .where((item) => item.source == '当前通知')
        .toList();
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    if (candidates.isNotEmpty) {
      final choice = await showDialog<String>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: const Text('是改期通知吗？'),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text('如果是，请选原来的待办核对时间。确认保存前不会修改。'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, 'new'),
              child: const Text('这是新待办'),
            ),
            for (final item in candidates)
              ListTile(
                title: Text(item.task.title),
                subtitle: Text(_reviewSchedule(item)),
                onTap: () => Navigator.pop(dialog, item.task.id),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('返回'),
            ),
          ],
        ),
      );
      if (!context.mounted || choice == null) return;
      if (choice != 'new') {
        final item = candidates.singleWhere((item) => item.task.id == choice);
        await editFollowUp(
          context,
          store,
          item,
          originalText: text,
          reschedule: true,
        );
        return;
      }
    }
  }
  if (!context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => _Editor(store: store, draft: text, localDraft: draft),
    ),
  );
}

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
    this.localDraft,
    this.originalText,
    this.reschedule = false,
  });
  final bool reschedule;
  final String? originalText;
  final LinkedIssue? issue;
  final String? confirmedPrevious;
  final LocalFollowUpDraft? localDraft;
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
  late final local =
      widget.localDraft?.memory != null || widget.draft.trim().isNotEmpty
      ? widget.localDraft
      : null;
  FollowUpMemory? get _memory => widget.item?.memory ?? local?.memory;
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
  bool _extracted = false;
  bool _excerptChanged = false;
  bool _sourceBlocked = false;
  late bool _remind = widget.item?.remind ?? false;
  String? _error;
  NotificationSchedule? _suggestion;

  @override
  void initState() {
    super.initState();
    if (widget.reschedule) _readNewTime();
  }

  Future<void> _readNewTime() async {
    if (!await _canReadExcerpt() || !mounted) return;
    final suggestion = notificationSchedule(widget.originalText!);
    final now = DateTime.now();
    final earliest = suggestion?.timed == true ? now : DateUtils.dateOnly(now);
    setState(() {
      if (suggestion == null || suggestion.date.isBefore(earliest)) {
        notice = '没找到明确的新时间，请核对通知后手动选择。';
      } else {
        _suggestion = suggestion;
      }
    });
  }

  Widget _newTime(NotificationSchedule suggestion) {
    final (:date, :timed) = suggestion;
    final original = widget.item!;
    final selected = timed
        ? at == date
        : day == date.toString().substring(0, 10);
    final label = _scheduleLabel(date, timed: timed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('原安排：${_reviewSchedule(original)}。确认保存后才会更改。'),
        if (selected)
          TextButton(
            onPressed: saving
                ? null
                : () => _schedule(
                    original.at ?? DateTime.tryParse(original.day ?? ''),
                    original.at == null
                        ? null
                        : TimeOfDay.fromDateTime(original.at!),
                  ),
            child: const Text('恢复原安排'),
          )
        else
          FilledButton.tonal(
            onPressed: saving
                ? null
                : () => _schedule(
                    date,
                    timed ? TimeOfDay.fromDateTime(date) : null,
                  ),
            child: Text('按通知改到$label${timed ? "" : "（仅日期）"}'),
          ),
      ],
    );
  }

  bool get _changed =>
      _remind != (widget.item?.remind ?? false) ||
      title.text != (widget.item?.task.title ?? widget.issueTitle ?? '') ||
      excerpt.text != widget.draft.trim() ||
      at != (widget.item == null ? widget.issue?.dueAt : widget.item!.at) ||
      day != (widget.item == null ? widget.issue?.dueDay : widget.item!.day);

  void _changedText(String _) => setState(() {
    _error = null;
    notice = null;
  });

  String get source {
    if (widget.issueTitle != null) return widget.issue!.source;
    if (widget.item != null) return widget.item!.source;
    return local?.source ?? '手动填写';
  }

  String get _origin => switch (source) {
    '记忆' => '来自对话中的记忆',
    '当前通知' => '来自手机通知',
    '系统分享' => '来自你分享的文字',
    '手动填写' => '手动填写',
    '短信' || '联系人' || '文件' || '对话草稿' => '来自$source',
    _ => '本机待办',
  };

  String get _originHelp => switch (source) {
    '当前通知' => '待办里没有保存通知原文。通知还在时，可以去手机通知栏核对。',
    '短信' => '待办里没有保存短信原文。请到短信应用核对。',
    '系统分享' => '待办里没有保存分享原文。请回到分享文字的应用核对。',
    '对话草稿' => '待办里没有保存草稿原文。草稿还在时，可以回到对话核对。',
    '文件' => '待办里没有保存文件内容。请打开原文件核对。',
    '联系人' => '需要核对姓名时，请查看手机通讯录。',
    _ => '',
  };

  Future<bool> _canReadExcerpt() async {
    final key = switch (source) {
      '当前通知' => 'notices',
      '短信' => 'sms',
      _ => null,
    };
    if (key == null) return true;
    try {
      final status = await phoneChannel.invokeMapMethod<String, bool>('status');
      if (status?[key] == true) {
        if (mounted && _sourceBlocked) setState(() => _sourceBlocked = false);
        return true;
      }
    } on MissingPluginException {
      // No phone source on this device.
    } on PlatformException {
      // A failed permission check cannot grant access.
    }
    if (mounted) {
      setState(() => _sourceBlocked = true);
    }
    return false;
  }

  Future<void> _showOriginal() async {
    FocusScope.of(context).unfocus();
    if (!await _canReadExcerpt() ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(_origin),
        scrollable: true,
        content: Text(widget.originalText ?? widget.draft),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('返回待办'),
          ),
        ],
      ),
    );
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
      if (at == null) _remind = false;
      _error = null;
      notice = null;
    });
  }

  Future<void> _extract() async {
    final text = excerpt.text.trim();
    if (source == '系统分享' && sharedTextProblem(text) != null) {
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
      if (!await _canReadExcerpt() || !mounted) return;
      await _confirmExtraction(text);
    } catch (_) {
      if (mounted) setState(() => notice = '暂时无法使用在线服务，可直接填写标题与时间。');
    } finally {
      _checking = false;
    }
  }

  Future<void> _confirmExtraction(String text) async {
    final config = await widget.store.runtime.repository.aiConfig.read();
    if (!mounted ||
        busy ||
        saving ||
        excerpt.text.trim() != text ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!config.deepseekConfigured) {
      setState(() => notice = '还没连接 DeepSeek，可以直接填写标题和时间。');
      return;
    }
    final model = DeepSeekAgentProvider(
      isCurrent: config.isCurrent,
      apiKey: config.deepseekApiKey,
      model: config.deepseekPolishModel,
      baseUrl: config.deepseekBaseUrl,
      endpointOverride: config.deepseekEndpoint,
      maxRetries: 0,
    );
    final uri = Uri.tryParse(model.endpoint);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      setState(() => notice = '暂时无法安全连接 DeepSeek，请直接填写标题和时间。');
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
    if (!await _canReadExcerpt() || !mounted || excerpt.text.trim() != text) {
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
          _remind = false;
          day = null;
          _extracted = true;
          notice = at == null ? '未找到明确时间，可手动选择。' : '请核对识别出的标题和时间。';
        }
      });
    } catch (_) {
      if (mounted) setState(() => notice = '这次没有提取成功，可手动填写或重试。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  LocalFollowUpConfirmation _snapshot(LocalFollowUpDraft draft) =>
      draft.review(excerpt: excerpt.text, title: title.text, at: at, day: day);

  Future<LocalFollowUpConfirmation?> _reviewLocal(
    LocalFollowUpDraft draft,
  ) async {
    final request = _snapshot(draft);
    final unscheduled = request.day == null && request.at == null;
    if (draft.source == '当前通知' ||
        (unscheduled && draft.source == '对话草稿') ||
        _extracted ||
        _excerptChanged) {
      final when = request.day ?? followUpTime(request.at);
      if (!await _confirm(
            context,
            unscheduled ? '时间未定，先保存待办？' : '核对本机待办',
            '${request.title}\n$when · ${request.source}\n\n'
            '${_remind ? "同时申请到时提醒，不写入系统日历。" : "只保存这一条，不会设置提醒或写入系统日历。"}',
            unscheduled ? '按未定时间保存' : '保存这条待办',
          ) ||
          !mounted) {
        return null;
      }
      if (request.fingerprint != _snapshot(draft).fingerprint) {
        throw const RecordConflict('草稿已变化，请重新核对。');
      }
    }
    return request;
  }

  Future<void> _save() async {
    if (busy || saving || _checking) return;
    FocusScope.of(context).unfocus();
    notice = null;
    if (title.text.trim().isEmpty || title.text.length > 80) {
      setState(() => _error = '请填写 1 到 80 个字的标题。');
      return;
    }
    _checking = true;
    try {
      LocalFollowUpConfirmation? request;
      if (local case final draft?) {
        request = await _reviewLocal(draft);
        if (request == null || !mounted) return;
      }
      if (at != null && !at!.isAfter(DateTime.now())) {
        throw const RecordConflict('时间已过，请修改或清除时间。');
      }
      setState(() {
        _error = null;
        saving = true;
      });
      final shared = source == '系统分享';
      var remind = shared && _remind && at != null;
      bool? access;
      if (remind) {
        if (widget.item?.remind == true) {
          // 改期保留本人原来的提醒选择，只核对系统权限，不重新申请。
          access = await ReviewReminders.taskAccess();
        } else {
          try {
            access = await ReviewReminders.allowTask();
          } on MissingPluginException {
            access = false;
          } on PlatformException {
            access = false;
          }
          remind = access;
        }
        if (!mounted) return;
        if (!at!.isAfter(DateTime.now())) {
          throw const RecordConflict('时间已过，请修改或清除时间。');
        }
      }
      var replayed = false;
      if (request != null) {
        final receipt = await widget.store.confirm(request, remind: remind);
        replayed = receipt.replayed;
        if (mounted && !receipt.replayed && _memory != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('已记在「每日简报」的待办里。')));
        }
        if (mounted && receipt.replayed) {
          final message = switch (receipt.status) {
            AgentTaskStatus.succeeded => '这条待办已完成。',
            AgentTaskStatus.cancelled => '这条待办已取消。',
            _ => '这条待办已保存，请在每日简报查看。',
          };
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      } else {
        await widget.store.save(
          (title: title.text, at: at),
          source: source,
          original: widget.item,
          remind: shared ? remind : null,
          issue: widget.issue,
          clearDay: day == null,
          selectedDay: day,
          confirmedPrevious: widget.confirmedPrevious,
        );
      }
      if (!mounted) return;
      if (shared && !replayed) {
        final message = switch ((remind, access)) {
          (true, true) =>
            '已保存待办，计划在${followUpTime(ReviewReminders.deliveryAt(at!))}提醒。',
          (true, false) => '待办已保存，系统通知已关闭。可在每日简报中检查通知设置。',
          (true, null) => '待办已保存，暂时无法确认能否提醒。请检查系统通知设置。',
          (false, _) when _remind => '待办已保存，提醒未开启。请检查系统通知权限。',
          _ => '已保存到「每日简报」，未设置提醒。',
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          _error = e is RecordConflict ? e.message : '待办未能保存，输入已保留，请重试。';
        });
      }
    } finally {
      _checking = false;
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
            if ((widget.item?.issue ?? widget.issue) == null) ...[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (source != '手动填写')
                    Text(
                      _origin,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  if ((local != null && _memory == null) ||
                      widget.originalText != null)
                    TextButton(
                      onPressed: busy || saving ? null : _showOriginal,
                      child: const Text('查看原文'),
                    ),
                ],
              ),
              if (_memory case final memory?)
                ListenableBuilder(
                  listenable: widget.store.runtime.repository,
                  builder: (context, _) => FutureBuilder(
                    future: CompanionMemoryStore(
                      widget.store.runtime.database,
                    ).verifiedOrigin(memory.id, memory.revision),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        snapshot.data?.text ?? '这条记忆已更改或不再可用。',
                        style: Theme.of(context).textTheme.bodyMedium,
                      );
                    },
                  ),
                ),
              if (_sourceBlocked)
                Text(
                  '暂时无法查看原文。请到${source == "短信" ? "短信应用" : "手机通知栏"}核对，也可以直接填写标题和时间。',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else if (local == null &&
                  widget.originalText == null &&
                  _originHelp.isNotEmpty)
                Text(_originHelp, style: Theme.of(context).textTheme.bodySmall),
            ],
            if (!_sourceBlocked && _suggestion != null) _newTime(_suggestion!),
            if (local != null)
              Text(
                day == null && at == null
                    ? '请选择时间，也可以先保存为「未定时间」。'
                    : '${day ?? followUpTime(at)} · 请核对待办时间',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const Divider(),
            const SizedBox(height: 12),
            IgnorePointer(
              ignoring: busy || saving,
              child: FollowUpSchedule(day: day, at: at, onChanged: _schedule),
            ),
            if (source == '系统分享' && at != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('到时提醒'),
                subtitle: Text(
                  '${ReviewReminders.deliveryAt(at!) == at ? "" : "夜间静默，顺延到${followUpTime(ReviewReminders.deliveryAt(at!))}。"}'
                  '后台只提示有待办到期。系统省电可能延迟通知。',
                ),
                value: _remind,
                onChanged: busy || saving
                    ? null
                    : (value) => setState(() => _remind = value),
              ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 14),
            if (widget.issueTitle != null && widget.item != null)
              const Text('已关联这条事项，正在查看已有待办。'),
            if (widget.item?.issue ?? widget.issue case final issue?)
              _IssueSource(issue, widget.store),
            if (widget.draft.trim().isNotEmpty && !_sourceBlocked) ...[
              TextField(
                controller: excerpt,
                enabled: !busy && !saving,
                onChanged: (value) {
                  _excerptChanged = true;
                  _changedText(value);
                },
                minLines: 2,
                maxLines: 5,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: '带入的文字',
                  helperText: '可以删去隐私内容。待办不会保存这段文字。',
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
            if (notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(liveRegion: true, child: Text(notice!)),
              ),
            if (source != '手动填写' ||
                _memory != null ||
                (widget.item?.issue ?? widget.issue) != null) ...[
              const SizedBox(height: 12),
              Text(
                _memory != null
                    ? '只保存你填写的标题、时间和记忆出处。不会设置提醒或写入日历。'
                    : (widget.item?.issue ?? widget.issue) != null
                    ? '会保存标题、时间和事项出处，不修改 $source。'
                    : '只把标题、时间和来源存为待办。不会发送消息或写入日历。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
