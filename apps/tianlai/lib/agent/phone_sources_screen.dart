import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connectors/connector_contract.dart';
import '../connectors/connector_manage_screen.dart';
import '../life/health_connect.dart';
import '../life/life_sources_screen.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'connection_list.dart';
import 'phone_agenda.dart';
import 'text_excerpt.dart';

export 'phone_agenda.dart' show phoneChannel;

String _displayTime(int milliseconds) => DateTime.fromMillisecondsSinceEpoch(
  milliseconds,
).toString().substring(0, 16);

/// Without a repository the conversation picker offers only quotable sources.
/// Returns null on cancel, an empty string for manual entry, or a verified excerpt.
class PhoneSourcesScreen extends StatefulWidget {
  const PhoneSourcesScreen({super.key, required this.repository});
  const PhoneSourcesScreen.picker({super.key}) : repository = null;
  final RecordRepository? repository;

  @override
  State<PhoneSourcesScreen> createState() => _PhoneSourcesState();
}

class _PhoneSourcesState extends State<PhoneSourcesScreen>
    with WidgetsBindingObserver {
  final query = TextEditingController();
  Map<String, bool> access = {};
  List<CalendarEntry> events = [];
  bool? calendar;
  List<String>? health;
  List<ConnectorAccount>? accounts;
  bool accountError = false;
  bool get picker => widget.repository == null;
  bool filtering = false;
  final filter = TextEditingController();
  AppSource? lookup;
  String get source => lookup!.name;
  List<({int time, String text})> results = [];
  String? notice;
  bool busy = false;
  bool searching = false;
  int generation = 0;
  int refreshId = 0;
  BuildContext? dialog;
  bool calendarOpen = false;
  bool awaitingNotifications = false;
  Timer? dayTimer;
  DateTime day = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!picker) {
      dayTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.paused) {
          return;
        }
        if (!DateUtils.isSameDay(day, DateTime.now())) {
          day = DateTime.now();
          setState(() {
            events = [];
          });
          closeSheet();
          refresh();
        } else if (calendar == true) {
          setState(() {});
        }
      });
    }
    refresh();
  }

  void closeSheet() {
    final open = dialog;
    if (open != null &&
        open.mounted &&
        ModalRoute.of(open)?.isCurrent == true) {
      Navigator.pop(open);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      generation++;
      refreshId++;
      closeSheet();
      setState(() {
        results = [];
        notice = null;
        events = [];
      });
    } else if (state == AppLifecycleState.resumed) {
      refresh();
    }
  }

  @override
  void dispose() {
    dayTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    filter.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final ticket = ++refreshId;
    if (!picker) {
      unawaited(loadCalendar(ticket));
      unawaited(loadServices(ticket));
    }
    Map<String, bool> current = {};
    String? problem;
    try {
      current =
          await phoneChannel.invokeMapMethod<String, bool>('status') ?? {};
    } on PlatformException {
      problem = '无法检查系统权限，请稍后重试。';
    } on MissingPluginException {
      problem = '此设备不支持手机资料。';
    }
    if (!mounted || ticket != refreshId) return;
    // Returning from a permission change need not pass through paused.
    // Invalidate in-flight reads as well as the visible list and its preview.
    final wasAllowed = lookup != null && access[source] == true;
    if (wasAllowed && current[source] != true) {
      generation++;
      if (results.isNotEmpty) closeSheet();
      query.clear();
    }
    setState(() {
      access = current;
      if (problem != null) notice = problem;
      if (lookup != null && current[source] != true) {
        results = [];
        notice = problem ?? '权限已变更，请重新搜索。';
      } else if (lookup != null && !wasAllowed) {
        notice = null;
      }
      if (awaitingNotifications) {
        awaitingNotifications = false;
        if (current['notices'] == true) {
          startSearch(AppSource.notices);
        } else {
          notice = '未获得通知使用权。可以稍后重试或手动输入。';
        }
      }
    });
  }

  Future<void> loadCalendar(int ticket) async {
    final date = DateTime.now();
    bool? on;
    List<CalendarEntry> rows = [];
    try {
      on = await agendaEnabled();
      if (on && mounted && ticket == refreshId) rows = await todayCalendar();
    } on MissingPluginException {
      on = null;
    } on PlatformException {
      on = null;
    }
    if (!mounted ||
        ticket != refreshId ||
        !DateUtils.isSameDay(date, DateTime.now())) {
      return;
    }
    if (calendarOpen && on != true) closeSheet();
    setState(() {
      day = date;
      calendar = on;
      events = rows;
    });
  }

  Future<void> loadServices(int ticket) async {
    final repo = widget.repository!;
    final granted = await MethodChannelHealthConnectReader.grantedKinds();
    if (!mounted || ticket != refreshId) return;
    setState(() => health = granted);
    try {
      final values = await repo.agent.connectorAccounts();
      if (!mounted || ticket != refreshId) return;
      setState(() {
        accounts = values;
        accountError = false;
      });
    } on Exception {
      if (mounted && ticket == refreshId) {
        setState(() {
          accounts = null;
          accountError = true;
        });
      }
    }
  }

  Future<void> run(
    Future<void> Function() action, {
    bool showProgress = false,
    bool keepResults = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      searching = showProgress;
      if (!keepResults) results = [];
      notice = null;
    });
    try {
      await action();
    } on PlatformException catch (e) {
      awaitingNotifications = false;
      if (mounted) {
        setState(
          () => notice = switch (e.code) {
            'denied' => '权限受限，请检查系统设置。',
            'tooLarge' => '文件超过 64 KB，请先截取需要的段落。',
            'fileRead' || 'invalid' => '无法读取所选内容，请重新选择。',
            _ => '来源暂不可用，请稍后重试。',
          },
        );
        await refresh();
      }
    } on MissingPluginException {
      awaitingNotifications = false;
      if (mounted) setState(() => notice = '此设备不支持这项功能。');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          searching = false;
        });
      }
    }
  }

  Future<bool> confirm(
    String title,
    String body,
    String label, {
    AppSource? icon,
    String? detail,
    String cancel = '取消',
  }) async {
    final epoch = generation;
    FocusScope.of(context).unfocus();
    final yes = await appSheet<bool>(
      context,
      title: title,
      source: icon,
      onOpen: (ctx) => dialog = ctx,
      children: [
        Text(body),
        if (detail != null) ...[
          const SizedBox(height: 12),
          Text(
            detail,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: context.tianlai.muted),
          ),
        ],
        SheetChoices(label, cancel: cancel),
      ],
    );
    dialog = null;
    return mounted && yes == true && epoch == generation;
  }

  void startSearch(AppSource app) {
    lookup = app;
    query.clear();
    results = [];
    notice = null;
  }

  Future<void> connect(AppSource app) async {
    if (access[app.name] == true) {
      setState(() => startSearch(app));
      return;
    }
    final sms = app == AppSource.sms;
    if (!await confirm(
          sms ? '允许天籁读取短信？' : '允许天籁访问通知？',
          sms ? '连接后，可以查取件、出行和预约信息。' : '在系统列表里选择天籁之声，允许后可查找通知栏里的消息。',
          '继续授权',
          icon: app,
          cancel: '暂不允许',
          detail: sms
              ? '系统授予的是短信读取权限。只在你搜索时查最近 7 天内最新 50 条收件箱短信，不发送短信。部分设备可能限制授权。\n\n结果仅在本机显示，放入对话前由你核对。可在系统设置中撤回。'
              : '系统授权后可提供通知内容。仅在你查找时读取当前通知，不保存通知历史。可在系统设置中撤回。',
        ) ||
        !mounted) {
      return;
    }
    if (!sms) {
      awaitingNotifications = true;
      await phoneChannel.invokeMethod<void>('notificationSettings');
      return;
    }
    final yes = await phoneChannel.invokeMethod<bool>('allowSms');
    if (!mounted) return;
    await refresh();
    if (!mounted) return;
    if (yes == true && access['sms'] == true) {
      setState(() => startSearch(app));
    } else {
      setState(() => notice = '未获得短信权限。可在管理中检查系统设置，也可手动输入。');
    }
  }

  Future<void> toggleCalendar() async {
    if (calendar == true) {
      calendarOpen = true;
      final action = await appSheet<String>(
        context,
        title: '日历已连接',
        source: AppSource.calendar,
        onOpen: (ctx) => dialog = ctx,
        children: [
          if (events.isEmpty) const Text('今天暂无日程'),
          if (events.length > 50) const Text('今天的日程较多，仅显示前 50 项。'),
          for (final entry in events.take(50)) CalendarLine(entry),
          const SizedBox(height: 18),
          const Text('只在本机显示今天的标题和时间，不会修改日程。停止显示后，仍可在系统设置撤回读取权限。'),
          TextButton(
            onPressed: () => Navigator.pop(context, 'off'),
            child: const Text('停止显示今日日历'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'settings'),
            child: const Text('管理系统权限'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('返回'),
          ),
        ],
      );
      calendarOpen = false;
      dialog = null;
      if (!mounted || action == null) return;
      if (action == 'settings') {
        await phoneChannel.invokeMethod<void>('appSettings');
        return;
      }
      await setAgendaEnabled(false);
      if (mounted) {
        setState(() {
          events = [];
          calendar = false;
        });
      }
    } else {
      if (!await confirm(
            '显示今日日历？',
            '系统会授予日历读取权限。陪伴首页、简报和连接应用只显示今天的日程标题与时间，留在本机，不交给模型。可随时停止显示，在系统设置中撤回权限。',
            '继续授权',
            icon: AppSource.calendar,
          ) ||
          !mounted) {
        return;
      }
      if (!await setAgendaEnabled(true) && mounted) {
        setState(() => notice = '未获得日历权限，仍可使用待办。');
      }
    }
    if (mounted) await refresh();
  }

  Future<void> manage() async {
    final repo = widget.repository;
    final action = await appSheet<AppSource>(
      context,
      title: '管理连接',
      onOpen: (ctx) => dialog = ctx,
      children: [
        for (final app in [AppSource.sms, AppSource.notices])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(app.label),
            subtitle: Text(
              app == AppSource.sms ? '近 7 天最新 50 条收件箱短信' : '仅当前通知，不保存历史',
            ),
            trailing: Icon(
              Icons.open_in_new_rounded,
              semanticLabel: access[app.name] == true ? '撤回权限' : '系统设置',
            ),
            onTap: () => Navigator.pop(context, app),
          ),
        if (repo != null)
          for (final app in [
            AppSource.calendar,
            AppSource.health,
            AppSource.other,
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(app.label),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(context, app),
            ),
        const SizedBox(height: 12),
        const Text('点短信或当前通知可在系统设置中撤回权限。联系人和文件每次单独选择。已发到对话里的内容会保留。'),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('返回'),
        ),
      ],
    );
    dialog = null;
    if (!mounted || action == null) return;
    if (action == AppSource.sms ||
        action == AppSource.notices ||
        (action == AppSource.calendar && calendar != true)) {
      await phoneChannel.invokeMethod<void>(
        action == AppSource.notices ? 'notificationSettings' : 'appSettings',
      );
    } else {
      await openSource(action);
    }
  }

  Future<void> openSource(AppSource app) async {
    switch (app) {
      case AppSource.sms:
      case AppSource.notices:
        await connect(app);
      case AppSource.contact:
        await chooseContact();
      case AppSource.file:
        await chooseText();
      case AppSource.calendar:
        await toggleCalendar();
      case AppSource.health:
      case AppSource.feishu:
      case AppSource.other:
        final repo = widget.repository!;
        if (app == AppSource.feishu && accounts != null && !hasFeishu) {
          await connectFeishu(context, repo.connectors);
        } else {
          await Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => app == AppSource.health
                  ? LifeSourcesScreen(repository: repo)
                  : ConnectorManageScreen(repository: repo),
            ),
          );
        }
        // Returning from a service must not block the next row on a phone permission check.
        if (mounted) unawaited(loadServices(refreshId));
    }
  }

  Future<void> chooseText() async {
    final bytes = await phoneChannel.invokeMethod<Uint8List>('pickText');
    if (!mounted || bytes == null) return;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        return;
      }
    }
    final String text;
    try {
      text = decodeDocument(bytes);
    } on FormatException catch (e) {
      setState(() => notice = e.message);
      return;
    }
    final epoch = generation;
    final excerpt = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => TextExcerpt(text)),
    );
    if (!mounted || epoch != generation || excerpt == null) return;
    if (RegExp(
      r'验证码|密码|口令|password|sk-[a-z0-9_-]{16,}|private key',
      caseSensitive: false,
    ).hasMatch(excerpt)) {
      setState(() => notice = '选段可能含有密码或密钥，请避开敏感内容。');
      return;
    }
    await quote(AppSource.file, excerpt, detail: '请核对有无隐私信息。原文件不会保存到手札。');
  }

  Future<void> chooseContact() async {
    final row = await phoneChannel.invokeMapMethod<String, String>('contact');
    if (!mounted || row == null) return;
    final name = row['name']?.trim() ?? '';
    if (name.isEmpty || RegExp(r'\d{4,}').hasMatch(name)) {
      setState(() => notice = '没有可引用的联系人姓名。');
      return;
    }
    await quote(AppSource.contact, name, detail: '只引用姓名，不带号码。');
  }

  Future<void> quote(
    AppSource app,
    String text, {
    int? time,
    String detail = '',
  }) async {
    final epoch = generation;
    final label = app.label;
    final excerpt = time == null ? text : '${_displayTime(time)}  $text';
    final yes = await confirm(
      app == AppSource.contact ? '把姓名放进对话？' : '核对$label摘录',
      excerpt,
      '放入草稿',
      detail:
          '${detail.isEmpty ? '' : '$detail\n'}只放入输入框，可编辑或删除。发送后会保存到会话，可能交给在线模型处理，并按设置同步。撤回权限不会删除已发送内容。',
      icon: app,
    );
    if (!mounted || !yes || epoch != generation) return;
    if (app == AppSource.sms || app == AppSource.notices) {
      setState(() => results = []);
      final check = await phoneChannel.invokeMapMethod<String, bool>('status');
      if (!mounted || epoch != generation) return;
      if (check?[app.name] != true) {
        setState(() {
          access = check ?? {};
          query.clear();
          notice = '权限已变更，请重新搜索。';
        });
        return;
      }
      if (app == AppSource.notices) {
        // The notification may have been replaced or dismissed while the
        // preview was open. Never substitute another match or a newer version.
        final current = await phoneChannel.invokeListMethod<Object?>(
          app.name,
          query.text.trim(),
        );
        if (!mounted || epoch != generation) return;
        if (current?.any(
              (hit) => hit is Map && hit['time'] == time && hit['text'] == text,
            ) !=
            true) {
          setState(() => notice = '这条通知已变化或不再可见，请重新搜索。');
          return;
        }
      }
    }
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, '【$label摘录】$excerpt');
    }
  }

  Future<void> search() async {
    final term = query.text.trim();
    if (term.length < 2 || term.length > 50) {
      setState(() => notice = '请输入 2 至 50 个字。');
      return;
    }
    FocusScope.of(context).unfocus();
    final epoch = ++generation;
    final hits = await phoneChannel.invokeListMethod<Object?>(source, term);
    if (!mounted || epoch != generation) return;
    final items = <({int time, String text})>[];
    for (final hit in hits ?? const []) {
      if (hit is! Map || hit['text'] is! String || hit['time'] is! int) {
        continue;
      }
      items.add((time: hit['time'] as int, text: hit['text'] as String));
    }
    setState(() {
      results = items;
      if (items.isEmpty) notice = '在可查范围内没有找到可引用的内容。';
    });
  }

  bool get hasFeishu =>
      accounts?.any(
        (a) =>
            a.kind == ConnectorKind.feishu &&
            a.status != ConnectorStatus.revoked,
      ) ??
      false;

  Widget catalog(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = context.tianlai;
    final connected = <Widget>[];
    final more = <Widget>[];
    void add(
      AppSource app,
      String sub,
      String action, {
      bool active = false,
      List<CalendarEntry> preview = const [],
    }) {
      if (!('${app.label} $sub').toLowerCase().contains(
        filter.text.trim().toLowerCase(),
      )) {
        return;
      }
      (active ? connected : more).add(
        AppRow(
          app,
          sub,
          action,
          busy ? null : () => run(() => openSource(app)),
          events: preview,
        ),
      );
    }

    if (!picker) {
      add(
        AppSource.calendar,
        calendar == true ? '' : '查看今天的安排',
        calendar == true
            ? events.length > 50
                  ? '前 50 项'
                  : '今天 ${events.length} 项'
            : calendar == false
            ? '连接'
            : '检查',
        active: calendar == true,
        preview: events,
      );
    }
    for (final app in [AppSource.sms, AppSource.notices]) {
      final on = access[app.name];
      add(
        app,
        app == AppSource.sms ? '查找取件、出行和预约信息' : '查找通知栏里的消息',
        on == true
            ? '查找'
            : on == false
            ? '连接'
            : '检查',
        active: on == true,
      );
    }
    add(AppSource.contact, '选一位联系人，只带入姓名', '选人');
    add(AppSource.file, '从文档里摘一段话', '选文件');
    if (!picker) {
      final granted = health?.isNotEmpty == true;
      add(
        AppSource.health,
        granted ? '已允许读取 ${health!.length} 项指标' : '查看步数、体重和血压',
        granted
            ? '管理'
            : health == null
            ? '查看'
            : '连接',
        active: granted,
      );
      final linked =
          accounts?.any(
            (a) =>
                a.kind == ConnectorKind.feishu &&
                a.status == ConnectorStatus.active,
          ) ==
          true;
      add(
        AppSource.feishu,
        hasFeishu && !linked ? '已暂停 · 查看或恢复授权' : '查工作文档和会话',
        hasFeishu
            ? '管理'
            : accounts == null
            ? '查看'
            : '连接',
        active: linked,
      );
      final count =
          accounts
              ?.where(
                (a) =>
                    a.kind != ConnectorKind.feishu &&
                    a.status == ConnectorStatus.active,
              )
              .length ??
          0;
      add(
        AppSource.other,
        accountError
            ? '暂时无法读取，点此重试'
            : count > 0
            ? '已启用 $count 个工作来源'
            : 'GitHub Issues、Microsoft To Do',
        count > 0 ? '管理' : '查看',
        active: count > 0,
      );
    }
    final showConnected = connected.isNotEmpty;
    return SingleChildScrollView(
      key: const PageStorageKey('connection-list'),
      padding: const EdgeInsets.fromLTRB(15, 0, 15, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (filtering)
            TextField(
              autofocus: true,
              controller: filter,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '搜索应用或用途',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          if (notice != null) ...feedback(context),
          Padding(
            padding: const EdgeInsets.only(left: 7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    showConnected
                        ? '已连接'
                        : picker
                        ? '手机资料'
                        : '可用应用',
                    style: t.bodyMedium?.copyWith(color: c.muted),
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : () => run(manage),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('管理'),
                      Icon(Icons.chevron_right_rounded, size: 17),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showConnected) AppGroup(connected),
          if (more.isNotEmpty && showConnected)
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 18, 8, 9),
              child: Text(
                picker ? '更多资料' : '更多应用',
                style: t.bodyMedium?.copyWith(color: c.muted),
              ),
            ),
          if (more.isNotEmpty) AppGroup(more),
          if (!showConnected && more.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('没有找到匹配的应用，换个词试试。'),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              const SizedBox(width: 6),
              Icon(Icons.verified_user_outlined, color: c.muted, size: 16),
              const SizedBox(width: 6),
              Expanded(child: Text('点「管理」查看读取范围或断开连接', style: t.bodySmall)),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> feedback(BuildContext context) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Semantics(
        liveRegion: true,
        child: Text(notice!, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ),
    if (notice!.contains('未获得') || notice!.contains('权限受限'))
      Wrap(
        children: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, ''),
            child: const Text('手动输入'),
          ),
          TextButton(
            onPressed: busy ? null : () => run(manage),
            child: const Text('检查设置'),
          ),
        ],
      ),
  ];

  Widget searchView(BuildContext context) {
    final sms = lookup == AppSource.sms;
    final enabled = access[source] == true;
    final t = Theme.of(context).textTheme;
    return ListView(
      key: const ValueKey('source-search'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        if (enabled) ...[
          TextField(
            controller: query,
            enabled: !busy,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: '输入关键词',
              filled: true,
              fillColor: context.tianlai.surfaceRaised,
              border: InputBorder.none,
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(color: context.tianlai.accent),
              ),
              prefixIcon: IconButton(
                tooltip: '本机搜索',
                onPressed: busy ? null : () => run(search, showProgress: true),
                icon: const Icon(Icons.search_rounded),
              ),
              suffixIcon: query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清除',
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              query.clear();
                              results = [];
                              notice = null;
                            }),
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
            onSubmitted: (_) => run(search, showProgress: true),
            onChanged: (_) => setState(() {
              results = [];
              notice = null;
            }),
          ),
          const SizedBox(height: 24),
          if (results.isEmpty && notice == null && !searching) ...[
            Text('想查什么？', style: t.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                for (final word
                    in sms ? ['取件', '预约', '行程'] : ['快递', '会议', '提醒'])
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: context.tianlai.surfaceRaised,
                    ),
                    onPressed: busy
                        ? null
                        : () {
                            query.text = word;
                            run(search, showProgress: true);
                          },
                    child: Text(word),
                  ),
              ],
            ),
          ],
          if (searching) const LinearProgressIndicator(),
          if (results.isNotEmpty) ...[
            Text('找到 ${results.length} 条结果', style: t.titleLarge),
            const SizedBox(height: 12),
            AppGroup([
              for (final item in results)
                ListTile(
                  title: Text(item.text),
                  subtitle: Text(_displayTime(item.time)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: busy
                      ? null
                      : () => run(
                          () => quote(lookup!, item.text, time: item.time),
                          keepResults: true,
                        ),
                ),
            ]),
          ],
        ],
        if (notice != null) ...feedback(context),
        if (!enabled)
          TextButton(
            onPressed: busy ? null : () => run(() => connect(lookup!)),
            child: const Text('重新连接'),
          ),
        const SizedBox(height: 24),
        const TianlaiRule(),
        const SizedBox(height: 16),
        Text(
          sms ? '只在你查找时读取近 7 天最新 50 条收件箱短信。' : '仅查通知栏里仍可见的内容，无法获取完整聊天记录。',
          style: t.bodyMedium,
        ),
        Text('最多显示 5 条，过滤疑似验证码。引用前请再次核对。', style: t.bodySmall),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: busy
                ? null
                : () => run(
                    () => phoneChannel.invokeMethod<void>(
                      sms ? 'appSettings' : 'notificationSettings',
                    ),
                  ),
            child: Text(enabled ? '在系统设置中撤回权限' : '查看应用权限'),
          ),
        ),
      ],
    );
  }

  void leave() {
    generation++;
    setState(() {
      if (lookup != null) {
        lookup = null;
        results = [];
        query.clear();
        notice = null;
      } else {
        filtering = false;
        filter.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final nested = lookup != null || filtering;
    return PopScope(
      canPop: !nested,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && nested) leave();
      },
      child: TianlaiSpaceScaffold(
        space: TianlaiVisualSpace.tool,
        appBar: AppBar(
          centerTitle: true,
          leading: nested ? BackButton(onPressed: leave) : null,
          title: Text(
            lookup != null
                ? '查找${lookup!.label}'
                : picker
                ? '引用手机资料'
                : '连接应用',
            style: Theme.of(context).textTheme.titleLarge,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 22
              ? 100
              : 56,
          actions: lookup == null
              ? [
                  IconButton(
                    tooltip: filtering ? '关闭搜索' : '搜索应用',
                    onPressed: busy
                        ? null
                        : () {
                            if (filtering) {
                              leave();
                            } else {
                              setState(() => filtering = true);
                            }
                          },
                    icon: Icon(
                      filtering ? Icons.close_rounded : Icons.search_rounded,
                    ),
                  ),
                ]
              : null,
        ),
        body: SafeArea(
          top: false,
          child: Builder(
            builder: (ctx) => lookup == null ? catalog(ctx) : searchView(ctx),
          ),
        ),
      ),
    );
  }
}
