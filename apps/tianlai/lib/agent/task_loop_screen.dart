import 'package:flutter/material.dart';

import '../records/record.dart';
import '../records/record_detail.dart';
import '../records/record_editor.dart';
import 'agent_runtime.dart';
import 'task_loop.dart';
import 'task_loop_journal.dart';

enum LoopExit { progress, select, revise }

class TaskLoopScreen extends StatefulWidget {
  const TaskLoopScreen({super.key, required this.session, required this.title});
  final TaskLoop session;
  final String title;

  @override
  State<TaskLoopScreen> createState() => _TaskLoopScreenState();
}

class _TaskLoopScreenState extends State<TaskLoopScreen>
    with WidgetsBindingObserver {
  late final _goal = TextEditingController(
    text: session.originalGoal ?? widget.title,
  );
  final _answer = TextEditingController();
  TaskLoop get session => widget.session;
  TaskLoopResult? _result;
  List<JournalReference> _references = const [];
  String _context = '';
  String? _error;
  bool _busy = false;
  int _done = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    session.runtime.repository.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.runtime.repository.removeListener(_changed);
    session.cancel();
    _goal.dispose();
    _answer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _stop();
    }
  }

  void _changed() {
    // The session revalidates while running. Once it returns, protect the
    // result even while the local source labels are still being loaded.
    if (_result != null) _stop('资料有变化，请返回重新核对。');
  }

  void _stop([String message = '已停止。已完成的步骤会保留在本机。']) {
    session.cancel();
    if (!mounted) return;
    _answer.clear();
    _goal.clear();
    setState(() {
      _busy = false;
      _error = message;
      _context = '';
      _result = null;
      _references = const [];
    });
  }

  Future<void> _start() async {
    if (_busy || _error != null) return;
    final ask = _result?.stop == LoopStop.question;
    final approving = _result?.stop == LoopStop.revision;
    final value = (ask ? _answer : _goal).text.trim();
    if (value.isEmpty) return;
    FocusScope.of(context).unfocus();
    if (!approving) {
      _context = ask ? '$_context\n上次问题：${_result!.text}\n本人补充：$value' : value;
    }
    _answer.clear();
    setState(() {
      _busy = true;
      _result = null;
      _references = const [];
    });
    try {
      final result = await session.run(
        _context,
        approveRevision: approving,
        onProgress: (done, total) {
          if (mounted && _busy) setState(() => _done = done);
        },
      );
      if (!mounted || !_busy) return;
      _result = result;
      final references = await TaskLoopJournal.references(session, result);
      if (mounted && _busy) {
        setState(() {
          _references = references;
          _busy = false;
        });
      }
    } catch (error) {
      if (!mounted || !_busy) return;
      _stop(
        error is RecordConflict ? error.message : '这次没能完成判断。可以回到对话查看进度或在本机继续。',
      );
    }
  }

  bool _openingJournal = false;

  Future<void> _writeJournal(TaskLoopResult result) async {
    if (_openingJournal) return;
    setState(() => _openingJournal = true);
    bool current() =>
        mounted &&
        _result == result &&
        ModalRoute.of(context)?.isCurrent == true;
    final repository = session.runtime.repository;
    final journal = TaskLoopJournal(
      session,
      result,
      _goal.text.trim(),
      question: _context,
    );
    try {
      var receipt = await journal.preview();
      if (!mounted || !current()) return;
      if (receipt.entryId == null && receipt.draft == null) {
        final approved = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const Text('写成手札草稿？'),
            content: Text(
              '《${journal.draftTitle}》\n\n把完整问题、${_context == journal.title ? '' : '补充问答、'}核对结果和 ${result.citations.length} 段原文保存在本机。你可以继续修改，默认不供 AI 参考。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('保存草稿并编辑'),
              ),
            ],
          ),
        );
        if (approved != true || !current()) return;
        receipt = await journal.confirm(isCurrent: current);
        if (!mounted || !current()) return;
      }
      if (!mounted) return;
      if (receipt.entryId case final id?) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => RecordDetail(repository: repository, entryId: id),
          ),
        );
      } else {
        final saved = await openRecordEditor(
          context,
          repository,
          recoveredDraft: receipt.draft!,
        );
        if (saved != null && mounted) Navigator.pop(context, LoopExit.progress);
      }
    } on RecordConflict catch (error) {
      if (mounted && _result != null) _stop(error.message);
    } catch (_) {
      if (mounted && _result != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('没能打开手札，请稍后再试。')));
      }
    } finally {
      if (mounted) setState(() => _openingJournal = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    final service = AgentRuntime.describeProvider(session.provider);
    final destination = service.customDestination ?? service.name;
    final result = _result;
    final ask = result?.stop == LoopStop.question;
    final changing = result?.stop == LoopStop.revision;
    final extra = session.proposingExtra;
    final initial = _error == null && !_busy && result == null;
    final completed = _done == session.labels.length;
    return PopScope<LoopExit>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) session.cancel();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('边查边判断')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
            children: [
              if (initial) ...[
                Text('这次想弄清什么？', style: style.headlineSmall),
                TextField(
                  controller: _goal,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: (session.originalGoal?.length ?? 0) > 500
                      ? session.originalGoal!.length
                      : 500,
                  decoration: const InputDecoration(hintText: '写下希望得到的结果'),
                  onChanged: (_) => setState(() {}),
                ),
                Text('按计划查找', style: style.titleMedium),
                const SizedBox(height: 8),
                for (final (index, label) in session.labels.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text('${index + 1}  $label'),
                  ),
                if (!session.alreadyRead) ...[
                  const SizedBox(height: 8),
                  const Text('可以按需要调整查找顺序。换查其他资料、日期或取消步骤前，会先问你。'),
                ],
                const Divider(height: 32),
                Text('本次使用 $destination', style: style.titleMedium),
                const SizedBox(height: 8),
                Text(
                  '会发送目标、步骤类型与日期范围、进度和本次问答。每步最多 3 条资料，每条最多 320 字，可能含手札、记录日期或生活指标。会用这些资料核对回答，检查有无遗漏或矛盾。',
                ),
                const SizedBox(height: 8),
                Text('最多在线判断 ${session.callsLeft} 次，可能计费。可随时停止，已经发出的内容无法撤回。'),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _goal.text.trim().isEmpty ? null : _start,
                  child: const Text('同意并开始'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回，暂不使用在线判断'),
                ),
              ] else if (_busy) ...[
                LinearProgressIndicator(semanticsLabel: '正在查找'),
                const SizedBox(height: 22),
                Text(
                  '已查 $_done / ${session.labels.length} 步',
                  style: style.titleLarge,
                ),
                Text(completed ? '正在核对回答和原文。' : '正在核对资料，看看还缺什么。'),
                TextButton(onPressed: () => _stop(), child: const Text('停止')),
              ] else if (result != null) ...[
                Text(switch (result.stop) {
                  LoopStop.revision => extra ? '还需要补查' : '换个方式继续查',
                  LoopStop.question => '还想确认一下',
                  LoopStop.answered => '根据查到的资料',
                  LoopStop.selection => '请选一篇手札',
                  _ => '还有些信息没查清',
                }, style: style.headlineSmall),
                const SizedBox(height: 16),
                SelectableText(result.text, style: style.bodyLarge),
                if (session.changes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final change in session.changes)
                    Text(change, style: style.bodySmall),
                ],
                if (changing) ...[
                  const Divider(height: 30),
                  Text(
                    extra
                        ? '已查完 $_done 步，原结果会保留'
                        : _done == 0
                        ? '原计划'
                        : '前 $_done 步保留，原本接着查',
                    style: style.titleMedium,
                  ),
                  for (final (index, label)
                      in session.labels.skip(_done).indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text('${index + 1 + _done}  $label'),
                    ),
                  const SizedBox(height: 18),
                  Text('建议接下来查', style: style.titleMedium),
                  for (final (index, label) in session.proposed.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '${index + 1 + _done}  $label',
                        style: style.bodyLarge,
                      ),
                    ),
                  const SizedBox(height: 18),
                  Text(
                    extra
                        ? '同意后会单独保存这次补查，把新增资料片段发给 $destination。还可在线判断 ${session.callsLeft} 次。'
                        : '同意后会保存新计划，后续资料按本次范围发给 $destination。还可在线判断 ${session.callsLeft} 次。',
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _start,
                    child: Text(extra ? '同意并补查' : '同意调整并继续'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(extra ? '暂不补查，返回' : '保留原计划，返回'),
                  ),
                ],
                if (_references.isNotEmpty) ...[
                  const Divider(height: 28),
                  Text('参考原文', style: style.titleMedium),
                ],
                for (final source in _references) ...[
                  const SizedBox(height: 14),
                  Text(source.label, style: style.labelLarge),
                  const SizedBox(height: 4),
                  SelectableText(source.quote),
                ],
                const SizedBox(height: 18),
                if (result.stop == LoopStop.answered &&
                    result.citations.isNotEmpty)
                  FilledButton.icon(
                    icon: const Icon(Icons.edit_note_rounded),
                    onPressed: _openingJournal
                        ? null
                        : () => _writeJournal(result),
                    label: const Text('写成手札'),
                  ),
                if (ask) ...[
                  TextField(
                    controller: _answer,
                    maxLines: 4,
                    minLines: 1,
                    maxLength: 500,
                    decoration: const InputDecoration(hintText: '补充一点信息'),
                    onChanged: (_) => setState(() {}),
                  ),
                  Text(
                    '继续会将本次问答和资料片段发给 $destination，还可判断 ${session.callsLeft} 次。',
                  ),
                  FilledButton(
                    onPressed: _answer.text.trim().isEmpty ? null : _start,
                    child: const Text('补充后继续'),
                  ),
                ],
                if (result.stop == LoopStop.selection)
                  FilledButton(
                    onPressed: () => Navigator.pop(context, LoopExit.select),
                    child: const Text('选择手札'),
                  ),
                if (!changing &&
                    !completed &&
                    result.stop != LoopStop.selection)
                  TextButton(
                    onPressed: () => Navigator.pop(context, LoopExit.revise),
                    child: const Text('调整计划'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(context, LoopExit.progress),
                  child: Text(completed ? '查看整理结果' : '查看进度'),
                ),
              ] else ...[
                Text(_error!),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
