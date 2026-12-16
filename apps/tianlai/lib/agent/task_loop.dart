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
import 'loop_review.dart';
import 'task_revision.dart';
import 'task_planning.dart';

typedef _Change = ({TaskRevision revision, TaskRemainder draft});

enum LoopStop {
  revision,
  answered,
  question,
  incomplete,
  selection,
  failed,
  budget,
}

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
    this._taskId,
    this.provider,
    this._plan,
    this.labels,
    this.originalGoal,
    this._calls,
  );

  static const maxCalls = AgentLoop.maxModelCalls;
  static const _stale = RecordConflict('任务或资料已变化，请回到对话重新核对。');
  final AgentRuntime runtime;
  final String threadId;
  final String? originalGoal;
  String _taskId;
  String get taskId => _taskId;
  bool get proposingExtra => _suggestion?.revision.completed == true;
  final AgentProvider provider;
  List<AgentTaskStep> _plan;
  List<String> labels;
  final changes = <String>[];
  bool get alreadyRead =>
      _plan.every((s) => s.status == AgentTaskStepStatus.succeeded);
  _Change? _suggestion;
  List<String> get proposed => _suggestion?.draft.labels ?? const [];
  final _cancel = AgentCancellationToken();
  int _calls;
  int get callsLeft => (maxCalls - _calls).clamp(0, maxCalls);
  bool _running = false;
  String? _baseline;
  TaskLoopResult? _deliverable;

  Future<void> verifyDelivery(TaskLoopResult result) async {
    void check() {
      if (_running ||
          _cancel.cancelled ||
          _deliverable != result ||
          result.stop != LoopStop.answered) {
        throw _stale;
      }
    }

    check();
    final view = await _verified();
    check();
    if (result.citations.any(
      (c) => !LoopEvidence.supports(view.observations, c.step, c.quote),
    )) {
      throw _stale;
    }
  }

  late final _runner = AgentTaskRunner(runtime);

  static Future<TaskLoop> open(
    AgentRuntime runtime,
    String threadId,
    String taskId, {
    bool includePlanning = false,
  }) async {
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
    final request = await TaskPlanning.originalRequest(
      runtime.database,
      threadId,
      taskId,
    );
    return TaskLoop._(
      runtime,
      threadId,
      taskId,
      provider,
      steps,
      [
        for (final input in inputs)
          await describeTaskRead(runtime.database, input, []),
      ],
      request?.goal,
      includePlanning ? (request?.calls ?? 1) : 0,
    );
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
    final after = await _view();
    final failed = task.status == AgentTaskStatus.failed;
    if (after.remaining.length != view.remaining.length - (failed ? 0 : 1) ||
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

  // Only structural metadata leaves the device. In particular, a model
  // cannot reproduce a stored record ID or search phrase via the plan.
  static bool _bound(AgentTaskStep step) {
    final receipt = jsonDecode(step.resultJson ?? 'null');
    return receipt is Map && receipt['selectedRecord'] is Map;
  }

  static Map<int, Map<String, Object?>> _structure(_View view) {
    final result = <int, Map<String, Object?>>{};
    for (final (index, step) in view.steps.indexed) {
      final input = jsonDecode(step.inputJson!) as Map;
      result[index + 1] = {
        for (final k in ['tool', 'fromStep', 'days', 'dayOffset', 'limit'])
          if (input.containsKey(k)) k: input[k],
        if (step.status == AgentTaskStepStatus.failed) 'failed': true,
        if (input['tool'] == 'search_records' &&
            step.status == AgentTaskStepStatus.succeeded)
          'bound': _bound(step),
      };
    }
    return result;
  }

  Future<TaskLoopResult?> _suggest(_View view, LoopDecision decision) async {
    if (callsLeft == 0) return _limit();
    final extra = view.remaining.isEmpty;
    if (extra && callsLeft < decision.steps.length + 1) {
      return _stop(LoopStop.incomplete, '现有资料还不够，本次无法继续补查。原结果已保留。');
    }
    final revision = await TaskRevision.load(
      runtime,
      threadId,
      taskId,
      forSupplement: extra,
    );
    final current = extra ? null : await revision.initial();
    final TaskRemainder draft;
    try {
      draft = current == null
          ? await revision.supplement(decision.steps)
          : await revision.revise(current, decision.steps);
    } on AgentToolFailure {
      return _stop(LoopStop.incomplete, '调整后的查找范围有误，原计划已保留。');
    } on RecordConflict {
      return _stop(LoopStop.incomplete, '调整后的步骤无法接续，原计划已保留。');
    }
    if (!draft.changed ||
        revision.done + draft.inputs.length < 2 ||
        (view.next?.status == AgentTaskStatus.failed &&
            mapEquals(draft.inputs.first, current!.inputs.first))) {
      return _stop(LoopStop.incomplete, '这次调整没有解决问题，已保留原计划。');
    }
    if (_fingerprint(await _view()) != _baseline) throw _stale;
    final change = (revision: revision, draft: draft);
    if (current != null && revision.canAutoReorder(draft)) {
      await _apply(change, view);
      changes.add('已调整顺序，先${draft.labels.first}。');
      return _advance(await _verified());
    }
    _suggestion = change;
    return _stop(LoopStop.revision, decision.text);
  }

  Future<_View> _verified() async {
    final current = await _view();
    if (_baseline != _fingerprint(current)) throw _stale;
    return current;
  }

  Future<void> _apply(_Change change, _View before) async {
    _active();
    final done = change.revision.done;
    _taskId = await change.revision.save(change.draft);
    _active();
    final saved = await runtime.taskSteps(taskId);
    if (saved.length != done + change.draft.inputs.length ||
        (!change.revision.completed &&
            !listEquals(
              saved.take(done).toList(),
              before.steps.take(done).toList(),
            ))) {
      throw _stale;
    }
    for (final (i, step) in saved.skip(done).indexed) {
      if (step.status != AgentTaskStepStatus.pending ||
          step.inputJson != jsonEncode(change.draft.inputs[i])) {
        throw _stale;
      }
    }
    labels = [...labels.take(done), ...change.draft.labels];
    _plan = saved;
    final after = await _view();
    if (!listEquals(after.steps, saved) ||
        jsonEncode(after.observations) != jsonEncode(before.observations)) {
      throw _stale;
    }
    _baseline = _fingerprint(after);
  }

  Future<LoopDecision> _decide(
    _View view,
    String goal, {
    String? gap,
    LoopDecision? rejected,
  }) async {
    Future<LoopDecision> request(bool correcting) {
      _active();
      _calls++;
      return LoopDecision.decide(
        provider: provider,
        goal: goal,
        observations: view.observations,
        remaining: view.remaining,
        planStructure: _structure(view),
        remainingTools: {
          for (final n in view.remaining)
            n: jsonDecode(view.steps[n - 1].inputJson!)['tool'] as String,
        },
        cancellation: _cancel,
        allowSupplement: callsLeft >= 2,
        reviewGap: gap,
        rejectedAnswer: rejected?.text,
        rejectedCitations: rejected?.citations ?? const [],
        correctFormat: correcting,
      );
    }

    try {
      return await request(false);
    } on LoopFormatFailure {
      if (callsLeft < 2) rethrow;
      await _verified();
      return request(true);
    }
  }

  Future<TaskLoopResult> _review(
    String goal,
    LoopDecision decision,
    _View completed,
  ) async {
    // Coverage distinguishes a skipped read from an empty one. Only the
    // excerpts visible to the decision may be checked for contradictions.
    final shape = _structure(completed);
    final coverage = [
      for (final observed in completed.observations)
        <String, Object?>{
          'step': observed['step'],
          ...shape[observed['step']]!,
          'state': observed['state'],
          'recordDay': ?observed['recordDay'],
          'truncated': observed['truncated'],
        },
    ];
    final attempted = <String>{};
    String signature(LoopDecision draft) => jsonEncode([
      draft.text.trim(),
      draft.citations.map((c) => jsonEncode([c.step, c.quote])).toSet().toList()
        ..sort(),
    ]);
    while (callsLeft > 0) {
      _active();
      attempted.add(signature(decision));
      Future<LoopReview> check({required bool includeOtherSources}) {
        _active();
        _calls++;
        return LoopReview.check(
          provider: provider,
          goal: goal,
          answer: decision.text,
          citations: decision.citations,
          coverage: coverage,
          uncited: includeOtherSources ? decision.uncited : const [],
          cancellation: _cancel,
        );
      }

      var review = await check(includeOtherSources: true);
      var view = await _verified();
      // Seeing a fact in a discarded excerpt can make an unsupported answer
      // look convincing. A clean countercheck still needs a citation-only
      // verdict, with no previous verdict or discarded facts in context.
      if (review.supported && decision.uncited.isNotEmpty) {
        if (callsLeft == 0) return _limit();
        review = await check(includeOtherSources: false);
        view = await _verified();
      }
      if (review.supported) {
        final TaskLoopResult answer = (
          stop: LoopStop.answered,
          text: decision.text,
          citations: List.unmodifiable(decision.citations),
        );
        _deliverable = answer;
        return answer;
      }
      if (callsLeft < 2) return _stop(LoopStop.incomplete, review.gap);
      final repair = await _decide(
        view,
        goal,
        gap: review.gap,
        rejected: decision,
      );
      final fresh = await _verified();
      if (repair.action == LoopAction.revise) {
        return (await _suggest(fresh, repair))!;
      }
      if (repair.action == LoopAction.ask && callsLeft > 0) {
        return _stop(LoopStop.question, repair.text);
      }
      if (repair.action != LoopAction.finish ||
          attempted.contains(signature(repair)) ||
          repair.citations.any(
            (c) => !LoopEvidence.supports(fresh.observations, c.step, c.quote),
          )) {
        return _stop(LoopStop.incomplete, review.gap);
      }
      decision = repair;
    }
    return _limit();
  }

  /// Re-read sources after each asynchronous model response. No text from a
  /// saved result, another thread or a stale response becomes the next action.
  Future<TaskLoopResult> run(
    String goal, {
    bool approveRevision = false,
    void Function(int done, int total)? onProgress,
  }) async {
    if (_running || goal.trim().isEmpty) {
      throw const RecordConflict('请先说明这次想弄清什么。');
    }
    if (callsLeft == 0) return _limit();
    _running = true;
    _deliverable = null;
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
      final proposal = _suggestion;
      if (approveRevision) {
        if (proposal == null) throw _stale;
        _suggestion = null;
        await _apply(proposal, initial);
        changes.add(
          proposal.revision.completed ? '已单独补查，原结果保留。' : '已按确认的新计划继续查找。',
        );
        final stopped = await _advance(await _verified());
        if (stopped != null) return stopped;
      } else if (proposal != null) {
        throw _stale;
      } else if (initial.observations.isEmpty &&
          initial.next?.status != AgentTaskStatus.failed) {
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
          return _decide(view, goal.trim());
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
            case LoopAction.revise:
              return _suggest(view, decision);
            case LoopAction.next:
              if (callsLeft == 0) return _limit();
              if (view.next?.status == AgentTaskStatus.failed) {
                return _stop(LoopStop.failed, '这一步没能查到资料。请调整计划后再试。');
              }
              return _advance(view);
            case LoopAction.ask:
              if (callsLeft == 0) return _limit();
              return _stop(LoopStop.question, decision.text);
            case LoopAction.finish:
              return _review(goal.trim(), decision, view);
            case LoopAction.partial:
              return (
                stop: LoopStop.incomplete,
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
