import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../companion/companion_memory.dart';
import '../companion/companion_screen.dart';
import '../companion/companion_scenes.dart';
import '../records/record_detail.dart';
import '../records/personal_profile.dart';
import '../ui/dialog_actions.dart';
import '../share/shared_text.dart';
import '../ui/app_theme.dart';
import 'agent_artifact_cards.dart';
import 'agent_companion_controls.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_runtime.dart';
import 'agent_task_runner.dart';
import 'agent_tools.dart' show AgentToolFailure;
import 'agent_task_results.dart';
import 'agent_voice_playback.dart';
import 'follow_up_screen.dart';
import 'follow_ups.dart';
import 'local_follow_up.dart';
import 'phone_sources_screen.dart';
import 'task_read_preview.dart';
import 'task_loop.dart';
import 'task_loop_screen.dart';
import 'task_record_link.dart';
import 'task_revision.dart';
import 'task_revision_screen.dart';
import 'task_planning.dart';

class _AddressReview extends StatefulWidget {
  const _AddressReview({required this.current, required this.suggested});
  final String current, suggested;

  @override
  State<_AddressReview> createState() => _AddressReviewState();
}

class _AddressReviewState extends State<_AddressReview> {
  late final field = TextEditingController(text: widget.suggested);

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = field.text.trim();
    final error = PersonalProfile.validationError(field.text);
    final clearing = value.isEmpty;
    final styles = Theme.of(context).textTheme;
    return AlertDialog(
      scrollable: true,
      title: Text(
        clearing && widget.current.isNotEmpty ? '取消现在的称呼？' : '以后怎么称呼你？',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.current.isEmpty ? '还没指定称呼。' : '现在叫你「${widget.current}」。',
            style: styles.bodyMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: field,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: '希望怎么称呼你',
              hintText: '不指定',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              errorText: error,
              errorMaxLines: 3,
              suffixIcon: value.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空称呼',
                      onPressed: () => setState(field.clear),
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            clearing
                ? '保存后，聊天时不再使用这个称呼。过去的消息会保留。'
                : '下次聊天开始使用。在线聊天时，称呼会发给对话服务。',
            style: styles.bodyMedium,
          ),
          const SizedBox(height: 8),
          Text('以后可以在「我的 → 称呼与相册」里修改。', style: styles.bodyMedium),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: value == widget.current || error != null
              ? null
              : () => Navigator.pop(context, value),
          child: Text(clearing ? '确认清除' : '保存称呼'),
        ),
      ],
    );
  }
}

/// A separate decision for this reply. No model codes or raw prompt contents.
class ReplyServiceReview extends StatelessWidget {
  const ReplyServiceReview({super.key, required this.review});
  final AgentFallbackReview review;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    final included = [
      '这个问题',
      if (review.historyCount > 0) '${review.historyCount} 条以往消息',
      if (review.memoryCount > 0) '${review.memoryCount} 条相关记忆',
    ];
    return AlertDialog(
      scrollable: true,
      title: Text(review.customDestination ? '换个服务吗？' : '换用 DeepSeek 吗？'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('MiniMax 可能已收到问题，但没能回复。', style: style.bodyMedium),
          const SizedBox(height: 16),
          Text(
            review.customDestination ? '你设置的接收地址' : '这次会发送',
            style: style.titleMedium,
          ),
          if (review.customDestination)
            Text(review.destination, style: style.bodyMedium),
          const SizedBox(height: 6),
          Text(
            '${included.join("、")}。如有称呼和回复偏好，会一起发送。',
            style: style.bodyMedium,
          ),
          const SizedBox(height: 12),
          Text('仅这一次，可能另外收费。也可以只查手机里的资料。', style: style.bodyMedium),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('在本机处理'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('仅这次发送'),
        ),
      ],
    );
  }
}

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
    this.createLocalReader,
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
  final AgentLocalReader Function()? createLocalReader;

  @override
  State<AgentWorkbenchScreen> createState() => _AgentWorkbenchScreenState();
}

class _AgentWorkbenchState {
  const _AgentWorkbenchState({
    required this.thread,
    required this.messages,
    required this.tasks,
    required this.plans,
    required this.lookups,
    required this.proposals,
    required this.confirmations,
    required this.previews,
    required this.artifacts,
    required this.inlineConfirmations,
    required this.draftIds,
    required this.memories,
    required this.proposalSources,
    required this.audits,
    required this.providerStatus,
    required this.online,
  });

  final AgentThread thread;
  final List<AgentMessage> messages;
  final List<AgentTask> tasks;
  final List<CompletedLookup> lookups;
  final Map<String, ({int done, int total, String next})> plans;
  final List<AgentMemoryProposal> proposals;
  final Map<String, AgentToolConfirmation> confirmations;
  final Map<String, TaskReadPreview> previews;
  final Map<String, List<Map<String, Object?>>> artifacts;
  final Map<String, String> inlineConfirmations;
  final Set<String> draftIds;
  final Map<String, CompanionMemory> memories;
  final Map<String, AgentRecordResult> proposalSources;
  final Map<String, List<AgentRunAudit>> audits;
  final String providerStatus;
  final bool online;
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
  String? _dismissedPlan;
  int _speechEpoch = 0;
  late Future<_AgentWorkbenchState> _state;
  // Invalidate immediately on edits, before the rest of the thread reloads.
  final _memoryTasks = <String, Future<AgentTask?>>{};
  late final _input = TextEditingController(text: widget.initialDraft);
  late final VoidCallback _detachShare;
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  final _handling = <String>{};
  late final _voice = AgentVoicePlayback(
    synthesize:
        widget.synthesizeReply ??
        (text) => synthesizeAgentReply(widget.runtime.repository, text),
    createPlayer: widget.createVoicePlayer ?? AndroidAgentVoicePlayer.new,
    createReader: widget.createLocalReader,
  );
  String? _runningTaskId;
  String? _dismissedClue;
  String? _refining;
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
    final providerStatus = !provider.configured
        ? '只在本机查找，离线也能用'
        : provider.customDestination != null
        ? '在线对话将发送到 ${provider.customDestination}'
        : '在线对话 · ${_serviceName(provider.name)}';
    final confirmations = {
      for (final item in await widget.runtime.toolConfirmations())
        if (item.threadId == thread.id &&
            (_showsConfirmation(item) ||
                (item.toolName == 'create_task' && item.status == 'running')))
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
    final tasks = [
      for (final task in await widget.runtime.tasks(includeFinished: false))
        if (task.threadId == null || task.threadId == thread.id) task,
    ];
    return _AgentWorkbenchState(
      thread: thread,
      messages: messages,
      tasks: tasks,
      lookups: await AgentTaskRunner(
        widget.runtime,
      ).completedLookups(thread.id),
      plans: tasks.isEmpty ? const {} : await widget.runtime.unfinishedPlans(),
      proposals: proposals,
      proposalSources: proposalSources,
      confirmations: confirmations,
      previews: {
        for (final c in confirmations.values)
          c.id: ?await TaskReadPreview.load(widget.runtime.database, c),
      },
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
      online: provider.configured,
    );
  }

  void _refresh({bool showLatest = false}) {
    _memoryTasks.clear();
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
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _cancellation?.cancelled = true;
      final pending = _serviceReview;
      if (pending != null && pending.isActive) {
        pending.navigator?.removeRoute(pending);
      }
    }
  }

  DialogRoute<bool>? _serviceReview;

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
          '只读这次对话的新回复。本机查找的结果只用手机离线朗读。在线回复可能发给 MiniMax 朗读并产生费用。开始输入或离开应用就会停止。',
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

  Future<void> _reply({
    String? messageId,
    String? clueFor,
    bool planOnly = false,
    String? planFor,
  }) async {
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
          clueFor: clueFor,
          planOnly: planOnly,
          planFor: planFor,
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
        reviewFallback: (review) async {
          bool active() =>
              mounted &&
              !cancellation.cancelled &&
              ModalRoute.of(context)?.isCurrent == true;
          if (!active() ||
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed) {
            return false;
          }
          final route = DialogRoute<bool>(
            context: context,
            builder: (_) => ReplyServiceReview(review: review),
          );
          _serviceReview = route;
          try {
            final allow = await Navigator.of(context).push(route);
            return allow == true &&
                active() &&
                WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed;
          } finally {
            _serviceReview = null;
          }
        },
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
            unawaited(_read(reply));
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
          tooltip: '刷新对话',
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
        final last = state.messages.lastOrNull;
        final planFor =
            last != null &&
                last.id != _dismissedPlan &&
                TaskPlanning.needsDetail(last)
            ? last.id
            : null;
        final clueFor =
            last != null &&
                last.id != _dismissedClue &&
                last.provider == 'local-v1' &&
                last.status == AgentMessageStatus.done &&
                (jsonDecode(last.contextJson)['awaitClue'] == true ||
                    _refining == last.id)
            ? last.id
            : null;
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
                  final lookup =
                      planFor == null &&
                      clueFor == null &&
                      value.text.trim().isNotEmpty &&
                      state.memories.values.any((m) => m.isCurrent);
                  final canPlan =
                      state.online &&
                      planFor == null &&
                      clueFor == null &&
                      value.text.trim().isNotEmpty;
                  return TianlaiReveal(
                    child: long || lookup || canPlan
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (lookup)
                                    TextButton.icon(
                                      icon: const Icon(
                                        Icons.search_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('在记忆里找'),
                                      onPressed: () {
                                        _inputFocus.unfocus();
                                        Navigator.of(context).push<void>(
                                          MaterialPageRoute(
                                            builder: (_) => CompanionScreen(
                                              repository:
                                                  widget.runtime.repository,
                                              lookupOnly: true,
                                              memoryQuery: value.text.trim(),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  if (canPlan)
                                    TextButton.icon(
                                      icon: const Icon(
                                        Icons.playlist_add_check_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('先列计划'),
                                      onPressed: () => _reply(planOnly: true),
                                    ),
                                  if (long && !lookup && !canPlan)
                                    Text(
                                      '${value.text.characters.length} 字',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  if (long)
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
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  );
                },
              ),
            if (planFor != null && !_busy)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '补充这份计划，确认后再查资料',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _dismissedPlan = planFor),
                      child: const Text('换个话题'),
                    ),
                  ],
                ),
              ),
            if (clueFor != null && !_busy)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '只在本机查找',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _dismissedClue = clueFor;
                        _refining = null;
                      }),
                      child: const Text('换个话题'),
                    ),
                  ],
                ),
              ),
            AgentComposer(
              hint: planFor != null
                  ? '补充计划'
                  : clueFor == null
                  ? '想说些什么？'
                  : '补充线索',
              controller: _input,
              focusNode: _inputFocus,
              onChanged: (_) {
                _interrupt();
                _inputType = AgentInputType.text;
                _draftChanged();
              },
              onSend: () => _reply(
                clueFor: clueFor,
                planOnly: planFor != null,
                planFor: planFor,
              ),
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

  Widget _lookupButton(_AgentWorkbenchState state) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      icon: const Icon(Icons.history_rounded),
      label: const Text('查看整理结果'),
      onPressed: () => _showResults(state.thread.id, state.lookups),
    ),
  );

  Future<void> _showResults(
    String threadId,
    List<CompletedLookup> lookups,
  ) async {
    _interrupt();
    _inputFocus.unfocus();
    final runtime = widget.runtime;
    final online = (await runtime.availability()).configured;
    if (!mounted || widget.runtime != runtime) return;
    final next = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .82,
      ),
      builder: (context) => TaskResultsSheet(
        runner: AgentTaskRunner(widget.runtime),
        threadId: threadId,
        lookups: lookups,
        onReview: online
            ? (item) => _handle('review:${item.id}', () async {
                final session = await TaskLoop.open(runtime, threadId, item.id);
                if (!context.mounted ||
                    ModalRoute.of(context)?.isCurrent != true) {
                  return;
                }
                final exit = await Navigator.of(context).push<LoopExit>(
                  MaterialPageRoute(
                    builder: (_) =>
                        TaskLoopScreen(session: session, title: item.title),
                  ),
                );
                if (exit != null &&
                    session.taskId != item.id &&
                    context.mounted &&
                    mounted &&
                    widget.runtime == runtime) {
                  Navigator.of(context).pop();
                  await _afterLookup(session, exit);
                }
              })
            : null,
        openSource: _openSource,
      ),
    );
    if (next != null && mounted && widget.runtime == runtime) {
      await _runTask(next, retryFailed: false);
    }
  }

  Future<void> _startPlan(TaskReadPreview plan) async {
    final runtime = widget.runtime;
    final id = await runtime.confirmLocalPlan(plan);
    if (!mounted || widget.runtime != runtime) return;
    await _runTask(id, retryFailed: false);
  }

  Future<void> _continuePlan(TaskReadPreview plan) async {
    final runtime = widget.runtime;
    final id = await runtime.confirmLocalPlan(plan);
    final task = await runtime.task(id);
    if (!mounted || widget.runtime != runtime) return;
    await _onlineLookup(
      task,
      plan.confirmation.threadId,
      includePlanning: true,
    );
  }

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
                    [
                      if (state.tasks.isNotEmpty) '${state.tasks.length} 项任务',
                      if (pending > 0) '$pending 条记忆等你确认',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (state.messages.isEmpty && state.lookups.isNotEmpty)
                  _lookupButton(state),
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
                        onTap: () => _editTask(item),
                        trailing: const Icon(Icons.chevron_right),
                      )
                    else if (!state.plans.containsKey(task.id))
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
                if (state.messages.isNotEmpty && state.lookups.isNotEmpty)
                  _lookupButton(state),
                // The conversation opens on the latest reply. Keep unfinished
                // plans here so returning tomorrow doesn't require scrolling up.
                for (final task in state.tasks.reversed)
                  if (state.plans[task.id] case final plan?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _nativeTask(
                        task,
                        plan: plan,
                        online: state.online,
                        threadId: state.thread.id,
                      ),
                    ),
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
                label: !memory!.enabled
                    ? '已停止使用'
                    : !memory.usable
                    ? '来源已变化'
                    : memory.isCurrent
                    ? '已记住'
                    : memory.supersededBy != null
                    ? '已是过去'
                    : '已过期',
                success: memory.isCurrent,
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
    final preview = state.previews[id];
    final completed =
        confirmation.toolName == 'create_task' &&
            confirmation.status == 'confirmed'
        ? state.lookups.where((task) => task.id == resultId).firstOrNull
        : null;
    if (completed != null) {
      return Padding(
        key: ValueKey('agent-confirmation:$id'),
        padding: const EdgeInsets.only(top: 10),
        child: AgentDecisionStatus(
          label: '已完成「${completed.title}」',
          success: true,
          actionLabel: '查看结果',
          onAction: () => _showResults(state.thread.id, [completed]),
        ),
      );
    }
    if (confirmation.toolName == 'create_task' &&
        confirmation.status == 'running') {
      return const AgentDecisionStatus(label: '上次创建时中断了，请先查看已有任务。');
    }
    final missingSource =
        confirmation.toolName == 'create_task' && preview == null;
    final canContinue =
        preview != null && preview.labels.length > 1 && state.online;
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
                prompt: preview != null
                    ? '「${confirmation.taskTitle}」只在本机整理\n${preview.labels.join(' → ')}'
                          '${canContinue ? "\n也可以让在线服务核对结果，发送前会请你确认。" : ""}'
                    : missingSource
                    ? '有资料已无法查看，或计划缺少步骤。请重新说明要整理的内容。'
                    : _confirmationLabel(confirmation),
                confirmLabel: preview != null ? '确认并开始' : '确认执行',
                declineLabel: '先不用',
                onConfirm: preview != null
                    ? (_runningTaskId == null
                          ? () => _startPlan(preview)
                          : null)
                    : missingSource
                    ? null
                    : () => widget.runtime.confirmTool(id),
                sourceLink: preview == null
                    ? null
                    : Wrap(
                        children: [
                          if (canContinue)
                            TextButton(
                              onPressed:
                                  _handling.contains(id) ||
                                      _runningTaskId != null
                                  ? null
                                  : () => _handle(
                                      id,
                                      () => _continuePlan(preview),
                                    ),
                              child: const Text('保存计划并在线核对'),
                            ),
                          TextButton(
                            onPressed: _handling.contains(id)
                                ? null
                                : () => _handle(id, () async {
                                    await widget.runtime.confirmLocalPlan(
                                      preview,
                                    );
                                  }),
                            child: const Text('只保存计划'),
                          ),
                        ],
                      ),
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

  Future<void> _adjustPlan(AgentTask task, String threadId) async {
    _interrupt();
    _inputFocus.unfocus();
    try {
      final plan = await TaskRevision.load(widget.runtime, threadId, task.id);
      final initial = await plan.initial();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => TaskRevisionScreen(initial: initial, plan: plan),
        ),
      );
      if (mounted && saved == true) _refresh(showLatest: true);
    } catch (e) {
      if (mounted) {
        showFailure(
          context,
          e is AgentToolFailure ? const FormatException('请重新核对计划的读取范围。') : e,
        );
      }
    }
  }

  Future<void> _viewProgress(AgentTask task, String threadId) async {
    _interrupt();
    _inputFocus.unfocus();
    final step = await showModalBottomSheet<ReviewedTaskStep>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .82,
      ),
      builder: (_) => TaskResultsSheet.progress(
        runner: AgentTaskRunner(widget.runtime),
        task: task,
        threadId: threadId,
        openSource: _openSource,
      ),
    );
    if (!mounted || step == null) return;
    await _runTask(
      task.id,
      retryFailed: step.status == AgentTaskStatus.failed,
      onlyStep: step,
    );
  }

  Future<void> _onlineLookup(
    AgentTask task,
    String threadId, {
    bool includePlanning = false,
  }) async {
    final runtime = widget.runtime;
    final session = await TaskLoop.open(
      runtime,
      threadId,
      task.id,
      includePlanning: includePlanning,
    );
    if (!mounted || widget.runtime != runtime) return;
    final action = await Navigator.of(context).push<LoopExit>(
      MaterialPageRoute(
        builder: (_) => TaskLoopScreen(session: session, title: task.title),
      ),
    );
    if (!mounted || action == null || widget.runtime != runtime) return;
    await _afterLookup(session, action);
  }

  Future<void> _afterLookup(TaskLoop session, LoopExit action) async {
    final runtime = session.runtime;
    final threadId = session.threadId;
    final current = await runtime.task(session.taskId);
    if (!mounted || current.threadId != threadId || widget.runtime != runtime) {
      return;
    }
    if (current.status == AgentTaskStatus.succeeded) {
      await _showResults(threadId, [
        (id: current.id, title: current.title, finished: current.updatedAt),
      ]);
    } else if (action == LoopExit.select &&
        current.status == AgentTaskStatus.waitingForUser) {
      await _pickRecord(current, threadId, keepGoing: false);
    } else if (action == LoopExit.revise) {
      await _adjustPlan(current, threadId);
    } else {
      await _viewProgress(current, threadId);
    }
  }

  Widget _nativeTask(
    AgentTask task, {
    bool online = false,
    String? threadId,
    ({int done, int total, String next})? plan,
  }) {
    final choosing =
        plan != null &&
        task.status == AgentTaskStatus.waitingForUser &&
        task.threadId == threadId &&
        threadId != null;
    final started = plan != null && plan.done > 0;
    final paused = task.status == AgentTaskStatus.paused;
    final failed = task.status == AgentTaskStatus.failed;
    return Column(
      key: ValueKey('agent-task:${task.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${task.title} · ${_taskStatus(task.status)} · 第 ${(plan?.done ?? task.currentStep) + 1} 步',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (plan != null)
          Text(
            '已完成 ${plan.done}/${plan.total} 步 · ${failed ? "这一步" : "下一步"}：${plan.next}',
          ),
        if (choosing) const Text('找到多篇手札，选一篇后再继续。'),
        if (failed)
          Text(
            task.error?.contains('没有找到对应手札') == true
                ? '没有找到对应手札，后面的步骤还没开始。'
                : task.error?.contains('重新核对') == true
                ? '请重新核对每一步要读取的资料，再创建任务。'
                : '这一步没有完成。重试时会保留之前已完成的步骤。',
          ),
        Wrap(
          children: [
            if (choosing)
              TextButton(
                onPressed: _runningTaskId == null
                    ? () => _pickRecord(task, threadId)
                    : null,
                child: const Text('选择手札'),
              ),
            if (task.status == AgentTaskStatus.pending ||
                failed ||
                (paused && started))
              TextButton(
                onPressed: _runningTaskId != null
                    ? null
                    : () => _runTask(
                        task.id,
                        retryFailed: failed,
                        resume: paused,
                      ),
                child: Text(
                  failed
                      ? '重试'
                      : started
                      ? '继续'
                      : '运行',
                ),
              ),
            if (online &&
                plan != null &&
                threadId != null &&
                task.threadId == threadId &&
                (task.status == AgentTaskStatus.pending || paused))
              TextButton(
                onPressed:
                    _runningTaskId == null && !_handling.contains(task.id)
                    ? () =>
                          _handle(task.id, () => _onlineLookup(task, threadId))
                    : null,
                child: const Text('边查边判断'),
              ),
            if (plan != null && threadId != null && task.threadId == threadId)
              TextButton(
                onPressed: _runningTaskId == null
                    ? () => _viewProgress(task, threadId)
                    : null,
                child: const Text('查看进度'),
              ),
            if (plan != null &&
                threadId != null &&
                task.threadId == threadId &&
                (paused ||
                    failed ||
                    choosing ||
                    task.status == AgentTaskStatus.pending))
              TextButton(
                onPressed:
                    _runningTaskId == null && !_handling.contains(task.id)
                    ? () => _handle(task.id, () => _adjustPlan(task, threadId))
                    : null,
                child: const Text('调整计划'),
              ),
            if (paused && !started)
              TextButton(
                onPressed: () => _taskAction('resumeTask', task.id),
                child: const Text('恢复'),
              )
            else if (task.status == AgentTaskStatus.pending ||
                task.status == AgentTaskStatus.running ||
                (!choosing && task.status == AgentTaskStatus.waitingForUser))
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
  }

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

  Future<void> _pickRecord(
    AgentTask task,
    String threadId, {
    bool keepGoing = true,
  }) async {
    if (_runningTaskId != null) return;
    setState(() => _runningTaskId = task.id);
    try {
      final links = TaskRecordLink(widget.runtime);
      final items = await links.choices(task.id, threadId);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final picked = await showModalBottomSheet<TaskRecordChoice>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .74,
          ),
          child: SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Text(
                    items.isEmpty
                        ? '这些手札已有变化，取消任务后可以重新查找。'
                        : keepGoing
                        ? '想接着看哪一篇？'
                        : '选择手札，先停在这一步',
                    style: Theme.of(sheet).textTheme.titleLarge,
                  ),
                ),
                if (items.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Text('最近匹配的手札 · 只用于这次整理'),
                  ),
                for (final item in items)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 6,
                    ),
                    title: Text(
                      '${DateTime.fromMillisecondsSinceEpoch(item.record.occurredAt).toString().substring(0, 10)}  ${item.record.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      item.record.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(sheet, item),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(sheet),
                  child: const Text('稍后再选'),
                ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || picked == null) return;
      await links.choose(threadId, picked);
    } catch (error) {
      if (mounted) showFailure(context, error);
      return;
    } finally {
      if (mounted) setState(() => _runningTaskId = null);
    }
    if (!mounted) return;
    if (keepGoing) {
      await _runTask(task.id, retryFailed: false);
    } else {
      _refresh(showLatest: true);
    }
  }

  Future<void> _runTask(
    String taskId, {
    required bool retryFailed,
    bool resume = false,
    ReviewedTaskStep? onlyStep,
  }) async {
    if (_runningTaskId != null) return;
    setState(() => _runningTaskId = taskId);
    try {
      if (resume) await widget.runtime.resumeTask(taskId);
      final task = await AgentTaskRunner(
        widget.runtime,
      ).run(taskId, retryFailed: retryFailed, onlyStep: onlyStep);
      if (!mounted) return;
      if (task.status == AgentTaskStatus.waitingForUser &&
          task.threadId != null &&
          ModalRoute.of(context)?.isCurrent == true) {
        // Release the run lock in finally before opening the picker.
        scheduleMicrotask(() {
          if (mounted) {
            unawaited(
              _pickRecord(task, task.threadId!, keepGoing: onlyStep == null),
            );
          }
        });
      }
      if (task.status != AgentTaskStatus.succeeded) return;
      if (task.threadId case final threadId?) {
        // Resume, retry and repeat should open the exact result just produced.
        // Leave the next run independent of the lifetime of this sheet.
        if (ModalRoute.of(context)?.isCurrent == true) {
          unawaited(
            _showResults(threadId, [
              (id: task.id, title: task.title, finished: task.updatedAt),
            ]),
          );
        }
        return;
      }
      if (task.currentStep > 0) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('“${task.title}”的所有步骤都已完成。')));
      }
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
        _refresh(showLatest: true);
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
    return switch (confirmation.toolName) {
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
    final profile = widget.runtime.repository.profile;
    final contextData =
        message.provider == 'local-v1' &&
            !isUser &&
            message.status == AgentMessageStatus.done
        ? jsonDecode(message.contextJson)
        : null;
    final proposed =
        contextData is Map && contextData['profileRevision'] == profile.revision
        ? ReplyStyle.values.asNameMap()[contextData['styleRequest']]
        : null;
    final address =
        contextData is Map &&
            contextData['addressRequest'] == true &&
            contextData['profileRevision'] == profile.revision
        ? AddressRequest.parse(
            state.messages
                    .where(
                      (m) =>
                          m.id == message.replyTo &&
                          m.role == AgentMessageRole.user &&
                          m.status == AgentMessageStatus.done,
                    )
                    .firstOrNull
                    ?.text ??
                '',
          )
        : null;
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
            if (address != null && address.value != profile.address)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () =>
                            _reviewAddress(message, address, profile.revision),
                  icon: const Icon(Icons.person_outline_rounded, size: 18),
                  label: Text(address.value.isEmpty ? '核对并取消称呼' : '核对称呼'),
                ),
              ),
            if (proposed != null && proposed != profile.chatStyle)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _adjustReplies(
                          message,
                          suggestion: proposed,
                          revision: profile.revision,
                        ),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('核对偏好'),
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
                    memory.isCurrent &&
                    memory.revision == revision;
              },
            ),
            if (artifact['confirmationId'] case final String id
                when state.inlineConfirmations[id] == message.id)
              _toolAction(context, state, state.confirmations[id]!),
          ],
          if (audits.isNotEmpty && message.status == AgentMessageStatus.done)
            _auditSummary(context, audits, message),
          if (contextData is Map &&
              contextData['canRefine'] == true &&
              message.id == state.messages.lastOrNull?.id &&
              message.id != _refining &&
              !_busy)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  setState(() {
                    _dismissedClue = null;
                    _refining = message.id;
                  });
                  _inputFocus.requestFocus();
                },
                icon: const Icon(Icons.manage_search_rounded, size: 18),
                label: const Text('再给个线索'),
              ),
            ),
          if (contextData is Map && contextData['relatedMemories'] is List) ...[
            for (final (index, pointer)
                in (contextData['relatedMemories'] as List)
                    .whereType<Map>()
                    .indexed)
              if (message.citations.any(
                (c) => c.id == 'memory:${message.id}:${pointer["id"]}',
              ))
                _relatedMemory(
                  message.id,
                  pointer,
                  label: '线索 ${index + 1} · 展开核对',
                ),
          ] else if (contextData is Map &&
              contextData['relatedMemory'] is Map &&
              message.citations.isNotEmpty)
            _relatedMemory(message.id, contextData['relatedMemory'] as Map)
          else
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
                        : '这条记录已更改或不再可用',
                  ),
                ),
              ),
          if (contextData is Map &&
              contextData['verifiedMemory'] is Map &&
              message.citations.any(
                (c) => c.id == 'memory:${message.id}' && c.valid,
              ))
            _memoryTask(message.id, contextData['verifiedMemory'] as Map),
        ],
      ),
    );
  }

  void _editTask(FollowUp item) {
    _interrupt();
    _inputFocus.unfocus();
    editFollowUp(context, FollowUpStore(widget.runtime), item);
  }

  Future<void> _completeTask(FollowUp item) async {
    _interrupt();
    _inputFocus.unfocus();
    try {
      await confirmFollowUpEnd(
        context,
        FollowUpStore(widget.runtime),
        item,
        done: true,
      );
    } catch (_) {
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('待办未能更新，请重新核对。')));
    }
  }

  Widget _memoryTask(String messageId, Map pointer) {
    final memory = (
      id: pointer['id'] as String,
      revision: pointer['revision'] as int,
    );
    final draft = LocalFollowUpDraft.fromMemory(messageId, memory);
    final store = FollowUpStore(widget.runtime);
    return FutureBuilder<AgentTask?>(
      key: ValueKey(draft.operationId),
      future: _memoryTasks.putIfAbsent(
        draft.operationId,
        () => store.previousFor(draft),
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        if (snapshot.hasError) {
          return TextButton(onPressed: _refresh, child: const Text('重新查看待办'));
        }
        final task = snapshot.data;
        if (task == null) {
          return TextButton.icon(
            icon: const Icon(Icons.add_task_rounded, size: 17),
            label: const Text('记为待办'),
            onPressed: () {
              _interrupt();
              _inputFocus.unfocus();
              reviewMemoryTask(this.context, store, messageId, memory);
            },
          );
        }
        final item = FollowUp.fromTask(task);
        if (item == null) {
          final status = switch (task.status) {
            AgentTaskStatus.succeeded => '已完成',
            AgentTaskStatus.cancelled => '已取消',
            _ => '请在每日简报查看',
          };
          return Text(
            '$status · ${task.title}',
            style: Theme.of(context).textTheme.bodyMedium,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.task.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '待办 · ${item.scheduleLabel}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.edit_calendar_outlined, size: 17),
                  onPressed: () => _editTask(item),
                  label: const Text('调整待办'),
                ),
                TextButton.icon(
                  icon: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 17,
                  ),
                  onPressed: () => _completeTask(item),
                  label: const Text('完成待办'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _relatedMemory(
    String messageId,
    Map pointer, {
    String label = '展开核对',
  }) {
    final id = pointer['id'] as String;
    final revision = pointer['revision'] as int;
    final repository = widget.runtime.repository;
    final store = CompanionMemoryStore(repository.database);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(label),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: repository,
          builder: (context, _) => FutureBuilder(
            future: store.verifiedOrigin(id, revision),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              final origin = snapshot.data;
              if (origin == null) return const Text('这条记忆已更改或不再可用。');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    origin.text,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                        onPressed: () async {
                          final latest = await store.verifiedOrigin(
                            id,
                            revision,
                          );
                          if (!mounted) return;
                          if (latest == null) {
                            _refresh();
                            return;
                          }
                          final source = latest.source;
                          await _openSource(
                            source.id,
                            source.revision,
                            source.parentRevision,
                          );
                        },
                        label: Text('查看原文 · ${origin.title}'),
                      ),
                      _memoryTask(messageId, pointer),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ],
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
      if (!await _canUseReply(message) || !mounted || _busy) return;
      _appendExcerpt('「$selected」\n');
      _inputFocus.requestFocus();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<bool> _canUseReply(AgentMessage message) async {
    final turns = await widget.runtime.messages(message.threadId);
    if (!mounted || _busy) return false;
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
      return false;
    }
    return true;
  }

  Future<void> _reviewAddress(
    AgentMessage message,
    AddressRequest request,
    int revision,
  ) async {
    final repository = widget.runtime.repository;
    final previous = repository.profile;
    if (previous.revision != revision) {
      _refresh();
      return;
    }
    final selected = await showDialog<String>(
      context: context,
      builder: (_) =>
          _AddressReview(current: previous.address, suggested: request.value),
    );
    if (!mounted ||
        selected == null ||
        selected == previous.address ||
        _busy ||
        repository != widget.runtime.repository) {
      return;
    }
    await _savePreference(
      message,
      previous,
      previous.copyWith(address: selected),
      selected.isEmpty ? '已取消称呼' : '下次聊天会叫你「$selected」',
    );
  }

  Future<void> _adjustReplies(
    AgentMessage message, {
    ReplyStyle? suggestion,
    int? revision,
  }) async {
    final repository = widget.runtime.repository;
    final previous = repository.profile;
    if (revision != null && revision != previous.revision) {
      _refresh();
      return;
    }
    var next = suggestion ?? previous.chatStyle;
    const labels = {
      ReplyStyle.automatic: '自动',
      ReplyStyle.concise: '简短',
      ReplyStyle.detailed: '详细',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ToolConfirmation(
        title: '日常回复的详略',
        icon: Icons.tune_rounded,
        confirm: '保存偏好',
        body: StatefulBuilder(
          builder: (context, rebuild) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '目前为「${labels[previous.chatStyle]}」。保存后从下次日常对话生效。围绕指定记录的对话保持原样。',
              ),
              RadioGroup<ReplyStyle>(
                groupValue: next,
                onChanged: (value) {
                  if (value != null) rebuild(() => next = value);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final option in labels.entries)
                      RadioListTile<ReplyStyle>(
                        contentPadding: EdgeInsets.zero,
                        value: option.key,
                        title: Text(option.value),
                      ),
                  ],
                ),
              ),
              const Text('偏好保存在这台手机上，在线回复时会发给对话服务。选「自动」可取消指定。'),
            ],
          ),
        ),
      ),
    );
    if (!mounted ||
        confirmed != true ||
        _busy ||
        next == previous.chatStyle ||
        repository != widget.runtime.repository) {
      return;
    }
    await _savePreference(
      message,
      previous,
      previous.copyWith(chatStyle: next),
      '日常回复已设为「${labels[next]}」',
    );
  }

  Future<void> _savePreference(
    AgentMessage message,
    PersonalProfile previous,
    PersonalProfile next,
    String notice,
  ) async {
    final repository = widget.runtime.repository;
    try {
      if (!await _canUseReply(message) ||
          !mounted ||
          _busy ||
          repository != widget.runtime.repository) {
        return;
      }
      await repository.saveProfile(next, expectedRevision: previous.revision);
      if (!mounted || repository != widget.runtime.repository) return;
      _refresh();
      final savedRevision = previous.revision + 1;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(notice),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () async {
              if (!mounted || repository != widget.runtime.repository) return;
              try {
                await repository.saveProfile(
                  previous,
                  expectedRevision: savedRevision,
                );
                if (mounted && repository == widget.runtime.repository) {
                  _refresh();
                }
              } on ProfileChanged {
                if (mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已保留你后来修改的设置。')));
                }
              } catch (error) {
                if (mounted) showFailure(context, error);
              }
            },
          ),
        ),
      );
    } on ProfileChanged catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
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
                IconButton(
                  key: ValueKey('agent-reply-style:${message.id}'),
                  tooltip: '调整日常回复',
                  onPressed: _busy ? null : () => _adjustReplies(message),
                  icon: const Icon(Icons.tune_rounded, size: 19),
                  color: context.tianlai.signal,
                ),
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

  Future<void> _read(AgentMessage message, {bool onDevice = false}) async {
    if (_voice.activeMessageId == message.id) {
      await _voice.stop();
      return;
    }
    if (message.citations.isNotEmpty) {
      final epoch = _speechEpoch;
      if (!await _canUseReply(message) || epoch != _speechEpoch || !mounted) {
        return;
      }
    }
    await _voice.toggle(
      message.id,
      message.text,
      localOnly: onDevice || message.provider == 'local-v1',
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
            onPressed: () => _read(message),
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
          if (_voice.failedMessageId == message.id) ...[
            Semantics(liveRegion: true, child: Text(_voice.failure!)),
            if (_voice.offerLocalReading)
              TextButton.icon(
                onPressed: () => _read(message, onDevice: true),
                icon: const Icon(Icons.phone_android_rounded, size: 18),
                label: const Text('用手机重读'),
              ),
          ],
        ],
      );
    },
  );

  String _serviceName(String? provider) => switch (provider) {
    'MiniMax' => 'MiniMax',
    'DeepSeek' => 'DeepSeek',
    _ => '在线服务',
  };

  // Only describe the reply the person can see. Old diagnostic fields can
  // contain server text, private snippets or names of internal operations.
  Widget _auditSummary(
    BuildContext context,
    List<AgentRunAudit> audits,
    AgentMessage message,
  ) {
    final local = message.provider == 'local-v1';
    final service = _serviceName(message.provider);
    final triedOnline = audits.any(
      (a) =>
          a.scope == 'request' &&
          a.provider != 'local-v1' &&
          a.status == 'failed',
    );
    final failedStep = audits.any(
      (a) => a.scope == 'tool' && a.status == 'failed',
    );
    final switched = audits.any(
      (a) =>
          a.scope == 'request' &&
          a.provider == message.provider &&
          a.status == 'succeeded' &&
          a.fallbackReason != null,
    );
    final outOfCredit = audits.any(
      (a) =>
          a.scope == 'request' &&
          a.provider == 'local-v1' &&
          a.fallbackReason == '在线服务额度不足',
    );
    final title = local
        ? (triedOnline
              ? (outOfCredit ? '在线服务额度不足 · 已改用本机' : '在线回复未完成 · 已改用本机')
              : '在本机处理')
        : '由 $service 回复';
    final selection = local
        ? null
        : jsonDecode(message.contextJson)['selection'];
    final details = [
      if (local && triedOnline)
        '之前的在线服务可能已收到问题。这次结果来自手机里的资料。'
      else if (local)
        '这次没有把问题发给在线对话服务。'
      else if (switched)
        '这次经你同意，改由 $service 回复。下次需要更换服务时会再问你。'
      else
        '这次问题和相关资料由 $service 处理。',
      if (selection is Map) ...[
        if (selection['memoryCount'] case final int count when count > 0)
          switch (selection['reason']) {
            'history' => '为了回顾过去，选了 $count 条你确认过的记忆供参考。',
            'record' => '从这篇记录中选了 $count 条你确认过的记忆供参考。',
            'continuation' => '为了接着上次的话题，选了 $count 条记忆供参考。',
            _ => '选了 $count 条和问题相关的记忆供参考。',
          },
        if (selection['style'] case 'concise' || 'detailed')
          '${selection['once'] == true ? "这次你希望" : "你平时偏好"}${selection['style'] == "concise" ? "简短回答" : "详细说明"}。',
      ],
      if (!local || triedOnline) '在线服务可能收费，实际费用请查看服务商账单。',
      if (failedStep) '有一步没能完成，请核对结果后再继续。',
      if (message.citations.isNotEmpty) '可在下方查看仍然可用的记录。',
    ];
    return ExpansionTile(
      key: ValueKey('agent-audit:${audits.last.messageId}'),
      tilePadding: EdgeInsets.zero,
      minTileHeight: 48,
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      expandedAlignment: Alignment.centerLeft,
      title: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
      ),
      children: [
        Text(details.join('\n'), style: Theme.of(context).textTheme.bodyMedium),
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
    AgentMessageStatus.waiting => '等待回复',
    AgentMessageStatus.processing => '正在准备回复',
    AgentMessageStatus.failed => '这次没能回复，点「重试」再试一次',
    AgentMessageStatus.cancelled => '已停止回复',
    AgentMessageStatus.done => null,
  };
}
