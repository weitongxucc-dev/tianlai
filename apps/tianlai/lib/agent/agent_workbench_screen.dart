import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../records/record_detail.dart';
import '../records/blue_hour.dart';
import '../ui/app_theme.dart';
import '../ai/ai_config_device.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_runtime.dart';
import 'agent_task_runner.dart';
import 'a2ui_workbench_region.dart';

/// Agent 的连续工作台。它只消费本地 runtime 已落盘的会话、来源、任务和
/// 记忆提议，模型和外部连接器由 runtime 之外的适配层接入。
class AgentWorkbenchScreen extends StatefulWidget {
  const AgentWorkbenchScreen({super.key, required this.runtime});

  final AgentRuntime runtime;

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
    required this.audits,
    required this.providerStatus,
  });

  final AgentThread thread;
  final List<AgentMessage> messages;
  final List<AgentTask> tasks;
  final List<AgentMemoryProposal> proposals;
  final List<AgentToolConfirmation> confirmations;
  final Map<String, List<AgentRunAudit>> audits;
  final String providerStatus;
}

class _AgentWorkbenchScreenState extends State<AgentWorkbenchScreen> {
  late Future<_AgentWorkbenchState> _state;
  final _input = TextEditingController();
  bool _busy = false;
  AgentInputType _inputType = AgentInputType.text;
  AgentCancellationToken? _cancellation;
  String _streamText = '';

  @override
  void initState() {
    super.initState();
    _state = _load();
  }

  @override
  void dispose() {
    _input.dispose();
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
    final config = await AiConfigDevice.read();
    final providerStatus = config.deepseekConfigured
        ? 'DeepSeek 已配置 · 网络请求'
        : '本地模式 · 离线可用';
    return _AgentWorkbenchState(
      thread: thread,
      messages: messages,
      tasks: await widget.runtime.tasks(includeFinished: false),
      proposals: await widget.runtime.memoryProposals(
        status: AgentMemoryProposalStatus.pending,
      ),
      confirmations: await widget.runtime.toolConfirmations(pendingOnly: true),
      audits: auditsByMessage,
      providerStatus: providerStatus,
    );
  }

  void _refresh() {
    final next = _load();
    setState(() {
      _state = next;
    });
  }

  Future<void> _send() async {
    if (_busy || _input.text.trim().isEmpty) return;
    final text = _input.text;
    _input.clear();
    final cancellation = AgentCancellationToken();
    setState(() {
      _busy = true;
      _streamText = '';
      _cancellation = cancellation;
    });
    try {
      final state = await _state;
      final messageId = await widget.runtime.send(
        state.thread.id,
        text,
        inputType: _inputType,
      );
      _inputType = AgentInputType.text;
      await widget.runtime.answer(
        messageId,
        stream: true,
        cancellation: cancellation,
        onDelta: (delta) {
          if (mounted) setState(() => _streamText += delta);
        },
      );
      if (mounted) _refresh();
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
        });
      }
    }
  }

  Future<void> _confirm(AgentMemoryProposal proposal) async {
    try {
      await widget.runtime.confirmMemory(proposal.id);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _retryMessage(String messageId) async {
    if (_busy) return;
    final cancellation = AgentCancellationToken();
    setState(() {
      _busy = true;
      _streamText = '';
      _cancellation = cancellation;
    });
    try {
      await widget.runtime.answer(
        messageId,
        stream: true,
        cancellation: cancellation,
        onDelta: (delta) {
          if (mounted) setState(() => _streamText += delta);
        },
      );
      if (mounted) _refresh();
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
        });
      }
    }
  }

  Future<void> _reject(AgentMemoryProposal proposal) async {
    try {
      await widget.runtime.rejectMemory(proposal.id);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) =>
      recordsBlueHourPage(context, _buildScaffold(context));

  Widget _buildScaffold(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('陪伴'),
      actions: [
        IconButton(
          tooltip: '重新读取工作台',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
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
        return Column(
          children: [
            Expanded(child: _content(snapshot.requireData)),
            _composer(),
          ],
        );
      },
    ),
  );

  Widget _content(_AgentWorkbenchState state) {
    final text = Theme.of(context).textTheme;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PERSONAL AGENT',
                  style: text.labelSmall?.copyWith(
                    color: context.tianlai.accentText,
                  ),
                ),
                const SizedBox(height: 6),
                Text('持续对话工作台', style: text.headlineLarge),
                const SizedBox(height: 10),
                Text('本地资料 · 来源可核对 · 记忆由你确认', style: text.bodySmall),
                const SizedBox(height: 4),
                Text(
                  state.providerStatus,
                  key: const Key('agent-offline-status'),
                  style: text.labelSmall?.copyWith(
                    color: context.tianlai.signal,
                  ),
                ),
                const SizedBox(height: 14),
                TianlaiRule(),
                const SizedBox(height: 10),
                Text(
                  '会话已恢复 · 任务 ${state.tasks.length} · 待确认记忆 ${state.proposals.length}',
                  style: text.labelSmall,
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
          sliver: SliverToBoxAdapter(
            child:
                state.tasks.isEmpty &&
                    state.proposals.isEmpty &&
                    state.confirmations.isEmpty
                ? A2uiWorkbenchRegion(
                    tasks: state.tasks,
                    proposals: state.proposals,
                    onAction: _onA2uiAction,
                  )
                : _nativeRuntimeRegion(state),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 30),
          sliver: SliverList.builder(
            itemCount: state.messages.length + (_streamText.isEmpty ? 0 : 1),
            itemBuilder: (context, index) {
              if (index == state.messages.length) {
                return _streamingMessage();
              }
              final message = state.messages[index];
              final audits = message.role == AgentMessageRole.assistant
                  ? state.audits[message.id] ?? const []
                  : const <AgentRunAudit>[];
              return _message(message, audits);
            },
          ),
        ),
      ],
    );
  }

  Future<void> _onA2uiAction(String name, Map<String, dynamic> context) async {
    final proposalId = context['proposalId'];
    if (proposalId is String) {
      final proposal = (await _state).proposals
          .where((item) => item.id == proposalId)
          .firstOrNull;
      if (proposal == null) return;
      if (name == 'confirmMemory') {
        await _confirm(proposal);
      } else if (name == 'rejectMemory') {
        await _reject(proposal);
      }
      return;
    }
    final taskId = context['taskId'];
    if (taskId is! String) return;
    if (name == 'pauseTask') {
      await widget.runtime.pauseTask(taskId);
    } else if (name == 'resumeTask') {
      await widget.runtime.resumeTask(taskId);
    } else if (name == 'cancelTask') {
      await widget.runtime.cancelTask(taskId);
    } else {
      return;
    }
    if (mounted) _refresh();
  }

  Widget _nativeRuntimeRegion(_AgentWorkbenchState state) => Column(
    key: const Key('agent-runtime-region'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (state.tasks.isNotEmpty) ...[
        Text('进行中的任务', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final task in state.tasks) ...[
          _nativeTask(task),
          const SizedBox(height: 10),
          TianlaiRule(),
        ],
      ],
      if (state.proposals.isNotEmpty) ...[
        if (state.tasks.isNotEmpty) const SizedBox(height: 16),
        Text('待确认记忆', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final proposal in state.proposals) ...[
          Text(
            proposal.text,
            key: ValueKey('agent-memory:${proposal.id}'),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () => _confirm(proposal),
                child: const Text('确认记住'),
              ),
              TextButton(
                onPressed: () => _reject(proposal),
                child: const Text('暂不记住'),
              ),
            ],
          ),
          TianlaiRule(),
        ],
      ],
      if (state.confirmations.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text('待确认操作', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final confirmation in state.confirmations) ...[
          Text(
            _confirmationLabel(confirmation),
            key: ValueKey('agent-confirmation:${confirmation.id}'),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () => _confirmTool(confirmation),
                child: const Text('确认执行'),
              ),
              TextButton(
                onPressed: () => _rejectTool(confirmation),
                child: const Text('拒绝'),
              ),
            ],
          ),
          TianlaiRule(),
        ],
      ],
    ],
  );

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
    try {
      await AgentTaskRunner(widget.runtime).run(taskId);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _confirmTool(AgentToolConfirmation confirmation) async {
    try {
      await widget.runtime.confirmTool(confirmation.id);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _rejectTool(AgentToolConfirmation confirmation) async {
    try {
      await widget.runtime.rejectTool(confirmation.id);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  String _confirmationLabel(AgentToolConfirmation confirmation) =>
      switch (confirmation.toolName) {
        'create_task' => 'Agent 请求创建应用内任务',
        'propose_memory' => 'Agent 请求提出一条记忆候选',
        _ => 'Agent 请求执行 ${confirmation.toolName}',
      };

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

  Widget _message(AgentMessage message, List<AgentRunAudit> audits) {
    final isUser = message.role == AgentMessageRole.user;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isUser ? '你' : 'Agent',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: isUser
                  ? context.tianlai.muted
                  : context.tianlai.accentText,
            ),
          ),
          const SizedBox(height: 5),
          Text(message.text, style: Theme.of(context).textTheme.bodyLarge),
          if (message.role == AgentMessageRole.user &&
              (message.status == AgentMessageStatus.failed ||
                  message.status == AgentMessageStatus.cancelled))
            TextButton(
              key: ValueKey('agent-retry:${message.id}'),
              onPressed: () => _retryMessage(message.id),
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
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RecordDetail(
                            repository: widget.runtime.repository,
                            entryId: citation.sourceId,
                          ),
                        ),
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
          TianlaiRule(),
        ],
      ),
    );
  }

  Widget _streamingMessage() => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Agent · 正在生成',
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: context.tianlai.accentText),
        ),
        const SizedBox(height: 5),
        Text(_streamText, style: Theme.of(context).textTheme.bodyLarge),
        TianlaiRule(),
      ],
    ),
  );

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

  Widget _composer() => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              enabled: !_busy,
              minLines: 1,
              maxLines: 4,
              onChanged: (_) => _inputType = AgentInputType.text,
              onSubmitted: (_) => _send(),
              decoration: const InputDecoration(hintText: '继续告诉 Agent 一件事'),
            ),
          ),
          IconButton(
            tooltip: '语音输入',
            onPressed: _busy ? null : _dictate,
            icon: const Icon(Icons.mic_none),
          ),
          IconButton(
            tooltip: '图片输入暂未接入 Agent',
            onPressed: null,
            icon: const Icon(Icons.image_outlined),
          ),
          IconButton(
            tooltip: '文件输入暂未接入 Agent',
            onPressed: null,
            icon: const Icon(Icons.attach_file),
          ),
          if (_busy)
            IconButton(
              tooltip: '取消回复',
              onPressed: () => _cancellation?.cancelled = true,
              icon: const Icon(Icons.stop_circle_outlined),
            ),
          IconButton(
            tooltip: '发送',
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.arrow_upward),
          ),
        ],
      ),
    ),
  );

  Future<void> _dictate() async {
    try {
      final granted = await const MethodChannel(
        'app.yanzhen.tianlai/recording',
      ).invokeMethod<bool>('requestPermission');
      if (granted != true) {
        throw const FormatException('未获麦克风权限，仍可键入文字。');
      }
      final value = await const MethodChannel(
        'app.yanzhen.tianlai/local_speech',
      ).invokeMethod<String>('dictate');
      if (!mounted || value == null || value.trim().isEmpty) return;
      _input
        ..text = '${_input.text}$value'
        ..selection = TextSelection.collapsed(offset: _input.text.length);
      setState(() => _inputType = AgentInputType.voice);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  String? _messageStatus(AgentMessageStatus status) => switch (status) {
    AgentMessageStatus.waiting => '等待本地处理',
    AgentMessageStatus.processing => '正在查找本地资料',
    AgentMessageStatus.failed => '处理失败，可重新发送',
    AgentMessageStatus.done || AgentMessageStatus.cancelled => null,
  };
}
