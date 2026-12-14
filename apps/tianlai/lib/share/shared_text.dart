import 'package:flutter/material.dart';

import '../agent/text_excerpt.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';

/// Route registrations hold no shared content. Only the frontmost composer
/// for this local repository may accept an explicitly confirmed excerpt.
class ShareDraftTargets {
  static final _targets = Expando<ShareDraftTargets>();
  static ShareDraftTargets of(RecordRepository repo) =>
      _targets[repo] ??= ShareDraftTargets();
  final _receivers = <bool Function(String)>[];
  VoidCallback register(bool Function(String) receiver) {
    _receivers.add(receiver);
    return () => _receivers.remove(receiver);
  }

  bool append(String text) => appendExcerpt('【系统分享摘录】$text');

  bool appendExcerpt(String excerpt) =>
      _receivers.isNotEmpty && _receivers.last(excerpt);
}

String? sharedTextProblem(String text) {
  if (text.trim().isEmpty) return '请保留要使用的文字。';
  if (text.trim().length > 500) return '请截取 500 字以内的内容。';
  if (RegExp(r'[0-9０-９]{6,}').hasMatch(text) ||
      RegExp(
        r'验证码|驗證碼|动态码|校验码|密码|口令|安全码|password|passcode|privatekey|otp|sk[a-z0-9]{16,}|githubpat[a-z0-9]{12,}',
        caseSensitive: false,
      ).hasMatch(text.replaceAll(RegExp(r'[\s_.\-\u200b-\u200f]'), ''))) {
    return '可能含验证码、密钥或长号码，请删除敏感内容。';
  }
  return null;
}

class SharedTextReview extends StatefulWidget {
  const SharedTextReview(this.text, {super.key, required this.onAppend});
  final String text;
  final bool Function(String) onAppend;
  @override
  State<SharedTextReview> createState() => _SharedTextReviewState();
}

enum ShareChoice { note, task, chat }

typedef ShareSelection = ({ShareChoice choice, String text});

class _SharedTextReviewState extends State<SharedTextReview>
    with WidgetsBindingObserver {
  late final editor = TextEditingController(text: widget.text);
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    editor.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      editor.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      });
    }
  }

  Future<void> select() async {
    final selected = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => TextExcerpt(editor.text)),
    );
    if (mounted && selected != null) {
      setState(() {
        editor.text = selected;
        error = null;
      });
    }
  }

  void choose(ShareChoice choice) {
    final value = editor.text.trim();
    if (sharedTextProblem(value) != null) return;
    if (choice == ShareChoice.chat && !widget.onAppend(value)) {
      setState(() => error = '对话正在处理，请稍后再试。');
      return;
    }
    Navigator.pop<ShareSelection>(context, (choice: choice, text: value));
  }

  @override
  Widget build(BuildContext context) {
    final problem = sharedTextProblem(editor.text);
    final length = editor.text.trim().length;
    return TianlaiSpaceScaffold(
      space: TianlaiVisualSpace.tool,
      appBar: AppBar(title: const Text('系统分享')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '核对文字',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: editor.text.isEmpty ? null : select,
                  child: const Text('截取选段'),
                ),
              ],
            ),
            TextField(
              controller: editor,
              minLines: 4,
              maxLines: 9,
              enableSuggestions: false,
              autocorrect: false,
              enableIMEPersonalizedLearning: false,
              onChanged: (_) => setState(() => error = null),
              decoration: InputDecoration(
                counterText: '$length / 500',
                hintText: '选择要保留的文字',
              ),
            ),
            if (problem != null || error != null)
              Text(
                problem ?? error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            const Text('请核对来源和隐私信息。追加到对话后仍可编辑，发送后可能交给在线模型处理。'),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: problem == null
                  ? () => choose(ShareChoice.task)
                  : null,
              icon: const Icon(Icons.add_task_rounded),
              label: const Text('核对并建待办'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: problem == null
                  ? () => choose(ShareChoice.chat)
                  : null,
              child: const Text('追加到对话草稿'),
            ),
            TextButton(
              onPressed: problem == null
                  ? () => choose(ShareChoice.note)
                  : null,
              child: const Text('保存为手札草稿'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }
}
