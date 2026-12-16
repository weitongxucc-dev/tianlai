import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../companion/companion_memory.dart';
import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_provider.dart';
import 'agent_runtime.dart';
import 'agent_tools.dart';
import 'task_read_preview.dart';

typedef PlanInput = Map<String, Object?>;
typedef _Snapshot = ({
  Map<String, Object?> task,
  List<Map<String, Object?>> steps,
});

/// Only the reviewed suffix can be changed. Keep completed steps, operation
/// IDs and receipts in place. A previous run, selection or edit invalidates
/// this editor, including when two actions share a millisecond.
final class TaskRevision {
  TaskRevision._(
    this.runtime,
    this.thread,
    this.id,
    this._saved,
    this.provider,
  );
  final AgentRuntime runtime;
  final String thread, id;
  final _Snapshot _saved;
  final AgentProvider provider;
  late final done = _saved.steps
      .takeWhile((s) => s['status'] == 'succeeded')
      .length;
  late final _original = [
    for (final row in _saved.steps)
      jsonDecode(row['input_json'] as String) as PlanInput,
  ];
  bool get completed => done == _saved.steps.length;
  String get title => _saved.task['title'] as String;
  List<String> get finished => [
    for (final row in _saved.steps.take(done)) row['title'] as String,
  ];
  static const stale = RecordConflict('这项任务已经变化，请返回查看最新进度。');
  static const invalid = RecordConflict('请核对剩余步骤和要查看的资料。');
  static const _states = {'pending', 'paused', 'failed', 'waiting_for_user'};

  static Future<_Snapshot> _read(
    DatabaseExecutor db,
    String thread,
    String id,
  ) async {
    await AgentRuntime.checkTaskScope(db, thread);
    final rows = await db.query(
      'agent_tasks',
      where: 'id=? AND thread_id=?',
      whereArgs: [id, thread],
    );
    if (rows.isEmpty) throw stale;
    final steps = await db.query(
      'agent_task_steps',
      where: 'task_id=?',
      whereArgs: [id],
      orderBy: 'position',
    );
    if (steps.isEmpty || steps.any((s) => s['input_json'] == null)) {
      throw invalid;
    }
    return (task: rows.single, steps: steps);
  }

  static Future<TaskRevision> load(
    AgentRuntime runtime,
    String thread,
    String id, {
    bool forSupplement = false,
  }) async {
    final snapshot = await runtime.database.transaction(
      (txn) => _read(txn, thread, id),
    );
    if (forSupplement
        ? snapshot.task['status'] != AgentTaskStatus.succeeded.storageName
        : !_states.contains(snapshot.task['status'])) {
      throw stale;
    }
    final revision = TaskRevision._(
      runtime,
      thread,
      id,
      snapshot,
      await runtime.planProvider(),
    );
    if (snapshot.steps
            .skip(revision.done)
            .any((s) => s['status'] != 'pending' && s['status'] != 'failed') ||
        revision.completed != forSupplement) {
      throw stale;
    }
    AgentToolRegistry.validatePlan(revision._original);
    return revision;
  }

  Future<void> _check(DatabaseExecutor db) async {
    final current = await _read(db, thread, id);
    if (jsonEncode([current.task, current.steps]) !=
        jsonEncode([_saved.task, _saved.steps])) {
      throw stale;
    }
  }

  bool _bound(int index) {
    final raw = _saved.steps[index]['result_json'];
    if (raw is! String) return false;
    final data = jsonDecode(raw);
    return data is Map && data['selectedRecord'] is Map;
  }

  List<int> sources(TaskRemainder draft, int before) => [
    for (int i = 0; i < done; i++)
      if (_original[i]['tool'] == 'search_records' && _bound(i)) i + 1,
    for (int i = 0; i < before; i++)
      if (draft.inputs[i]['tool'] == 'search_records') done + i + 1,
  ];

  Future<TaskRemainder> initial() => _preview(_original.skip(done).toList());

  Future<TaskRemainder> _preview(List<PlanInput> inputs) async {
    if (inputs.isEmpty) throw const RecordConflict('请保留至少一个要做的步骤。');
    AgentToolRegistry.validatePlan([..._original.take(done), ...inputs]);
    for (final input in inputs) {
      final ref = input['fromStep'];
      if (ref is int && ref <= done && !_bound(ref - 1)) {
        throw const RecordConflict('那次查找没有选定手札，请先加一步查找手札。');
      }
    }
    final versions = <MemorySource>[];
    final labels = [
      for (final input in inputs)
        await describeTaskRead(runtime.database, input, versions),
    ];
    return TaskRemainder._(this, inputs, labels, versions);
  }

  /// Keep existing queries and record IDs on the device. Each retained step
  /// is resolved against the draft the person saw, not the latest DB state.
  Future<TaskRemainder> revise(
    TaskRemainder draft,
    List<Object?> actions,
  ) async {
    if (!identical(draft._owner, this)) throw stale;
    final inputs = <PlanInput>[];
    final renumber = <int, int>{};
    for (final action in actions) {
      if (action is! PlanInput) throw invalid;
      if (action.containsKey('keepStep')) {
        final old = action['keepStep'];
        if (old is! int ||
            action.length != 1 ||
            old <= done ||
            old > done + draft.inputs.length ||
            renumber.containsKey(old)) {
          throw invalid;
        }
        final copy = {...draft.inputs[old - done - 1]};
        if (copy['fromStep'] case final int ref when ref > done) {
          if (!renumber.containsKey(ref)) {
            // The model may have restated the original search before keeping
            // this dependent read. Only an unambiguous match can replace it.
            final source = _scope(draft.inputs[ref - done - 1]);
            bool same(PlanInput input) => mapEquals(_scope(input), source);
            if (draft.inputs.where(same).length != 1 ||
                inputs.where(same).length != 1) {
              throw const RecordConflict('后面的步骤还要参考这篇手札，请先调整引用它的步骤。');
            }
            renumber[ref] = done + inputs.indexWhere(same) + 1;
          }
          copy['fromStep'] = renumber[ref];
        }
        renumber[old] = done + inputs.length + 1;
        inputs.add(copy);
      } else {
        if (action.containsKey('id')) throw invalid;
        inputs.add(action);
      }
    }
    return _preview(inputs);
  }

  Future<TaskRemainder> propose(
    TaskRemainder draft,
    String request,
    AgentCancellationToken cancel,
  ) async {
    if (!identical(draft._owner, this) ||
        request.trim().isEmpty ||
        !provider.configured) {
      throw invalid;
    }
    await _check(runtime.database);
    final structure = [..._original.take(done), ...draft.inputs];
    final reply = await provider.complete(
      cancellation: cancel,
      messages: [
        {
          'role': 'system',
          'content':
              '只修改未完成部分。调用 revise_remaining 一次，按顺序列出修改后所有未完成的步骤。已完成步骤不重复。'
              '保留的步骤只给 keepStep 原序号，不能搭配其他字段。删除则省略。替换或新增步骤给 tool 及参数，不给 keepStep。'
              'fromStep 引用调整后全计划中之前的 search_records 序号，已完成的查找仅可引用 selected 为 true 的步骤。'
              '照片音乐生活指标按手札日期时不传 days，dayOffset 前负后正。只查这篇手札的记忆也用 fromStep。'
              '未明确修改的步骤保持原样。禁止猜测关键词、提供原件编号或安排写入。要求不清楚或无法满足时返回空列表。',
        },
        {
          'role': 'user',
          'content': jsonEncode({
            'plan': [
              for (final (i, input) in structure.indexed)
                {
                  'step': i + 1,
                  'tool': input['tool'],
                  'done': i < done,
                  if (i < done && input['tool'] == 'search_records')
                    'selected': _bound(i),
                  for (final key in ['fromStep', 'dayOffset', 'days', 'limit'])
                    if (input.containsKey(key)) key: input[key],
                },
            ],
            'change': request.trim(),
          }),
        },
      ],
      tools: [
        {
          'type': 'function',
          'function': {
            'name': 'revise_remaining',
            'description': '仅提出剩余安排，等用户核对。',
            'parameters': {
              'type': 'object',
              'required': ['remaining'],
              'additionalProperties': false,
              'properties': {
                'remaining': {
                  'type': 'array',
                  'items': {
                    'type': 'object',
                    'additionalProperties': false,
                    'properties': {...AgentToolRegistry.planFields}
                      ..remove('id')
                      ..['keepStep'] = {'type': 'integer', 'minimum': 1},
                  },
                },
              },
            },
          },
        },
      ],
    );
    if (cancel.cancelled) throw const AgentProviderCancelled();
    if (reply.toolCalls.length != 1 ||
        reply.toolCalls.single.name != 'revise_remaining') {
      throw invalid;
    }
    final args = reply.toolCalls.single.arguments;
    final steps = args['remaining'];
    if (args.length != 1 || steps is! List || steps.isEmpty) {
      throw const RecordConflict('没能确定怎么改，请说清要保留或替换哪一步。');
    }
    return revise(draft, steps);
  }

  // Leave the published task and its handoff receipts untouched. A follow-up
  // inherits read scopes and selected pointers, never cached record bodies.
  Future<void> _inherit(Transaction txn, String target, int now) async {
    await txn.insert('agent_tasks', {
      'id': target,
      'thread_id': thread,
      'title': '补查 · ${title.replaceFirst(RegExp(r"^补查 · "), "")}',
      'input_json': jsonEncode({'continuedFrom': id}),
      'status': AgentTaskStatus.pending.storageName,
      'current_step': done,
      'created_at': now,
      'updated_at': now,
    });
    for (final (index, step) in _saved.steps.indexed) {
      final key = const Uuid().v4();
      final selected =
          _original[index]['tool'] == 'search_records' && _bound(index);
      if (selected) {
        final receipt = jsonDecode(
          step['result_json'] as String,
        )['selectedRecord'];
        final live = await CompanionMemoryStore.sourceOn(
          txn,
          receipt['id'] as String,
        );
        if (live.revision != receipt['revision'] ||
            live.parentRevision != receipt['parentRevision']) {
          throw stale;
        }
      }
      await txn.insert('agent_task_steps', {
        'id': key,
        'task_id': target,
        'position': index,
        'title': step['title'],
        'input_json': step['input_json'],
        'status': step['status'],
        'result_json': selected ? step['result_json'] : null,
        'operation_id': '$target:$key',
        'updated_at': now,
      });
    }
  }

  static Map<String, Object?> _scope(PlanInput step) {
    final result = {...step};
    if (result['query'] is String) {
      final q = (result['query'] as String).trim();
      if (q.isEmpty) {
        result.remove('query');
      } else {
        result['query'] = q;
      }
    }
    if (result['dayOffset'] == 0) result.remove('dayOffset');
    if (result['tool'] == 'query_life_metrics' &&
        !result.containsKey('fromStep')) {
      result['days'] ??= 7;
    }
    if (result['tool'] == 'search_album_photos') result['limit'] ??= 6;
    if (result['tool'] == 'search_music_notes') result['limit'] ??= 8;
    return result;
  }

  /// A model can restate a read instead of using keepStep. Match the actual
  /// scopes one-to-one, translating references back to the approved positions.
  bool canAutoReorder(TaskRemainder draft) {
    if (!identical(draft._owner, this) ||
        !const {'pending', 'paused'}.contains(_saved.task['status']) ||
        _saved.steps
            .skip(done)
            .any((s) => s['status'] != 'pending' || s['result_json'] != null) ||
        draft.inputs.length != _original.length - done ||
        !draft.changed) {
      return false;
    }
    final unmatched = {
      for (var i = done; i < _original.length; i++) i + 1: _scope(_original[i]),
    };
    final originalPosition = <int, int>{};
    for (final (i, input) in draft.inputs.indexed) {
      final scope = _scope(input);
      if (scope['fromStep'] case final int ref when ref > done) {
        scope['fromStep'] = originalPosition[ref];
      }
      final matches = unmatched.keys.where(
        (k) => mapEquals(unmatched[k], scope),
      );
      if (matches.isEmpty) return false;
      // Equal searches may lead to different user selections. Never infer
      // which pending selection a dependent read was meant to follow.
      if (scope['tool'] == 'search_records' && matches.length > 1) return false;
      final old = matches.first;
      originalPosition[done + i + 1] = old;
      unmatched.remove(old);
    }
    return true;
  }

  Future<TaskRemainder> supplement(List<PlanInput> extra) async {
    if (!completed ||
        extra.isEmpty ||
        extra.any((s) => s.containsKey('id') || s.containsKey('keepStep'))) {
      throw invalid;
    }
    final known = _original.map(_scope).toList();
    for (final step in extra) {
      final scope = _scope(step);
      if (known.any((s) => mapEquals(s, scope))) {
        throw const RecordConflict('这一步已经查过了，原结果已保留。');
      }
      known.add(scope);
    }
    return _preview(extra);
  }

  Future<String> save(TaskRemainder draft) async {
    final target = completed ? const Uuid().v4() : id;
    if (!identical(draft._owner, this) || !draft.changed) throw invalid;
    await runtime.database.transaction((txn) async {
      await _check(txn);
      for (final source in draft._versions) {
        final live = await CompanionMemoryStore.sourceOn(txn, source.id);
        if (live.revision != source.revision ||
            live.parentRevision != source.parentRevision) {
          throw stale;
        }
      }
      for (final ref
          in draft.inputs
              .map((s) => s['fromStep'])
              .whereType<int>()
              .where((r) => r <= done)
              .toSet()) {
        final receipt = jsonDecode(
          _saved.steps[ref - 1]['result_json'] as String,
        )['selectedRecord'];
        final live = await CompanionMemoryStore.sourceOn(
          txn,
          receipt['id'] as String,
        );
        if (live.revision != receipt['revision'] ||
            live.parentRevision != receipt['parentRevision']) {
          throw stale;
        }
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      if (completed) {
        await _inherit(txn, target, now);
      } else {
        await txn.delete(
          'agent_task_steps',
          where: 'task_id=? AND position>=?',
          whereArgs: [id, done],
        );
      }
      for (final (i, input) in draft.inputs.indexed) {
        final stepId = const Uuid().v4();
        await txn.insert('agent_task_steps', {
          'id': stepId,
          'task_id': target,
          'position': done + i,
          'title': draft.labels[i],
          'input_json': jsonEncode(input),
          'operation_id': '$target:$stepId',
          'status': AgentTaskStepStatus.pending.name,
          'updated_at': now,
        });
      }
      await txn.update(
        'agent_tasks',
        {
          'status': AgentTaskStatus.pending.storageName,
          'current_step': done,
          'updated_at': now,
          'error': null,
          'result_json': null,
        },
        where: 'id=?',
        whereArgs: [target],
      );
    });
    runtime.repository.notifyChanged();
    return target;
  }
}

class TaskRemainder {
  TaskRemainder._(
    this._owner,
    List<PlanInput> values,
    List<String> names,
    this._versions,
  ) : inputs = List.unmodifiable(
        values.map((m) => Map<String, Object?>.unmodifiable(m)),
      ),
      labels = List.unmodifiable(names);
  final TaskRevision _owner;
  final List<PlanInput> inputs;
  final List<String> labels;
  final List<MemorySource> _versions;
  bool get changed =>
      inputs.length != _owner._original.length - _owner.done ||
      inputs.indexed.any(
        (e) => !mapEquals(
          TaskRevision._scope(e.$2),
          TaskRevision._scope(_owner._original[_owner.done + e.$1]),
        ),
      );
  Future<TaskRemainder> remove(int index) => _owner.revise(this, [
    for (int i = 0; i < inputs.length; i++)
      if (i != index) {'keepStep': _owner.done + i + 1},
  ]);
  Future<TaskRemainder> put(int index, PlanInput input) {
    final next = [...inputs];
    if (index == inputs.length) {
      next.add(input);
    } else {
      next[index] = input;
    }
    if (input.containsKey('id')) throw TaskRevision.invalid;
    return _owner._preview(next);
  }
}
