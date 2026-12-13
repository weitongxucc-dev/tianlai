import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';
import '../ui/tool_intro.dart';
import '../ui/tool_choices.dart';
import '../ui/dialog_actions.dart';
import 'text_excerpt.dart';

const phoneChannel = MethodChannel('app.yanzhen.tianlai/phone_sources');

/// Only user-confirmed excerpts leave this screen. No background indexing.
class PhoneSourcesScreen extends StatefulWidget {
  const PhoneSourcesScreen({super.key, this.select = false});
  final bool select;

  @override
  State<PhoneSourcesScreen> createState() => _PhoneSourcesState();
}

class _PhoneSourcesState extends State<PhoneSourcesScreen>
    with WidgetsBindingObserver {
  final query = TextEditingController();
  Map<String, bool> access = {};
  String source = 'sms';
  List<String> results = [];
  String? notice;
  bool busy = false;
  bool searching = false;
  int generation = 0;
  BuildContext? dialog;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      generation++;
      final openDialog = dialog;
      if (openDialog != null &&
          openDialog.mounted &&
          ModalRoute.of(openDialog)?.isCurrent == true) {
        Navigator.pop(openDialog, false);
      }
      setState(() {
        results = [];
        notice = null;
      });
    } else if (state == AppLifecycleState.resumed) {
      refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    query.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final current = await phoneChannel.invokeMapMethod<String, bool>(
        'status',
      );
      if (mounted) setState(() => access = current ?? {});
    } on PlatformException {
      if (mounted) {
        setState(() {
          access = {};
          notice = '无法检查系统权限，请稍后重试。';
        });
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          access = {};
          notice = '此设备不支持手机资料。';
        });
      }
    }
  }

  Future<void> run(
    Future<void> Function() action, {
    bool showProgress = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      searching = showProgress;
      results = [];
      notice = null;
    });
    try {
      await action();
    } on PlatformException catch (e) {
      if (mounted) {
        setState(
          () => notice = switch (e.code) {
            'denied' => '权限受限，请检查系统设置。',
            'tooLarge' => '文件超过 64 KB，请先截取需要的段落。',
            'fileRead' || 'invalid' => '无法读取所选内容，请重新选择。',
            _ => '来源暂不可用，请稍后重试。',
          },
        );
      }
      await refresh();
    } on MissingPluginException {
      if (mounted) setState(() => notice = '此设备不支持手机资料。');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          searching = false;
        });
      }
    }
  }

  Future<bool> confirm(String title, String body, String label) async {
    final epoch = generation;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        dialog = ctx;
        return ToolConfirmation(
          title: title,
          body: Text(body),
          confirm: label,
          icon: label == '继续'
              ? Icons.phonelink_lock_rounded
              : Icons.format_quote_rounded,
        );
      },
    );
    dialog = null;
    return confirmed == true && epoch == generation;
  }

  Future<void> authorize() async {
    final sms = source == 'sms';
    if (!await confirm(
          sms ? '允许读取短信？' : '允许访问通知？',
          sms
              ? '系统授权范围是短信。天籁之声只在你搜索时查最近 7 天内最新 50 条收件箱短信，不发短信。部分系统或安装方式不允许授权。'
              : '系统授权后可向应用提供通知内容。天籁之声不保存通知历史，只在搜索时查当前通知。请在系统列表中选择天籁之声。',
          '继续',
        ) ||
        !mounted) {
      return;
    }
    if (sms) {
      final allowed = await phoneChannel.invokeMethod<bool>('allowSms');
      if (mounted && allowed != true) {
        setState(() => notice = '未获得短信权限。可检查应用权限，也可直接在对话中输入需要的内容。');
      }
      await refresh();
    } else {
      await phoneChannel.invokeMethod<void>('notificationSettings');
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
    await quote('文件', excerpt, detail: '请核对有无隐私信息。原文件不会保存到手札。');
  }

  Future<void> chooseContact() async {
    final row = await phoneChannel.invokeMapMethod<String, String>('contact');
    if (!mounted || row == null) return;
    final name = row['name']?.trim() ?? '';
    if (name.isEmpty || RegExp(r'\d{4,}').hasMatch(name)) {
      setState(() => notice = '没有可引用的联系人姓名。');
      return;
    }
    await quote('联系人', name, detail: '只引用姓名，不带号码。');
  }

  Future<void> quote(String label, String text, {String detail = ''}) async {
    final epoch = generation;
    final yes = await confirm(
      '引用$label？',
      '$text\n$detail\n只放入输入框，可编辑或删除。发送后会保存到会话，可能交给在线模型处理，并按设置同步。撤回权限不会删除已发送内容。',
      '放入输入框',
    );
    if (!mounted || !yes || epoch != generation) return;
    if (label == '短信' || label == '当前通知') {
      await refresh();
      if (!mounted || access[source] != true || epoch != generation) {
        if (mounted) {
          setState(() {
            results = [];
            notice = '权限已变更，请重新搜索。';
          });
        }
        return;
      }
    }
    Navigator.pop(context, '【$label摘录】$text');
  }

  Future<void> search() async {
    final term = query.text.trim();
    if (term.length < 2 || term.length > 50) {
      setState(() => notice = '请输入 2 至 50 个字。');
      return;
    }
    final epoch = ++generation;
    final hits = await phoneChannel.invokeListMethod<Object?>(source, term);
    if (!mounted || epoch != generation) return;
    final items = <String>[];
    for (final hit in hits ?? const []) {
      if (hit is! Map || hit['text'] is! String || hit['time'] is! int) {
        continue;
      }
      final time = DateTime.fromMillisecondsSinceEpoch(hit['time'] as int);
      items.add('${time.toString().substring(0, 16)}  ${hit["text"]}');
    }
    setState(() {
      results = items;
      if (items.isEmpty) notice = '在可查范围内没有找到可引用的内容。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final sms = source == 'sms';
    final enabled = access[source] == true;
    final text = Theme.of(context).textTheme;
    String status(String key) => switch (access[key]) {
      true => '已允许',
      false => '未允许',
      null => '状态未知',
    };
    final title = sms ? '短信' : '当前通知';
    return TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.tool,
      appBar: tianlaiDetailBar(context, widget.select ? '引用手机资料' : '手机资料'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            ToolIntro(
              '每次由你选择',
              widget.select ? '先在本机预览，确认后放入输入框。' : '在陪伴对话中点手机图标，选好内容再决定是否发送。',
              ToolDrawing.access,
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.contacts_outlined),
              title: const Text('联系人'),
              subtitle: const Text('只引用所选联系人的姓名，不带号码'),
              trailing: widget.select ? const Icon(Icons.chevron_right) : null,
              onTap: widget.select && !busy ? () => run(chooseContact) : null,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined),
              title: const Text('文本文件'),
              subtitle: const Text(
                '只摘录选中的文字 · TXT 或 Markdown\nUTF-8 · 最大 64 KB',
              ),
              trailing: widget.select ? const Icon(Icons.chevron_right) : null,
              onTap: widget.select && !busy ? () => run(chooseText) : null,
            ),
            if (notice != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(notice!),
              ),
            const SizedBox(height: 10),
            const TianlaiRule(),
            const SizedBox(height: 18),
            Text('搜索时才读取', style: text.titleLarge),
            ToolChoices(
              first: '短信',
              second: '当前通知',
              firstHint: status('sms'),
              secondHint: status('notices'),
              secondSelected: !sms,
              onSelect: busy
                  ? null
                  : (notifications) => setState(() {
                      generation++;
                      source = notifications ? 'notices' : 'sms';
                      results = [];
                      notice = null;
                      query.clear();
                    }),
            ),
            const SizedBox(height: 16),
            Text(
              sms
                  ? '仅查最近 7 天内最新的 50 条收件箱短信，设备可能限制授权。'
                  : '仅查通知栏里仍可见的内容，无法获取完整聊天记录。',
            ),
            const SizedBox(height: 8),
            Text('最多显示 5 条，过滤疑似验证码。引用前请再次核对。', style: text.bodyMedium),
            if (!enabled && access.containsKey(source))
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: FilledButton(
                    onPressed: busy ? null : () => run(authorize),
                    child: Text(sms ? '申请短信权限' : '设置通知使用权'),
                  ),
                ),
              ),
            if (enabled && widget.select) ...[
              const SizedBox(height: 18),
              TextField(
                controller: query,
                enabled: !busy,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: '搜索$title',
                  hintText: '输入关键词',
                  suffixIcon: IconButton(
                    tooltip: '本机搜索',
                    onPressed: busy
                        ? null
                        : () => run(search, showProgress: true),
                    icon: const Icon(Icons.search),
                  ),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => run(search, showProgress: true),
                onChanged: (_) => setState(() {
                  results = [];
                  notice = null;
                }),
              ),
            ],
            if (searching) const LinearProgressIndicator(),
            for (final text in results)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(text),
                trailing: const Icon(Icons.add_circle_outline),
                onTap: () => quote(title, text),
              ),
            if ((sms && access.containsKey(source)) || enabled)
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
        ),
      ),
    );
  }
}
