import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../companion/companion_memory.dart';
import '../companion/companion_scenes.dart';
import '../records/record_detail.dart';
import '../share/shared_text.dart';
import '../ui/app_theme.dart';
import 'agent_artifact_cards.dart';
import 'agent_companion_controls.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_runtime.dart';
import 'agent_tools.dart';
import 'agent_task_runner.dart';
import 'agent_voice_playback.dart';
import 'follow_up_screen.dart';
import 'follow_ups.dart';
import 'phone_sources_screen.dart';

/// Agent 的连续工作台。它只消费本地 runtime 已落盘的会话、来源、任务和
/// 记忆提议，模型和外部连接器由 runtime 之外的适配层接入。
class AgentWorkbenchScreen extends StatefulWidget {
  static const routeName = '/workbench';
  const AgentWorkbenchScreen({
    super.key,
    required this.runtime,
    this.initialDraft = '',
    this.initialInputType = AgentInputType.text,
    this.onDraftChanged,
    this.sendInitialDraft = false,
    this.scene,
    this.sceneEndDay,
    this.synthesizeReply,
    this.createVoicePlayer,
  });

  final AgentRuntime runtime;
  final String initialDraft;
  final AgentInputType initialInputType;
  final void Function(String text, AgentInputType type)? onDraftChanged;
  final bool sendInitialDraft;
  final CompanionScene? scene;
  final DateTime? sceneEndDay;
  final AgentVoiceSynthesizer? synthesizeReply;
  final AgentVoicePlayerFactory? createVoicePlayer;

  @override
  State<AgentWorkbenchScreen> createState() => _AgentWorkbenchScreenState();
}

class _AgentWorkbenchState {
  const _AgentWorkbenchState({
    required this.thread,
    required this.messages,
    required this.tasks,
    required this.proposals,
    required this.confirmations,
    required this.artifacts,
    required this.inlineConfirmations,
    required this.draftIds,
    required this.memories,
    required this.proposalSources,
    required this.audits,
    required this.providerStatus,
  });

  final AgentThread thread;
  final List<AgentMessage> messages;
  final List<AgentTask> tasks;
  final List<AgentMemoryProposal> proposals;
  final Map<String, AgentToolConfirmation> confirmations;
  final Map<String, List<Map<String, Object?>>> artifacts;
  final Map<String, String> inlineConfirmations;
  final Set<String> draftIds;
  final Map<String, CompanionMemory> memories;
  final Map<String, AgentRecordResult> proposalSources;
  final Map<String, List<AgentRunAudit>> audits;
  final String providerStatus;
}

// 键盘或草稿占用更多空间时，正在读最后一条的人仍能看到结尾。
class _ConversationPhysics extends ScrollPhysics {
  const _ConversationPhysics({super.parent});

  @override
  _ConversationPhysics applyTo(ScrollPhysics? ancestor) =>
      _ConversationPhysics(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (!isScrolling &&
        oldPosition.extentAfter < 1 &&
        newPosition.viewportDimension < oldPosition.viewportDimension) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

class _AgentWorkbenchScreenState extends State<AgentWorkbenchScreen>
    with WidgetsBindingObserver {
  bool _readReplies = false;
  int _speechEpoch = 0;
  late Future<_AgentWorkbenchState> _state;
  late final _input = TextEditingController(text: widget.initialDraft);
  late final VoidCallback _detachShare;
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  final _handling = <String>{};
  late final _voice = AgentVoicePlayback(
    synthesize:
        widget.synthesizeReply ??
        (text) => synthesizeAgentReply(widget.runtime.repository.voices, text),
    createPlayer: widget.createVoicePlayer ?? AndroidAgentVoicePlayer.new,
  );
  String? _runningTaskId;
  bool _busy = false;
  bool _showLatestAfterLoad = false;
  AgentInputType _inputType = AgentInputType.text;
  AgentCancellationToken? _cancellation;
  String _streamText = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inputType = widget.initialInputType;
    _detachShare = ShareDraftTargets.of(widget.runtime.repository).register((
      text,
    ) {
      if (!mounted || _busy) return false;
      _appendExcerpt(text);
      return true;
    });
    _state = _load();
    _showLatestAfterLoad = widget.scene == null;
    widget.runtime.repository.addListener(_refresh);
    if (widget.sendInitialDraft) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reply();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime.repository.removeListener(_refresh);
    _detachShare();
    _voice.dispose();
    _cancellation?.cancelled = true;
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<_AgentWorkbenchState> _load() async {
    final thread = await widget.runtime.generalThread();
    final audits = await widget.runtime.audits();
    final messages = await widget.runtime.messages(thread.id);
    final auditsByMessage = <String, List<AgentRunAudit>>{};
    for (final audit in audits) {
      if (audit.messageId case final messageId?) {
        (auditsByMessage[messageId] ??= []).add(audit);
      }
    }
    for (final message in messages) {
      if (message.replyTo case final userMessageId?) {
        final related = auditsByMessage[userMessageId];
        if (related != null) auditsByMessage[message.id] = related;
      }
    }
    final proposals = await widget.runtime.memoryProposals();
    final proposalSources = <String, AgentRecordResult>{};
    for (final proposal in proposals) {
      if (proposal.status != AgentMemoryProposalStatus.pending) continue;
      final source = await widget.runtime.memoryProposalSource(proposal);
      if (source != null) proposalSources[proposal.id] = source;
    }
    final provider = await widget.runtime.availability();
    final providerStatus = provider.configured
        ? '${provider.name} 已配置 · 网络请求'
        : '本地模式 · 离线可用';
    final confirmations = {
      for (final item in await widget.runtime.toolConfirmations())
        if (item.threadId == thread.id && _showsConfirmation(item))
          item.id: item,
    };
    final artifacts = {
      for (final message in messages)
        if (message.role == AgentMessageRole.assistant)
          message.id: message.artifacts,
    };
    final inlineConfirmations = <String, String>{};
    for (final entry in artifacts.entries) {
      for (final artifact in entry.value) {
        if (artifact['confirmationId'] case final String id) {
          if (confirmations.containsKey(id)) {
            inlineConfirmations.putIfAbsent(id, () => entry.key);
          }
        }
      }
    }
    return _AgentWorkbenchState(
      thread: thread,
      messages: messages,
      tasks: await widget.runtime.tasks(includeFinished: false),
      proposals: proposals,
      proposalSources: proposalSources,
      confirmations: confirmations,
      artifacts: artifacts,
      inlineConfirmations: inlineConfirmations,
      draftIds: {
        if (confirmations.values.any(
          (item) => item.status == 'confirmed' && _isDraftTool(item.toolName),
        ))
          for (final draft in await widget.runtime.repository.listDrafts())
            draft.id,
      },
      memories: {
        for (final memory in await CompanionMemoryStore(
          widget.runtime.database,
        ).list())
          memory.id: memory,
      },
      audits: auditsByMessage,
      providerStatus: providerStatus,
    );
  }

  void _refresh({bool showLatest = false}) {
    final next = _load();
    _showLatestAfterLoad |= showLatest;
    setState(() {
      _state = next;
    });
  }

  void _showLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpToEnd();
    });
  }

  // 变高的多行回复按需布局，首次拿到的末端可能只是估算值。
  void _jumpToEnd([int retries = 3]) {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions || position.extentAfter < 1) return;
    final target = position.maxScrollExtent;
    _scroll.jumpTo(target);
    if (retries > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _scroll.hasClients &&
            _scroll.position.pixels == target &&
            !_scroll.position.isScrollingNotifier.value) {
          _jumpToEnd(retries - 1);
        }
      });
    }
  }

  // 长草稿仍由对话的同一控制器持有，收起面板和系统返回都不提交。
  Future<void> _writeLong() async {
    if (_busy || ModalRoute.of(context)?.isCurrent == false) return;
    _interrupt();
    _inputFocus.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheet).bottom,
          ),
          child: FractionallySizedBox(
            heightFactor: .86,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '对话草稿',
                          style: Theme.of(sheet).textTheme.titleLarge,
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(sheet),
                        child: const Text('收起'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: TextField(
                      key: const Key('agent-long-draft'),
                      controller: _input,
                      autofocus: true,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      style: Theme.of(
                        sheet,
                      ).textTheme.titleMedium?.copyWith(height: 1.75),
                      decoration: const InputDecoration(
                        hintText: '慢慢写，收起后再发送',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      onChanged: (_) {
                        _inputType = AgentInputType.text;
                        _draftChanged();
                      },
                    ),
                  ),
                ),
                if (MediaQuery.sizeOf(sheet).height -
                        MediaQuery.viewInsetsOf(sheet).bottom >
                    360)
                  TianlaiSceneBand(
                    asset: 'assets/visuals/life-lake.webp',
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                      child: Column(
                        children: [
                          const TianlaiRule(),
                          const SizedBox(height: 12),
                          DefaultTextStyle(
                            style: Theme.of(sheet).textTheme.bodySmall!
                                .copyWith(color: sheet.tianlai.muted),
                            child: Row(
                              children: [
                                const Expanded(child: Text('收起后保留在输入框')),
                                ValueListenableBuilder(
                                  valueListenable: _input,
                                  builder: (_, value, _) =>
                                      Text('${value.text.characters.length} 字'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _draftChanged() => widget.onDraftChanged?.call(_input.text, _inputType);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _interrupt();
  }

  void _interrupt() {
    _speechEpoch++;
    unawaited(_voice.stop());
  }

  Future<void> _choosePhoneSource() async {
    _interrupt();
    _inputFocus.unfocus();
    final quote = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PhoneSourcesScreen.picker()),
    );
    if (!mounted || quote == null) return;
    if (quote.isNotEmpty) _appendExcerpt(quote);
    _inputFocus.requestFocus();
  }

  void _appendExcerpt(String quote) {
    final value = [_input.text, quote].where((s) => s.isNotEmpty).join('\n');
    _input.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _inputType = AgentInputType.text;
    _draftChanged();
  }

  Future<void> _followUps() async {
    _interrupt();
    _inputFocus.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: FollowUpScreen.routeName),
        builder: (_) => FollowUpScreen(
          store: FollowUpStore(widget.runtime),
          draft: _input.text,
        ),
      ),
    );
  }

  Future<void> _toggleReadReplies() async {
    _interrupt();
    if (_readReplies) {
      setState(() => _readReplies = false);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('连续朗读新回复？'),
        content: const Text(
          '只对本次工作台生效。已配置 MiniMax 时，回复文字会发送给语音服务并可能产生费用。未配置时尝试本机离线中文朗读。输入新内容或离开应用会打断播放。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('开启朗读'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) setState(() => _readReplies = true);
  }

  bool get _nearLatest =>
      !_scroll.hasClients ||
      !_scroll.position.hasContentDimensions ||
      _scroll.position.extentAfter < 100;

  Future<void> _reply({String? messageId}) async {
    final draft = _input.text;
    if (_busy || (messageId == null && draft.trim().isEmpty)) return;
    _interrupt();
    final epoch = _speechEpoch;
    _inputFocus.unfocus();
    final cancellation = AgentCancellationToken();
    setState(() {
      _busy = true;
      _streamText = '';
      _cancellation = cancellation;
    });
    try {
      var id = messageId;
      if (id == null) {
        final state = await _state;
        if (!mounted || cancellation.cancelled) return;
        id = await widget.runtime.send(
          state.thread.id,
          draft,
          inputType: _inputType,
        );
        if (!mounted) return;
        _input.clear();
        _inputType = AgentInputType.text;
        _draftChanged();
        _refresh(showLatest: true);
      }
      final replyId = await widget.runtime.answer(
        id,
        stream: true,
        cancellation: cancellation,
        onDelta: (delta) {
          if (!mounted) return;
          final following = _nearLatest;
          setState(() => _streamText += delta);
          if (following) _showLatest();
        },
      );
      if (mounted) {
        _refresh(showLatest: _nearLatest);
        if (_readReplies && epoch == _speechEpoch) {
          final reply = (await _state).messages
              .where((m) => m.id == replyId)
              .firstOrNull;
          if (mounted &&
              _readReplies &&
              epoch == _speechEpoch &&
              ModalRoute.of(context)?.isCurrent == true &&
              reply != null &&
              reply.status == AgentMessageStatus.done &&
              reply.text.trim().isNotEmpty &&
              reply.citations.every((c) => c.valid)) {
            unawaited(_voice.toggle(reply.id, reply.text));
          }
        }
      }
    } catch (error) {
      if (mounted) {
        _refresh();
        if (error is! AgentProviderCancelled) showFailure(context, error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _cancellation = null;
          _streamText = '';
        });
      }
    }
  }

  AgentOrbPhase get _phase {
    if (_busy) {
      return _streamText.isEmpty
          ? AgentOrbPhase.thinking
          : AgentOrbPhase.replying;
    }
    if (_runningTaskId != null || _handling.isNotEmpty) {
      return AgentOrbPhase.executing;
    }
    return AgentOrbPhase.idle;
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    appBar: AppBar(
      titleSpacing: Navigator.canPop(context) ? 0 : 20,
      title: Row(
        children: [
          if (MediaQuery.textScalerOf(context).scale(16) < 22)
            AgentOrb(size: 24, phase: _phase),
          const SizedBox(width: 8),
          Flexible(
            child: Semantics(
              liveRegion: _phase != AgentOrbPhase.idle,
              child: Text(
                _phase == AgentOrbPhase.idle ? '陪伴' : _phase.label,
                style: Theme.of(context).textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: '每日简报与待办',
          onPressed: _busy ? null : _followUps,
          icon: const Icon(Icons.checklist_rounded),
        ),
        IconButton(
          tooltip: '引用手机资料',
          onPressed: _busy ? null : _choosePhoneSource,
          icon: const Icon(Icons.phone_android_outlined),
        ),
        IconButton(
          tooltip: _readReplies ? '关闭连续朗读' : '连续朗读',
          onPressed: _toggleReadReplies,
          icon: Icon(
            _readReplies ? Icons.volume_up_rounded : Icons.volume_off_outlined,
          ),
        ),
        IconButton(
          tooltip: '重新读取工作台',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: FutureBuilder<_AgentWorkbenchState>(
      future: _state,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadFailure(error: snapshot.error!, onRetry: _refresh);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final state = snapshot.requireData;
        if (_showLatestAfterLoad &&
            snapshot.connectionState == ConnectionState.done) {
          _showLatestAfterLoad = false;
          if (state.messages.isNotEmpty) _showLatest();
        }
        return Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: _content(context, state)),
                  Positioned(
                    right: 20,
                    bottom: 4,
                    child: ListenableBuilder(
                      listenable: _scroll,
                      builder: (context, _) => _nearLatest
                          ? const SizedBox.shrink()
                          : Material(
                              color: context.tianlai.surfaceRaised,
                              shape: const CircleBorder(),
                              elevation: 2,
                              child: IconButton(
                                tooltip: '回到最新回复',
                                icon: const Icon(Icons.arrow_downward_rounded),
                                onPressed: () async {
                                  if (!tianlaiReduceMotionOf(context)) {
                                    final target =
                                        _scroll.position.maxScrollExtent;
                                    await _scroll.animateTo(
                                      target,
                                      duration: TianlaiMotion.standard,
                                      curve: TianlaiMotion.curve,
                                    );
                                    if (!mounted ||
                                        !_scroll.hasClients ||
                                        (_scroll.offset - target).abs() > 1) {
                                      return;
                                    }
                                  }
                                  _jumpToEnd();
                                },
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            if (!_busy)
              ValueListenableBuilder(
                valueListenable: _input,
                builder: (context, value, _) {
                  final long =
                      value.text.characters.length >= 24 ||
                      value.text.contains('\n');
                  return TianlaiReveal(
                    child: long
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${value.text.characters.length} 字',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _writeLong,
                                  icon: const Icon(
                                    Icons.open_in_full_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('展开书写'),
                                ),
                              ],
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  );
                },
              ),
            AgentComposer(
              controller: _input,
              focusNode: _inputFocus,
              onChanged: (_) {
                _interrupt();
                _inputType = AgentInputType.text;
                _draftChanged();
              },
              onSend: _reply,
              onVoice: _dictate,
              onCapture: () =>
                  openAgentCapture(context, widget.runtime.repository),
              onCancel: _busy ? () => _cancellation?.cancelled = true : null,
            ),
          ],
        );
      },
    ),
  );

  Widget _content(BuildContext context, _AgentWorkbenchState state) {
    final pending = state.proposals
        .where((p) => p.status == AgentMemoryProposalStatus.pending)
        .length;
    return CustomScrollView(
      controller: _scroll,
      physics: state.messages.isEmpty ? null : const _ConversationPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.providerStatus,
                  key: const Key('agent-offline-status'),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
                ),
                if (state.tasks.isNotEmpty || pending > 0)
                  Text(
                    '会话已恢复 · 任务 ${state.tasks.length} · 待确认记忆 $pending',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (state.messages.isEmpty &&
                    widget.scene == null &&
                    !_busy &&
                    state.tasks.isEmpty &&
                    pending == 0 &&
                    state.confirmations.isEmpty)
                  _opening(context),
                if (widget.scene case final scene?) ...[
                  const SizedBox(height: 12),
                  CompanionSceneResult(
                    repository: widget.runtime.repository,
                    scene: scene,
                    endDay: widget.sceneEndDay,
                  ),
                ],
                if (state.tasks.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  for (final task in state.tasks)
                    if (FollowUp.fromTask(task) case final item?)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.task.title),
                        subtitle: Text('待办 · ${item.scheduleLabel}'),
                        onTap: _followUps,
                        trailing: const Icon(Icons.chevron_right),
                      )
                    else
                      _nativeTask(task),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: state.messages.length,
            itemBuilder: (context, index) {
              final message = state.messages[index];
              final audits = message.role == AgentMessageRole.assistant
                  ? state.audits[message.id] ?? const []
                  : const <AgentRunAudit>[];
              final day = message.createdAt.toLocal();
              final turn = _message(context, state, message, audits);
              if (index > 0 &&
                  DateUtils.isSameDay(
                    day,
                    state.messages[index - 1].createdAt.toLocal(),
                  )) {
                return turn;
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 18),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Expanded(child: TianlaiRule()),
                        Flexible(
                          flex: 8,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              dateLabel(day),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                        const Expanded(child: TianlaiRule()),
                      ],
                    ),
                  ),
                  turn,
                ],
              );
            },
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_streamText.isNotEmpty)
                  Text(
                    _streamText,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                for (final proposal in state.proposals.reversed)
                  if (proposal.status == AgentMemoryProposalStatus.pending ||
                      state.memories.containsKey(proposal.id))
                    _memoryAction(
                      context,
                      proposal,
                      state.memories[proposal.id],
                      state.proposalSources[proposal.id],
                    ),
                for (final confirmation
                    in state.confirmations.values.toList().reversed)
                  if (!state.inlineConfirmations.containsKey(confirmation.id) &&
                      confirmation.status != 'rejected')
                    _toolAction(context, state, confirmation),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _handle(String id, Future<void> Function() action) async {
    if (_handling.contains(id)) return;
    setState(() => _handling.add(id));
    try {
      await action();
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) {
        setState(() => _handling.remove(id));
        _refresh();
      }
    }
  }

  Widget _decision({
    required String id,
    required String prompt,
    required String confirmLabel,
    required String declineLabel,
    required Future<void> Function()? onConfirm,
    required Future<void> Function() onDecline,
    Widget? sourceLink,
  }) {
    final busy = _handling.contains(id);
    return TianlaiGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(prompt),
          ?sourceLink,
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: busy ? null : () => _handle(id, onDecline),
                child: Text(declineLabel),
              ),
              FilledButton(
                onPressed: busy || onConfirm == null
                    ? null
                    : () => _handle(id, onConfirm),
                child: Text(confirmLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _memoryAction(
    BuildContext context,
    AgentMemoryProposal proposal,
    CompanionMemory? memory,
    AgentRecordResult? source,
  ) {
    final id = proposal.id;
    return Padding(
      key: ValueKey('agent-memory:$id'),
      padding: const EdgeInsets.only(top: 10),
      child: AnimatedSize(
        duration: tianlaiMotionDuration(context),
        alignment: Alignment.topCenter,
        child: proposal.status == AgentMemoryProposalStatus.pending
            ? _decision(
                id: id,
                prompt: source == null
                    ? '这份来源已变化，请重新核对。'
                    : '要记住这条吗？\n${proposal.text}',
                sourceLink: source == null
                    ? null
                    : TextButton(
                        onPressed: () => _openSource(
                          source.id,
                          source.revision,
                          source.parentRevision,
                        ),
                        child: Text(
                          source.title.isEmpty ? '查看来源' : '来源：${source.title}',
                        ),
                      ),
                confirmLabel: '确认记住',
                declineLabel: '暂不记住',
                onConfirm: source == null
                    ? null
                    : () => widget.runtime.confirmMemory(id),
                onDecline: () => widget.runtime.rejectMemory(id),
              )
            : AgentDecisionStatus(
                label: memory!.enabled
                    ? (memory.usable ? '已记住' : '来源已变化')
                    : '已停止使用',
                success: memory.enabled && memory.usable,
                actionLabel: '撤回',
                onAction:
                    memory.enabled &&
                        proposal.status ==
                            AgentMemoryProposalStatus.confirmed &&
                        !_handling.contains(id)
                    ? () => _handle(id, () => widget.runtime.withdrawMemory(id))
                    : null,
              ),
      ),
    );
  }

  Widget _toolAction(
    BuildContext context,
    _AgentWorkbenchState state,
    AgentToolConfirmation confirmation,
  ) {
    final id = confirmation.id;
    final resultId = confirmation.resultId;
    final isDraft = _isDraftTool(confirmation.toolName);
    final canUndo =
        confirmation.status == 'confirmed' &&
        switch (confirmation.toolName) {
          'create_task' => state.tasks.any(
            (task) =>
                task.id == resultId &&
                task.currentStep == 0 &&
                (task.status == AgentTaskStatus.pending ||
                    task.status == AgentTaskStatus.paused),
          ),
          'propose_memory' => state.proposals.any(
            (proposal) =>
                proposal.id == resultId &&
                (proposal.status == AgentMemoryProposalStatus.pending ||
                    proposal.status == AgentMemoryProposalStatus.rejected),
          ),
          _ => isDraft && state.draftIds.contains(resultId),
        };
    return Padding(
      key: ValueKey('agent-confirmation:$id'),
      padding: const EdgeInsets.only(top: 10),
      child: AnimatedSize(
        duration: tianlaiMotionDuration(context),
        alignment: Alignment.topCenter,
        child: confirmation.status == 'pending'
            ? _decision(
                id: id,
                prompt: _confirmationLabel(confirmation),
                confirmLabel: '确认执行',
                declineLabel: '先不用',
                onConfirm: () => widget.runtime.confirmTool(id),
                onDecline: () => widget.runtime.rejectTool(id),
              )
            : AgentDecisionStatus(
                label: switch ((confirmation.status, confirmation.toolName)) {
                  ('reverted', _) => '已撤销',
                  ('rejected', _) => '已跳过',
                  ('confirmed', 'create_task') => '已创建任务',
                  ('confirmed', 'propose_memory') => '已提出记忆候选',
                  _ => '已存为草稿',
                },
                success: confirmation.status == 'confirmed',
                actionLabel: '撤销',
                onAction: canUndo && !_handling.contains(id)
                    ? () => _handle(
                        id,
                        () => widget.runtime.undoToolConfirmation(id),
                      )
                    : null,
              ),
      ),
    );
  }

  Widget _nativeTask(AgentTask task) => Column(
    key: ValueKey('agent-task:${task.id}'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${task.title} · ${_taskStatus(task.status)} · 第 ${task.currentStep + 1} 步',
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      if (task.status == AgentTaskStatus.failed)
        Text(
          task.error?.contains('重新核对') == true
              ? '请重新核对每一步要读取的资料，再创建任务。'
              : '这一步没有完成。重试时会保留之前已完成的步骤。',
        ),
      Wrap(
        children: [
          if (task.status == AgentTaskStatus.pending ||
              task.status == AgentTaskStatus.failed)
            TextButton(
              onPressed: () => _runTask(
                task.id,
                retryFailed: task.status == AgentTaskStatus.failed,
              ),
              child: Text(task.status == AgentTaskStatus.failed ? '重试' : '运行'),
            ),
          if (task.status == AgentTaskStatus.paused)
            TextButton(
              onPressed: () => _taskAction('resumeTask', task.id),
              child: const Text('恢复'),
            )
          else if (task.status == AgentTaskStatus.pending ||
              task.status == AgentTaskStatus.running ||
              task.status == AgentTaskStatus.waitingForUser)
            TextButton(
              onPressed: () => _taskAction('pauseTask', task.id),
              child: const Text('暂停'),
            ),
          if (task.status != AgentTaskStatus.cancelled)
            TextButton(
              onPressed: () => _taskAction('cancelTask', task.id),
              child: const Text('取消'),
            ),
        ],
      ),
    ],
  );

  Future<void> _taskAction(String action, String taskId) async {
    try {
      if (action == 'pauseTask') {
        await widget.runtime.pauseTask(taskId);
      } else if (action == 'resumeTask') {
        await widget.runtime.resumeTask(taskId);
      } else if (action == 'cancelTask') {
        await widget.runtime.cancelTask(taskId);
      }
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _runTask(String taskId, {required bool retryFailed}) async {
    if (_runningTaskId != null) return;
    setState(() => _runningTaskId = taskId);
    try {
      final task = await AgentTaskRunner(
        widget.runtime,
      ).run(taskId, retryFailed: retryFailed);
      if (!mounted || task.status != AgentTaskStatus.succeeded) return;
      final raw = task.resultJson;
      if (raw == null) return;
      final result = jsonDecode(raw);
      if (result case {
        'tool': 'query_life_metrics',
        'metrics': final Map<String, Object?> metrics,
      }) {
        // The task has finished. Refresh the workbench while the result is open.
        unawaited(
          showModalBottomSheet<void>(
            context: context,
            useSafeArea: true,
            showDragHandle: true,
            builder: (context) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text('来源：本机生活记录'),
                  AgentArtifactCard(
                    artifact: {'kind': 'life_metrics', ...metrics},
                  ),
                ],
              ),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) {
        setState(() => _runningTaskId = null);
        _refresh();
      }
    }
  }

  bool _showsConfirmation(AgentToolConfirmation confirmation) => const {
    'pending',
    'confirmed',
    'reverted',
    'rejected',
  }.contains(confirmation.status);

  bool _isDraftTool(String tool) =>
      tool == 'draft_growth_fragment' || tool == 'propose_weekly_review';

  String _confirmationLabel(AgentToolConfirmation confirmation) {
    final title = confirmation.taskTitle;
    if (confirmation.toolName == 'create_task' && title != null) {
      final args = confirmation.parsedArguments;
      final inputs =
          args['stepInputs'] ?? (args['tool'] == null ? null : [args]);
      if (inputs is List && inputs.isNotEmpty) {
        final summary = <String>[];
        for (final input in inputs.whereType<Map>()) {
          final scope = input['tool'] == 'query_life_metrics'
              ? '查看近 ${input['days'] ?? 7} 天的生活指标'
              : AgentToolRegistry.taskLabel(input['tool']) ?? '需要重新核对';
          final query = input['query'];
          summary.add(
            query is String && query.isNotEmpty ? '$scope「$query」' : scope,
          );
        }
        return '要创建「$title」这个任务吗？\n${summary.join(' → ')}';
      }
    }
    return switch (confirmation.toolName) {
      'create_task' => title == null ? '要为这件事建一个任务吗？' : '要创建「$title」这个任务吗？',
      'propose_memory' => '要把这条内容放到记忆里等你确认吗？',
      'draft_growth_fragment' => switch (confirmation.draftTitle) {
        final String draftTitle => '要先把「$draftTitle」保存为随记草稿吗？',
        null => '要先把这段随记存为草稿吗？',
      },
      'propose_weekly_review' => switch (confirmation.parsedArguments['days']) {
        final int days => '要把这份近 $days 天的回顾存为草稿吗？',
        _ => '要先把这份回顾存为草稿吗？',
      },
      _ => '要继续这项操作吗？',
    };
  }

  String _taskStatus(AgentTaskStatus status) => switch (status) {
    AgentTaskStatus.pending => '待执行',
    AgentTaskStatus.running => '执行中',
    AgentTaskStatus.waitingForUser => '等待你',
    AgentTaskStatus.paused => '已暂停',
    AgentTaskStatus.partiallyCompleted => '部分完成',
    AgentTaskStatus.succeeded => '已完成',
    AgentTaskStatus.failed => '失败',
    AgentTaskStatus.cancelled => '已取消',
  };

  Widget _opening(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.tianlai;
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TianlaiSceneBand(
            asset: 'assets/visuals/life-lake.webp',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text('今天，\n想从哪里聊起？', style: text.headlineLarge),
                  ),
                  if (MediaQuery.textScalerOf(context).scale(16) < 22)
                    const TickerMode(
                      enabled: false,
                      child: AgentOrb(size: 104),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          for (final (icon, prompt) in const [
            (Icons.wb_twilight_outlined, '一起回顾今天的记录'),
            (Icons.calendar_today_outlined, '帮我梳理明天的安排'),
            (Icons.edit_note_rounded, '把这段话整理成手札'),
          ]) ...[
            const TianlaiRule(),
            TextButton(
              onPressed: () {
                _appendExcerpt(prompt);
                _inputFocus.requestFocus();
              },
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Row(
                children: [
                  Icon(icon, size: 19, color: colors.accentText),
                  const SizedBox(width: 12),
                  Expanded(child: Text(prompt, style: text.bodyLarge)),
                  const Icon(Icons.north_west_rounded, size: 18),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _message(
    BuildContext context,
    _AgentWorkbenchState state,
    AgentMessage message,
    List<AgentRunAudit> audits,
  ) {
    final isUser = message.role == AgentMessageRole.user;
    final artifacts = state.artifacts[message.id] ?? const [];
    final citations = {
      for (final citation in message.citations) citation.sourceId: citation,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.stretch,
        children: [
          if (isUser)
            Semantics(
              label: '你',
              child: FractionallySizedBox(
                widthFactor: .86,
                alignment: Alignment.centerRight,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.tianlai.accentSoft,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(20),
                        topRight: Radius.circular(20),
                        bottomLeft: Radius.circular(20),
                        bottomRight: Radius.circular(4),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        message.text,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: context.tianlai.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          else ...[
            _replyLine(message),
            Semantics(
              label: '陪伴回复',
              child: SelectableText(
                message.text,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(fontSize: 16, height: 1.75),
              ),
            ),
          ],
          if (message.role == AgentMessageRole.user &&
              (message.status == AgentMessageStatus.failed ||
                  message.status == AgentMessageStatus.cancelled))
            TextButton(
              key: ValueKey('agent-retry:${message.id}'),
              onPressed: () => _reply(messageId: message.id),
              child: const Text('重试'),
            ),
          if (_messageStatus(message.status) case final status?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                status,
                key: ValueKey('agent-message-status:${message.id}'),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
              ),
            ),
          for (final artifact in artifacts) ...[
            AgentArtifactCard(
              artifact: artifact,
              musicSource: (id) {
                final citation = citations[id];
                return () => _openSource(
                  id,
                  citation?.sourceRevision,
                  citation?.parentRevision,
                );
              },
              hiddenMusicEntries: {
                for (final citation in citations.values)
                  if (!citation.valid) citation.sourceId,
              },
              showPhotoNotes: citations.values.every(
                (citation) => citation.valid,
              ),
              memoryIsCurrent: (id, revision) {
                final memory = state.memories[id];
                return memory != null &&
                    memory.enabled &&
                    memory.usable &&
                    memory.revision == revision;
              },
            ),
            if (artifact['confirmationId'] case final String id
                when state.inlineConfirmations[id] == message.id)
              _toolAction(context, state, state.confirmations[id]!),
          ],
          if (audits.isNotEmpty) _auditSummary(context, audits),
          for (final citation in message.citations)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextButton(
                key: ValueKey('agent-citation:${citation.id}'),
                onPressed: citation.valid
                    ? () => _openSource(
                        citation.sourceId,
                        citation.sourceRevision,
                        citation.parentRevision,
                      )
                    : null,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                  foregroundColor: citation.valid
                      ? context.tianlai.signal
                      : context.tianlai.muted,
                ),
                child: Text(
                  citation.valid
                      ? '来源：${citation.title} · 回到记录'
                      : '来源已失效：${citation.title}',
                ),
              ),
            ),
          if (message.error != null)
            Text(message.error!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Future<void> _openSource(
    String id,
    int? revision,
    int? parentRevision,
  ) async {
    try {
      final source = await widget.runtime.getRecord(id);
      if (!mounted) return;
      if (source == null ||
          (revision != null &&
              (source.revision != revision ||
                  source.parentRevision != parentRevision))) {
        _refresh();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('这份来源已变化。')));
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              RecordDetail(repository: widget.runtime.repository, entryId: id),
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _quote(AgentMessage message) async {
    _interrupt();
    final parts = message.text
        .split(RegExp(r'\n+'))
        .where((part) => part.trim().isNotEmpty)
        .toList();
    String? selected = message.text;
    if (parts.length > 1) {
      selected = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheet) => SafeArea(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: parts.length + 1,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            itemBuilder: (context, i) {
              if (i == 0) {
                return Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('摘一段', style: Theme.of(context).textTheme.titleLarge),
                    TextButton(
                      onPressed: () => Navigator.pop(sheet, message.text),
                      child: const Text('引用全文'),
                    ),
                  ],
                );
              }
              final part = parts[i - 1];
              return Column(
                children: [
                  const TianlaiRule(),
                  ListTile(
                    key: ValueKey('agent-paragraph:$i'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      part,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    trailing: const Icon(Icons.format_quote_rounded),
                    onTap: () => Navigator.pop(sheet, part),
                  ),
                ],
              );
            },
          ),
        ),
      );
    }
    if (!mounted || selected == null || _busy) return;
    try {
      final turns = await widget.runtime.messages(message.threadId);
      if (!mounted || _busy) return;
      if (!turns.any(
        (m) =>
            m.id == message.id &&
            m.status == AgentMessageStatus.done &&
            m.text == message.text &&
            m.citations.every((c) => c.valid),
      )) {
        _refresh();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('这条回复的来源已变化。')));
        return;
      }
      _appendExcerpt('「$selected」\n');
      _inputFocus.requestFocus();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Widget _replyLine(AgentMessage message) {
    final time = message.createdAt.toLocal();
    final readable =
        message.role == AgentMessageRole.assistant &&
        message.status == AgentMessageStatus.done &&
        message.text.trim().isNotEmpty &&
        message.citations.every((c) => c.valid);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const TickerMode(enabled: false, child: AgentOrb(size: 24)),
              const SizedBox(width: 6),
              Text(
                '陪伴',
                style: text.titleMedium?.copyWith(
                  color: context.tianlai.accentText,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                style: numerals(text.bodySmall!),
              ),
            ],
          ),
          if (readable)
            Wrap(
              spacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _voiceAction(message),
                TextButton.icon(
                  key: ValueKey('agent-quote:${message.id}'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 48),
                    foregroundColor: context.tianlai.signal,
                  ),
                  onPressed: _busy ? null : () => _quote(message),
                  icon: const Icon(Icons.format_quote_rounded, size: 19),
                  label: const Text('引用'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _voiceAction(AgentMessage message) => ListenableBuilder(
    listenable: _voice,
    builder: (context, _) {
      final active = _voice.activeMessageId == message.id;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            key: ValueKey('agent-read:${message.id}'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: EdgeInsets.zero,
              foregroundColor: context.tianlai.signal,
            ),
            onPressed: () => _voice.toggle(message.id, message.text),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  active ? Icons.stop_rounded : Icons.volume_up_outlined,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Flexible(child: Text(active ? '停止' : '朗读')),
              ],
            ),
          ),
          if (_voice.failedMessageId == message.id)
            Semantics(liveRegion: true, child: Text(_voice.failure!)),
        ],
      );
    },
  );

  String _auditStatus(String status) => switch (status) {
    'processing' => '处理中',
    'succeeded' => '已完成',
    'waiting_for_confirmation' => '等待确认',
    'cancelled' => '已取消',
    'failed' => '失败',
    _ => status,
  };

  Widget _auditSummary(BuildContext context, List<AgentRunAudit> audits) {
    final latest = audits.last;
    final request = audits.lastWhere(
      (audit) => audit.scope == 'request',
      orElse: () => latest,
    );
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted);
    return ExpansionTile(
      key: ValueKey('agent-audit:${latest.messageId}'),
      tilePadding: EdgeInsets.zero,
      minTileHeight: 48,
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      expandedAlignment: Alignment.centerLeft,
      title: Text('回复详情 · ${_auditStatus(request.status)}', style: style),
      children: [
        for (final audit in audits)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SelectableText(
              [
                '${audit.scope == 'tool' ? '工具' : '回复'} · ${audit.provider} · ${_auditStatus(audit.status)}',
                '输入 ${audit.inputChars}/${audit.inputBudget} 字符 · 输出 ${audit.outputChars} 字符',
                if (audit.outputBudget > 0) '输出上限 ${audit.outputBudget} token',
                if (audit.toolResultBudget > 0)
                  '工具结果 ${audit.toolResultChars}/${audit.toolResultBudget} 字符',
                '重试 ${audit.retryCount} 次',
                if (audit.durationMs case final duration?) '耗时 $duration ms',
                if (audit.fallbackReason case final reason?) '切换原因：$reason',
                if (audit.failureReason case final reason?) '失败原因：$reason',
                if (audit.cancelReason case final reason?) '取消原因：$reason',
              ].join('\n'),
              style: style,
            ),
          ),
      ],
    );
  }

  Future<void> _dictate() async {
    _interrupt();
    final value = await openAgentVoice(context);
    if (!mounted || value == null) return;
    if (value.isEmpty) {
      _inputFocus.requestFocus();
      return;
    }
    // 听写期间可能收到追加分享，不能用听写结果覆盖已有草稿。
    final existing = _input.text;
    final merged = existing.trim().isEmpty ? value : '$existing\n$value';
    _input.value = TextEditingValue(
      text: merged,
      selection: TextSelection.collapsed(offset: merged.length),
    );
    _inputType = existing.trim().isEmpty
        ? AgentInputType.voice
        : AgentInputType.text;
    _draftChanged();
  }

  String? _messageStatus(AgentMessageStatus status) => switch (status) {
    AgentMessageStatus.waiting => '等待本地处理',
    AgentMessageStatus.processing => '正在查找本地资料',
    AgentMessageStatus.failed => '处理失败，可重新发送',
    AgentMessageStatus.done || AgentMessageStatus.cancelled => null,
  };
}
