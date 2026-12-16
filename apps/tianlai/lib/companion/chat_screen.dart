import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../agent/agent_companion_controls.dart' show openAgentVoice;
import '../records/record.dart';
import '../records/record_repository.dart';
import '../ui/acoustic_icon.dart';
import '../ui/app_theme.dart';
import 'conversation.dart';

/// 本机检索。每次展示和朗读前都会复核摘录来源。
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.repository});
  final RecordRepository repository;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final conversation = Conversation(widget.repository);
  final input = TextEditingController();
  final inputFocus = FocusNode();
  final scroll = ScrollController();
  String? anchorId;
  bool busy = false;
  String? error;
  late Future<ConversationView> history;
  late final AppLifecycleListener _lifecycle;
  static const speech = MethodChannel('app.yanzhen.tianlai/local_speech');
  bool listening = false, readReplies = false;
  int _readRequest = 0;
  int _recordChanges = 0;
  ({int request, String id, String text})? _speaking;

  @override
  void initState() {
    super.initState();
    history = conversation.view(null);
    widget.repository.addListener(_recordsChanged);
    _lifecycle = AppLifecycleListener(onResume: _recordsChanged);
  }

  void _recordsChanged() {
    _recordChanges++;
    final speaking = _speaking;
    if (speaking != null) unawaited(_verifyReading(speaking));
    refresh();
  }

  Future<void> _verifyReading(
    ({int request, String id, String text}) speaking,
  ) async {
    String? current;
    try {
      current = await conversation.answerForSpeech(speaking.id);
    } catch (_) {
      // 来源无法核对时停止当前朗读。
    }
    if (mounted &&
        _speaking?.request == speaking.request &&
        current != speaking.text) {
      await _stopReading();
    }
  }

  Future<void> _stopReading() async {
    _readRequest++;
    _speaking = null;
    try {
      await speech.invokeMethod<void>('stop');
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> dictate() async {
    if (listening || busy) return;
    setState(() => listening = true);
    try {
      await _stopReading();
      if (!mounted) return;
      final value = await openAgentVoice(context);
      if (!mounted || value == null) return;
      if (value.isEmpty) {
        inputFocus.requestFocus();
      } else {
        input.value = TextEditingValue(
          text: input.text + value,
          selection: TextSelection.collapsed(
            offset: input.text.length + value.length,
          ),
        );
      }
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => listening = false);
    }
  }

  Future<void> read(String id) async {
    if (listening) return;
    final request = ++_readRequest;
    try {
      String? answer;
      int observedChanges;
      do {
        observedChanges = _recordChanges;
        answer = await conversation.answerForSpeech(id);
        if (!mounted || request != _readRequest || listening) return;
      } while (observedChanges != _recordChanges);
      if (answer == null) {
        refresh();
        return;
      }
      _speaking = (request: request, id: id, text: answer);
      await speech.invokeMethod<void>('read', answer);
    } catch (e) {
      if (mounted && request == _readRequest) {
        _speaking = null;
        showFailure(context, e);
      }
    }
  }

  void refresh({bool jumpToLatest = false}) {
    final next = conversation.view(anchorId);
    setState(() {
      history = next;
    });
    if (jumpToLatest) {
      unawaited(
        next.then<void>((_) {
          if (!mounted || history != next) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && history == next && scroll.hasClients) {
              scroll.jumpTo(scroll.position.maxScrollExtent);
            }
          });
        }, onError: (Object _) {}),
      );
    }
  }

  Future<void> choose() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListenableBuilder(
          listenable: widget.repository,
          builder: (context, _) => FutureBuilder<List<RecordEntry>>(
            future: widget.repository.list(),
            builder: (context, snapshot) => ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: const Text('全部已授权记录'),
                  onTap: () => Navigator.pop(sheetContext, ''),
                ),
                if (snapshot.connectionState != ConnectionState.done)
                  const Center(child: CircularProgressIndicator())
                else if (snapshot.hasError)
                  const ListTile(title: Text('暂时无法读取可选来源'))
                else
                  for (final entry in snapshot.requireData.where(
                    (entry) => entry.allowAi,
                  ))
                    ListTile(
                      title: Text(entry.displayTitle),
                      onTap: () => Navigator.pop(sheetContext, entry.id),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final next = selected.isEmpty ? null : selected;
    if (next == anchorId) return;
    anchorId = next;
    if (_speaking != null) {
      unawaited(_stopReading());
    } else {
      _readRequest++;
    }
    refresh(jumpToLatest: true);
  }

  Future<void> send({String? pendingId, String? pendingQuestion}) async {
    if (busy) return;
    final q = pendingQuestion ?? input.text.trim();
    if (q.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final id = pendingId ?? await conversation.enqueue(anchorId, q);
      if (!mounted) return;
      if (pendingId == null) input.clear();
      await conversation.replyLocally(id);
      if (mounted && readReplies) await read(id);
    } on RecordConflict catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refresh(jumpToLatest: true);
      }
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_recordsChanged);
    _lifecycle.dispose();
    unawaited(speech.invokeMethod<void>('stop').catchError((Object _) {}));
    inputFocus.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    appBar: AppBar(
      title: const Text('和记录助手聊聊'),
      actions: [
        IconButton(
          tooltip: readReplies ? '关闭离线朗读' : '开启离线朗读',
          onPressed: () async {
            setState(() => readReplies = !readReplies);
            if (!readReplies) await _stopReading();
          },
          icon: Icon(readReplies ? Icons.volume_up : Icons.volume_off),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(child: _threadView()),

          if (error != null) Text(error!),
          _composer(),
        ],
      ),
    ),
  );

  Widget _composer() {
    final tokens = context.tianlai;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: TianlaiGlassCard(
        borderRadius: TianlaiRadii.pill,
        padding: const EdgeInsets.all(8),
        color: tokens.surfaceInput,
        child: Row(
          children: [
            IconButton(
              tooltip: listening ? '正在听写' : '语音输入',
              onPressed: listening || busy ? null : dictate,
              icon: const AcousticIcon(AcousticGlyph.voice),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: input,
                focusNode: inputFocus,
                enabled: !busy,
                decoration: const InputDecoration(
                  hintText: '找一句说过的话',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onSubmitted: (_) => send(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: '发送',
              onPressed: busy ? null : send,
              style: IconButton.styleFrom(
                foregroundColor: tokens.onAccent,
                backgroundColor: tokens.accent,
                disabledForegroundColor: tokens.muted,
                disabledBackgroundColor: tokens.surfaceSunken,
                fixedSize: const Size.square(48),
                padding: EdgeInsets.zero,
                shape: const CircleBorder(),
              ),
              icon: const Icon(Icons.arrow_upward),
            ),
          ],
        ),
      ),
    );
  }

  Widget _threadView() => FutureBuilder<ConversationView>(
    future: history,
    builder: (context, snapshot) {
      // FutureBuilder 会暂留上一轮数据。重新核对期间不渲染旧摘录和标题。
      final ready = snapshot.connectionState == ConnectionState.done;
      final view = ready ? snapshot.data : null;
      return Column(
        children: [
          ListTile(
            title: Text(
              anchorId == null
                  ? '全部已授权记录'
                  : view?.title ?? (ready ? '这条来源当前不可用' : '正在核对来源'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: const Text('上下文 · 本机检索'),
            trailing: const Icon(Icons.expand_more),
            onTap: busy ? null : choose,
          ),
          Expanded(
            child: !ready
                ? const Center(child: CircularProgressIndicator())
                : snapshot.hasError
                ? LoadFailure(error: snapshot.error!, onRetry: refresh)
                : ListView(
                    controller: scroll,
                    padding: const EdgeInsets.all(16),
                    children: [for (final turn in view!.turns) _turn(turn)],
                  ),
          ),
        ],
      );
    },
  );

  Widget _turn(Map<String, Object?> turn) {
    final id = turn['id'] as String;
    final answer = turn['answer'] as String?;
    final notice = turn['answer_notice'] as String?;
    final text = Theme.of(context).textTheme;
    return Padding(
      key: ValueKey(id),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.tianlai.accent,
                borderRadius: TianlaiRadii.feature,
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  turn['question'] as String,
                  style: TextStyle(color: context.tianlai.onAccent),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (turn['status'] == 'done')
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (answer != null) ...[
                  Text('记录助手 · ${turn['provider']}', style: text.labelMedium),
                  SelectableText(answer),
                  TextButton(
                    onPressed: listening ? null : () => read(id),
                    child: const Text('试听 · AI 朗读'),
                  ),
                ],
                if (notice != null) Text(notice, style: text.bodySmall),
              ],
            )
          else if (turn['status'] != 'cancelled')
            Wrap(
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => send(
                          pendingId: id,
                          pendingQuestion: turn['question'] as String,
                        ),
                  child: const Text('继续检索'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          await conversation.cancel(id);
                          if (mounted) refresh();
                        },
                  child: const Text('取消'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
