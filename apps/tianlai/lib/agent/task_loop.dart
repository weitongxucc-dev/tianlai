import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_loop.dart';
import 'agent_provider.dart';
import 'agent_runtime.dart';
import 'agent_task_runner.dart';
import 'agent_tools.dart';
import 'task_read_preview.dart';
import 'loop_decision.dart';
import 'loop_evidence.dart';

enum LoopStop { answered, question, incomplete, selection, failed, budget }

typedef TaskLoopResult = ({
  LoopStop stop,
  String text,
  List<({int step, String quote})> citations,
});

typedef _View = ({
  List<Map<String, Object?>> observations,
  List<int> remaining,
  ReviewedTaskStep? next,
  List<AgentTaskStep> steps,
});

/// One user-approved visit to a saved read-only plan. The task owns progress;
/// the short-lived session owns consent, the model destination and the budget.
final class TaskLoop {
  TaskLoop._(
    this.runtime,
    this.threadId,
    this.taskId,
    this.provider,
    this._plan,
    this.labels,
  );

  static const maxCalls = 6;
  static const _stale = RecordConflict('任务或资料已变化，请回到对话重新核对。');
  final AgentRuntime runtime;
  final String threadId, taskId;
  final AgentProvider provider;
  final List<AgentTaskStep> _plan;
  final List<String> labels;
  final _cancel = AgentCancellationToken();
  int _calls = 0;
  int get callsLeft => maxCalls - _calls;
  bool _running = false;
  String? _baseline;
  late final _runner = AgentTaskRunner(runtime);

  static Future<TaskLoop> open(
    AgentRuntime runtime,
    String threadId,
    String taskId,
  ) async {
    await AgentRuntime.checkTaskScope(runtime.database, threadId);
    final task = await runtime.task(taskId);
    if (task.threadId != threadId ||
        !const {
          AgentTaskStatus.pending,
          AgentTaskStatus.paused,
          AgentTaskStatus.succeeded,
        }.contains(task.status)) {
      throw _stale;
    }
    final steps = await runtime.taskSteps(taskId);
    if (steps.length < 2 || steps.any((s) => s.inputJson == null)) throw _stale;
    final inputs = [
      for (final step in steps)
        jsonDecode(step.inputJson!) as Map<String, Object?>,
    ];
    AgentToolRegistry.validatePlan(inputs);
    final configured = await runtime.planProvider();
    // Consent for this request is bound to a single destination.
    final provider = configured is FallbackAgentProvider
        ? configured.primary
        : configured;
    if (!provider.configured) throw const RecordConflict('在线服务暂不可用，仍可在本机继续。');
    return TaskLoop._(runtime, threadId, taskId, provider, steps, [
      for (final input in inputs)
        await describeTaskRead(runtime.database, input, []),
    ]);
  }

  void cancel() => _cancel.cancelled = true;

  void _active() {
    if (_cancel.cancelled) throw const AgentProviderCancelled();
  }

  Future<_View> _view() async {
    _active();
    final steps = await runtime.taskSteps(taskId);
    if (steps.length != _plan.length) throw _stale;
    for (final (i, s) in steps.indexed) {
      if (s.id != _plan[i].id ||
          s.inputJson != _plan[i].inputJson ||
          s.position != i) {
        throw _stale;
      }
    }
    final progress = await _runner.progress(threadId, taskId);
    if (progress == null ||
        !listEquals(steps, await runtime.taskSteps(taskId))) {
      throw _stale;
    }
    final task = await runtime.task(taskId);
    final observations = <Map<String, Object?>>[];
    final remaining = <int>[];
    for (final (i, s) in progress.steps.indexed) {
      if (s.status == AgentTaskStepStatus.succeeded) {
        final item = LoopEvidence.observe(
          i + 1,
          s.result?.data,
          recordDates: {
            for (final record
                in s.result?.sources ?? const <AgentRecordResult>[])
              record.id: DateTime.fromMillisecondsSinceEpoch(record.occurredAt),
          },
        );
        if (item['state'] == 'unavailable') throw _stale;
        observations.add(item);
      } else {
        remaining.add(i + 1);
      }
    }
    if (task.threadId != threadId ||
        (remaining.isEmpty
            ? task.status != AgentTaskStatus.succeeded
            : progress.next == null || progress.next!.status != task.status)) {
      throw _stale;
    }
    _active();
    return (
      observations: observations,
      remaining: remaining,
      next: progress.next,
      steps: steps,
    );
  }

  static String _fingerprint(_View v) => jsonEncode([
    v.observations,
    v.next?.status.name,
    for (final step in v.steps)
      [step.id, step.updatedAt.millisecondsSinceEpoch, step.status.name],
  ]);

  static TaskLoopResult _stop(LoopStop stop, String text) =>
      (stop: stop, text: text, citations: const []);
  static TaskLoopResult _limit() =>
      _stop(LoopStop.budget, '本次在线判断已到上限，已查到的内容可以在对话里查看。');

  Future<TaskLoopResult?> _advance(_View view) async {
    final step = view.next;
    if (step == null) throw _stale;
    _active();
    final task = await _runner.run(taskId, onlyStep: step);
    _active();
    if (task.status == AgentTaskStatus.waitingForUser) {
      return _stop(LoopStop.selection, '找到多篇手札。请回到对话选定一篇，再继续。');
    }
    if (task.status == AgentTaskStatus.failed) {
      return _stop(LoopStop.failed, '有一步没查到所需的资料。可以回到对话调整计划或重试。');
    }
    final after = await _view();
    if (after.remaining.length != view.remaining.length - 1 ||
        !listEquals(
          after.observations
              .take(view.observations.length)
              .map(jsonEncode)
              .toList(),
          view.observations.map(jsonEncode).toList(),
        )) {
      throw _stale;
    }
    _baseline = _fingerprint(after);
    return null;
  }

  /// Re-read sources after each asynchronous model response. No text from a
  /// saved result, another thread or a stale response becomes the next action.
  Future<TaskLoopResult> run(
    String goal, {
    void Function(int done, int total)? onProgress,
  }) async {
    if (_running || goal.trim().isEmpty) {
      throw const RecordConflict('请先说明这次想弄清什么。');
    }
    if (callsLeft == 0) return _limit();
    _running = true;
    try {
      final initial = await _view();
      if (_baseline == null
          ? !listEquals(_plan, initial.steps)
          : _baseline != _fingerprint(initial)) {
        throw _stale;
      }
      _baseline = _fingerprint(initial);
      // The first read is already reviewed by the person. Avoid a paid model
      // round with no observations. A resumed task starts with its evidence.
      if (initial.observations.isEmpty) {
        final stopped = await _advance(initial);
        if (stopped != null) return stopped;
      }
      return await AgentLoop.run<LoopDecision, TaskLoopResult>(
        maxRounds: callsLeft,
        cancelled: () => _cancel.cancelled,
        exhausted: _limit,
        decide: (round) async {
          final view = await _view();
          if (_baseline != _fingerprint(view)) throw _stale;
          onProgress?.call(view.observations.length, view.steps.length);
          _active();
          _calls++;
          return LoopDecision.decide(
            provider: provider,
            goal: goal.trim(),
            observations: view.observations,
            remaining: view.remaining,
            remainingTools: {
              for (final n in view.remaining)
                n: jsonDecode(view.steps[n - 1].inputJson!)['tool'] as String,
            },
            cancellation: _cancel,
          );
        },
        act: (decision, round) async {
          final view = await _view();
          if (_fingerprint(view) != _baseline) throw _stale;
          if (decision.citations.any(
            (c) => !LoopEvidence.supports(view.observations, c.step, c.quote),
          )) {
            return _stop(LoopStop.incomplete, '没有在可用资料里核对到这段引文。请查看已经查到的资料。');
          }
          switch (decision.action) {
            case LoopAction.next:
              if (callsLeft == 0) return _limit();
              return _advance(view);
            case LoopAction.ask:
              if (callsLeft == 0) return _limit();
              return _stop(LoopStop.question, decision.text);
            case LoopAction.partial:
            case LoopAction.finish:
              return (
                stop: decision.action == LoopAction.finish
                    ? LoopStop.answered
                    : LoopStop.incomplete,
                text: decision.text,
                citations: decision.citations,
              );
          }
        },
      );
    } finally {
      _running = false;
    }
  }
}
