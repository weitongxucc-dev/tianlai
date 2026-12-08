import 'package:flutter/material.dart';

import '../records/record_detail.dart';
import '../companion/companion_memory.dart';
import '../companion/companion_scenes.dart';
import '../ui/app_theme.dart';
import 'agent_companion_controls.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_runtime.dart';
import 'agent_task_runner.dart';

/// Agent 的连续工作台。它只消费本地 runtime 已落盘的会话、来源、任务和
/// 记忆提议，模型和外部连接器由 runtime 之外的适配层接入。
class AgentWorkbenchScreen extends StatefulWidget {
  const AgentWorkbenchScreen({
    super.key,
    required this.runtime,
    this.initialDraft = '',
    this.initialInputType = AgentInputType.text,
    this.onDraftChanged,
    this.sendInitialDraft = false,
    this.scene,
    this.sceneEndDay,
  });

  final AgentRuntime runtime;
  final String initialDraft;
  final AgentInputType initialInputType;
  final void Function(String text, AgentInputType type)? onDraftChanged;
  final bool sendInitialDraft;
  final CompanionScene? scene;
  final DateTime? sceneEndDay;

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
    required this.memories,
    required this.proposalSources,
    required this.audits,
    required this.providerStatus,
  });

  final AgentThread thread;
  final List<AgentMessage> messages;
  final List<AgentTask> tasks;
  final List<AgentMemoryProposal> proposals;
  final List<AgentToolConfirmation> confirmations;
  final Map<String, CompanionMemory> memories;
  final Map<String, AgentRecordResult> proposalSources;
  final Map<String, List<AgentRunAudit>> audits;
  final String providerStatus;
}

class _AgentWorkbenchScreenState extends State<AgentWorkbenchScreen> {
  late Future<_AgentWorkbenchState> _state;
  late final _input = TextEditingController(text: widget.initialDraft);
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  final _handling = <String>{};
  String? _runningTaskId;
  bool _busy = false;
  bool _showLatestAfterLoad = false;
  AgentInputType _inputType = AgentInputType.text;
  AgentCancellationToken? _cancellation;
  String _streamText = '';

  @override
  void initState() {
    super.initState();
    _inputType = widget.initialInputType;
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
    widget.runtime.repository.removeListener(_refresh);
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
    return _AgentWorkbenchState(
      thread: thread,
      messages: messages,
      tasks: await widget.runtime.tasks(includeFinished: false),
      proposals: proposals,
      proposalSources: proposalSources,
      confirmations: await widget.runtime.toolConfirmations(),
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
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _draftChanged() => widget.onDraftChanged?.call(_input.text, _inputType);

  bool get _nearLatest =>
      !_scroll.hasClients || _scroll.position.extentAfter < 100;

  Future<void> _reply({String? messageId}) async {
    final draft = _input.text;
    if (_busy || (messageId == null && draft.trim().isEmpty)) return;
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
      await widget.runtime.answer(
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
      if (mounted) _refresh(showLatest: _nearLatest);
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
      title: Row(
        children: [
          AgentOrb(size: 24, phase: _phase),
          const SizedBox(width: 8),
          Flexible(
            child: Semantics(
              liveRegion: _phase != AgentOrbPhase.idle,
              child: Text(_phase == AgentOrbPhase.idle ? '陪伴' : _phase.label),
            ),
          ),
        ],
      ),
      actions: [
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
            Expanded(child: _content(context, state)),
            AgentComposer(
              controller: _input,
              focusNode: _inputFocus,
              onChanged: (_) {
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
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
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
                  for (final task in state.tasks) _nativeTask(task),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          sliver: SliverList.builder(
            itemCount: state.messages.length,
            itemBuilder: (context, index) {
              final message = state.messages[index];
              final audits = message.role == AgentMessageRole.assistant
                  ? state.audits[message.id] ?? const []
                  : const <AgentRunAudit>[];
              return _message(context, message, audits);
            },
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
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
                for (final confirmation in state.confirmations.reversed)
                  if (confirmation.status == 'pending' ||
                      confirmation.status == 'confirmed' ||
                      confirmation.status == 'reverted')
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
    final isTask = confirmation.toolName == 'create_task';
    final canUndo =
        confirmation.status == 'confirmed' &&
        (isTask
            ? state.tasks.any(
                (task) =>
                    task.id == resultId &&
                    task.currentStep == 0 &&
                    (task.status == AgentTaskStatus.pending ||
                        task.status == AgentTaskStatus.paused),
              )
            : state.proposals.any(
                (proposal) =>
                    proposal.id == resultId &&
                    (proposal.status == AgentMemoryProposalStatus.pending ||
                        proposal.status == AgentMemoryProposalStatus.rejected),
              ));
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
                label: confirmation.status == 'reverted'
                    ? '已撤销'
                    : isTask
                    ? '已创建任务'
                    : '已提出记忆候选',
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
      Wrap(
        children: [
          if (task.status == AgentTaskStatus.pending ||
              task.status == AgentTaskStatus.failed)
            TextButton(
              onPressed: () => _runTask(task.id),
              child: Text(task.status == AgentTaskStatus.failed ? '重试' : '运行'),
            ),
          if (task.status == AgentTaskStatus.paused)
            TextButton(
              onPressed: () => _taskAction('resumeTask', task.id),
              child: const Text('恢复'),
            )
          else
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

  Future<void> _runTask(String taskId) async {
    if (_runningTaskId != null) return;
    setState(() => _runningTaskId = taskId);
    try {
      await AgentTaskRunner(widget.runtime).run(taskId);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) {
        setState(() => _runningTaskId = null);
        _refresh();
      }
    }
  }

  String _confirmationLabel(AgentToolConfirmation confirmation) {
    final title = confirmation.taskTitle;
    return switch (confirmation.toolName) {
      'create_task' => title == null ? '要为这件事建一个任务吗？' : '要创建「$title」这个任务吗？',
      'propose_memory' => '要把这条内容放到记忆里等你确认吗？',
      _ => '要执行 ${confirmation.toolName} 吗？',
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

  Widget _message(
    BuildContext context,
    AgentMessage message,
    List<AgentRunAudit> audits,
  ) {
    final isUser = message.role == AgentMessageRole.user;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (isUser)
            Semantics(
              label: '你',
              child: FractionallySizedBox(
                widthFactor: .88,
                alignment: Alignment.centerRight,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.tianlai.accent,
                      borderRadius: TianlaiRadii.feature,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        message.text,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: context.tianlai.onAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            Semantics(
              label: '陪伴回复',
              child: SelectableText(
                message.text,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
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
          if (audits.isNotEmpty) _auditSummary(audits),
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

  Future<void> _openSource(String id, int revision, int? parentRevision) async {
    try {
      final source = await widget.runtime.getRecord(id);
      if (!mounted) return;
      if (source?.revision != revision ||
          source?.parentRevision != parentRevision) {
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

  Widget _auditSummary(List<AgentRunAudit> audits) {
    final latest = audits.last;
    final status = switch (latest.status) {
      'processing' => '处理中',
      'succeeded' => '已完成',
      'waiting_for_confirmation' => '等待确认',
      'cancelled' => '已取消',
      'failed' => '失败',
      _ => latest.status,
    };
    final budget = latest.outputBudget > 0
        ? '输出 ${latest.outputChars}/${latest.outputBudget}'
        : '输出 ${latest.outputChars}';
    final summary = [
      '审计：$status',
      latest.provider,
      '重试 ${latest.retryCount} 次',
      if (latest.durationMs != null) '${latest.durationMs} ms',
      '输入 ${latest.inputChars}/${latest.inputBudget}',
      budget,
      if (audits.length > 1)
        '工具 ${audits.where((item) => item.scope == 'tool').length} 次',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        summary,
        key: ValueKey('agent-audit:${latest.messageId}'),
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
      ),
    );
  }

  Future<void> _dictate() async {
    final value = await openAgentVoice(context);
    if (!mounted || value == null) return;
    if (value.isEmpty) {
      _inputFocus.requestFocus();
      return;
    }
    _input
      ..text = value
      ..selection = TextSelection.collapsed(offset: value.length);
    _inputType = AgentInputType.voice;
    _draftChanged();
  }

  String? _messageStatus(AgentMessageStatus status) => switch (status) {
    AgentMessageStatus.waiting => '等待本地处理',
    AgentMessageStatus.processing => '正在查找本地资料',
    AgentMessageStatus.failed => '处理失败，可重新发送',
    AgentMessageStatus.done || AgentMessageStatus.cancelled => null,
  };
}
