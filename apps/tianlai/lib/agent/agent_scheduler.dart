import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';
import 'agent_contract.dart';
import 'agent_runtime.dart';
import 'agent_task_runner.dart';
import 'agent_tools.dart';

enum AgentScheduleCadence {
  daily,
  weekly,
  intervalDays;

  String get storageName => this == intervalDays ? 'interval_days' : name;
}

enum AgentScheduleRunStatus {
  triggered,
  deferredQuiet,
  failed;

  String get storageName => this == deferredQuiet ? 'deferred_quiet' : name;
}

typedef AgentSchedule = ({
  String id,
  String? threadId,
  String title,
  AgentScheduleCadence cadence,
  int hour,
  int minute,
  int? weekday,
  int? intervalDays,
  String toolName,
  String inputJson,
  int quietStartHour,
  int quietEndHour,
  bool enabled,
  DateTime nextRunAt,
  DateTime? lastRunAt,
  String operationId,
  DateTime createdAt,
  DateTime updatedAt,
});

typedef AgentScheduleRun = ({
  String scheduleId,
  String windowKey,
  String operationId,
  AgentScheduleRunStatus status,
  String? taskId,
  String? error,
  DateTime executedAt,
});

typedef AgentScheduleProgress = ({
  AgentSchedule plan,
  DateTime nextCheck,
  DateTime? runAt,
  AgentScheduleRunStatus? runStatus,
  String? taskId,
  AgentTaskStatus? taskStatus,
  int? metricDays,
});

/// In-app polling only: the caller owns lifecycle and any notifications.
class AgentScheduler {
  AgentScheduler(this.runtime, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AgentRuntime runtime;
  final DateTime Function() _now;
  Database get _db => runtime.database;

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS agent_schedules (
      id TEXT PRIMARY KEY, thread_id TEXT REFERENCES agent_threads(id),
      title TEXT NOT NULL, cadence TEXT NOT NULL CHECK(cadence IN ('daily', 'weekly', 'interval_days')),
      hour INTEGER NOT NULL CHECK(hour >= 0 AND hour <= 23),
      minute INTEGER NOT NULL CHECK(minute >= 0 AND minute <= 59),
      weekday INTEGER, interval_days INTEGER, tool_name TEXT NOT NULL,
      input_json TEXT NOT NULL DEFAULT '{}', quiet_start_hour INTEGER NOT NULL DEFAULT 22,
      quiet_end_hour INTEGER NOT NULL DEFAULT 9, enabled INTEGER NOT NULL DEFAULT 1,
      next_run_at INTEGER NOT NULL, last_run_at INTEGER, operation_id TEXT NOT NULL UNIQUE,
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''');
    await db.execute(
      '''CREATE TABLE IF NOT EXISTS agent_schedule_runs (
      id TEXT PRIMARY KEY,
      schedule_id TEXT NOT NULL REFERENCES agent_schedules(id) ON DELETE CASCADE,
      window_key TEXT NOT NULL, operation_id TEXT NOT NULL UNIQUE,
      status TEXT NOT NULL CHECK(status IN ('triggered', 'deferred_quiet', 'failed')),
      task_id TEXT REFERENCES agent_tasks(id), error TEXT, executed_at INTEGER NOT NULL)''',
    );
    await db.execute('''CREATE INDEX IF NOT EXISTS agent_schedules_due
      ON agent_schedules(enabled, next_run_at, id)''');
    await db.execute('''CREATE INDEX IF NOT EXISTS agent_schedule_runs_schedule
      ON agent_schedule_runs(schedule_id)''');
  }

  Future<String> createSchedule({
    String? threadId,
    required String title,
    required AgentScheduleCadence cadence,
    required int hour,
    required int minute,
    int? weekday,
    int? intervalDays,
    required String toolName,
    Map<String, Object?> input = const {},
    int quietStartHour = 22,
    int quietEndHour = 9,
    bool enabled = true,
  }) async {
    _localInput(toolName, input);
    await AgentRuntime.checkTaskScope(_db, threadId);
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) throw const RecordConflict('计划需要标题。');
    if (!_validHour(hour) ||
        minute < 0 ||
        minute > 59 ||
        !_validHour(quietStartHour) ||
        !_validHour(quietEndHour)) {
      throw const RecordConflict('计划时间或静默时段无效。');
    }
    if (cadence == AgentScheduleCadence.weekly &&
        (weekday == null ||
            weekday < DateTime.monday ||
            weekday > DateTime.sunday)) {
      throw const RecordConflict('每周计划需要有效的星期（1–7）。');
    }
    if (cadence == AgentScheduleCadence.intervalDays &&
        (intervalDays == null || intervalDays < 1)) {
      throw const RecordConflict('间隔天数必须大于零。');
    }
    final at = _now();
    var next = _wall(at, 0, hour, minute);
    if (cadence == AgentScheduleCadence.weekly) {
      next = _wall(at, (weekday! - at.weekday) % 7, hour, minute);
      if (next.isBefore(at)) next = _wall(next, 7, hour, minute);
    } else if (next.isBefore(at)) {
      next = _wall(at, 1, hour, minute);
    }
    final id = const Uuid().v4();
    await _db.insert('agent_schedules', {
      'id': id,
      'thread_id': threadId,
      'title': cleanTitle,
      'cadence': cadence.storageName,
      'hour': hour,
      'minute': minute,
      'weekday': cadence == AgentScheduleCadence.weekly ? weekday : null,
      'interval_days': cadence == AgentScheduleCadence.intervalDays
          ? intervalDays
          : null,
      'tool_name': toolName,
      'input_json': jsonEncode(input),
      'quiet_start_hour': quietStartHour,
      'quiet_end_hour': quietEndHour,
      'enabled': enabled ? 1 : 0,
      'next_run_at': next.millisecondsSinceEpoch,
      'operation_id': 'schedule-definition:$id',
      'created_at': at.millisecondsSinceEpoch,
      'updated_at': at.millisecondsSinceEpoch,
    });
    runtime.repository.notifyChanged();
    return id;
  }

  /// Resume at the next planned window instead of replaying paused windows.
  Future<void> setEnabled(String scheduleId, bool enabled) async {
    final at = _now();
    final changed = await _db.transaction((txn) async {
      final rows = await txn.query(
        'agent_schedules',
        where: 'id = ?',
        whereArgs: [scheduleId],
      );
      if (rows.isEmpty) throw const RecordConflict('计划不存在。');
      final schedule = _schedule(rows.single, at.isUtc);
      if (schedule.enabled == enabled) return false;
      var next = schedule.nextRunAt;
      if (enabled && next.isBefore(at)) {
        final nominal = await _nominalOn(txn, schedule);
        next = _following(schedule, nominal, at, allowEqual: true);
      }
      await txn.update(
        'agent_schedules',
        {
          'enabled': enabled ? 1 : 0,
          'next_run_at': next.millisecondsSinceEpoch,
          'updated_at': at.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [scheduleId],
      );
      return true;
    });
    if (changed) runtime.repository.notifyChanged();
  }

  Future<void> deleteSchedule(String scheduleId) async {
    final deleted = await _db.delete(
      'agent_schedules',
      where: 'id = ?',
      whereArgs: [scheduleId],
    );
    if (deleted != 0) runtime.repository.notifyChanged();
  }

  Future<List<AgentSchedule>> listSchedules() async {
    final utc = _now().isUtc;
    final rows = await _db.query('agent_schedules', orderBy: 'next_run_at, id');
    return rows.map((row) => _schedule(row, utc)).toList();
  }

  // Keep one outstanding review per plan. Failed tasks still have a retry
  // action, unlike a failed enqueue, which has no task to return to.
  static final _outstanding = [
    AgentTaskStatus.pending,
    AgentTaskStatus.running,
    AgentTaskStatus.waitingForUser,
    AgentTaskStatus.paused,
    AgentTaskStatus.failed,
  ].map((status) => status.storageName).toList();
  static final _slots = List.filled(_outstanding.length, '?').join(',');

  /// Prefer an unfinished review over a newer receipt from an older release.
  /// Keep task bodies and previous results out of the list.
  Future<List<AgentScheduleProgress>> listProgress({String? scheduleId}) async {
    final utc = _now().isUtc;
    final rows = await _db.rawQuery(
      '''SELECT s.*, r.executed_at, r.status AS run_status, r.task_id,
                t.status AS task_status
         FROM agent_schedules s
         LEFT JOIN agent_schedule_runs r ON r.id = (
           SELECT h.id FROM agent_schedule_runs h
           LEFT JOIN agent_tasks a ON a.id = h.task_id
           WHERE h.schedule_id = s.id
           ORDER BY CASE WHEN a.status IN ($_slots) THEN 0 ELSE 1 END,
                    h.executed_at DESC, h.rowid DESC LIMIT 1
         )
         LEFT JOIN agent_tasks t ON t.id = r.task_id
         ${scheduleId == null ? '' : 'WHERE s.id = ?'}
         ORDER BY s.next_run_at, s.id''',
      [..._outstanding, ?scheduleId],
    );
    return rows.map((row) {
      final plan = _schedule(row, utc);
      return (
        plan: plan,
        nextCheck:
            _quietUntil(
              plan.nextRunAt,
              plan.quietStartHour,
              plan.quietEndHour,
            ) ??
            plan.nextRunAt,
        runAt: row['executed_at'] == null
            ? null
            : _date(row['executed_at'] as int, utc),
        runStatus: AgentScheduleRunStatus.values
            .where((status) => status.storageName == row['run_status'])
            .firstOrNull,
        taskId: row['task_id'] as String?,
        taskStatus: row['task_status'] == null
            ? null
            : AgentTaskStatus.parse(row['task_status'] as String),
        metricDays: _metricDays(plan),
      );
    }).toList();
  }

  static int? _metricDays(AgentSchedule plan) {
    if (plan.toolName != 'query_life_metrics') return null;
    try {
      final input = jsonDecode(plan.inputJson);
      if (input is! Map<String, Object?>) return null;
      return _localInput(plan.toolName, input)['days'] as int? ?? 7;
    } on FormatException {
      return null;
    } on RecordConflict {
      return null;
    }
  }

  /// Only the single local metrics step shown on the sheet may run here.
  /// Reopening a finished review reads current data under today's permissions.
  Future<Map<String, Object?>> reviewMetrics(
    AgentScheduleProgress shown,
  ) async {
    const changed = RecordConflict('回顾已变更，请重新核对。');
    final plan = shown.plan;
    final days = shown.metricDays;
    final id = shown.taskId;
    if (days == null ||
        id == null ||
        (await listProgress(scheduleId: plan.id)).firstOrNull != shown) {
      throw changed;
    }
    final task = await runtime.task(id);
    final steps = await runtime.taskSteps(id);
    if (task.threadId != plan.threadId ||
        task.status != shown.taskStatus ||
        steps.length != 1 ||
        steps.single.inputJson != null ||
        task.inputJson !=
            jsonEncode(
              _localInput(plan.toolName, jsonDecode(plan.inputJson)),
            )) {
      throw changed;
    }
    await AgentRuntime.checkTaskScope(_db, plan.threadId);
    if (task.status == AgentTaskStatus.succeeded) {
      return runtime.queryLifeMetrics(days: days);
    }
    if (!{
      AgentTaskStatus.pending,
      AgentTaskStatus.paused,
      AgentTaskStatus.failed,
    }.contains(task.status)) {
      throw changed;
    }
    final step = steps.single;
    final result = await AgentTaskRunner(runtime).run(
      id,
      retryFailed: task.status == AgentTaskStatus.failed,
      onlyStep: (
        id: step.id,
        version: step.updatedAt.millisecondsSinceEpoch,
        status: task.status,
      ),
    );
    if (result.status != AgentTaskStatus.succeeded ||
        result.resultJson == null) {
      throw const RecordConflict('本次回顾没有完成，请核对进度。');
    }
    if (jsonDecode(result.resultJson!) case {
      'tool': 'query_life_metrics',
      'metrics': final Map<String, Object?> metrics,
    }) {
      return metrics;
    }
    throw changed;
  }

  /// Poll overdue windows once per schedule; missed occurrences are coalesced.
  Future<List<AgentScheduleRun>> runDueSchedules({DateTime? at}) async {
    final time = at ?? _now();
    final rows = await _db.query(
      'agent_schedules',
      columns: ['id'],
      where: 'enabled = 1 AND next_run_at <= ?',
      whereArgs: [time.millisecondsSinceEpoch],
      orderBy: 'next_run_at, id',
    );
    final runs = <AgentScheduleRun>[];
    for (final row in rows) {
      final id = row['id'] as String;
      AgentScheduleRun? run;
      try {
        run = await _db.transaction((txn) => _runOn(txn, id, time));
      } on _TaskCreationFailure catch (failure) {
        // The failed transaction already rolled back any partially written task.
        // Recheck the same window so a concurrent success always wins over a
        // stale failure receipt. No manual savepoints on Android sqflite.
        run = await _db.transaction(
          (txn) => _runOn(txn, id, time, failure: failure),
        );
      }
      if (run != null) runs.add(run);
    }
    // A recovered or blocked window can advance without a new receipt.
    if (rows.isNotEmpty) runtime.repository.notifyChanged();
    return runs;
  }

  Future<AgentScheduleRun?> _runOn(
    Transaction txn,
    String id,
    DateTime at, {
    _TaskCreationFailure? failure,
  }) async {
    final timestamp = at.millisecondsSinceEpoch;
    final rows = await txn.query(
      'agent_schedules',
      where: 'id = ? AND enabled = 1 AND next_run_at <= ?',
      whereArgs: [id, timestamp],
    );
    if (rows.isEmpty) return null;
    final schedule = _schedule(rows.single, at.isUtc);
    var nominal = await _nominalOn(txn, schedule);
    // A late poll covers every occurrence through its execution time. A
    // restored cursor can point inside that range, including between receipts.
    final history = (await txn.rawQuery(
      '''SELECT MAX(r.executed_at) AS covered_until,
                MAX(t.status IN ($_slots)) AS blocked
         FROM agent_schedule_runs r LEFT JOIN agent_tasks t ON t.id = r.task_id
         WHERE r.schedule_id = ? AND r.status IN ('triggered', 'failed')''',
      [..._outstanding, id],
    )).single;
    final covered = history['covered_until'] as int?;
    if (covered != null && covered >= nominal.millisecondsSinceEpoch) {
      nominal = _following(schedule, nominal, _date(covered, at.isUtc));
      if (nominal.isAfter(at)) {
        await _advanceOn(txn, id, nominal, at);
        return null;
      }
    }
    final window = '${nominal.millisecondsSinceEpoch}';
    final op = 'schedule:$id:$window';
    if (failure != null && failure.operationId != op) return null;
    final next = _following(schedule, nominal, at);
    // A new window cannot implicitly resume or replace a user decision.
    if (history['blocked'] == 1) {
      await _advanceOn(txn, id, next, at);
      return null;
    }
    final quietUntil = _quietUntil(
      at,
      schedule.quietStartHour,
      schedule.quietEndHour,
    );
    if (quietUntil != null) {
      final deferral = _deferralOperation(id, quietUntil);
      await _advanceOn(txn, id, quietUntil, at);
      final existing = await txn.query(
        'agent_schedule_runs',
        columns: ['id'],
        where: 'operation_id = ?',
        whereArgs: [deferral],
      );
      if (existing.isNotEmpty) return null;
      return _recordRun(
        txn,
        scheduleId: id,
        window: window,
        op: deferral,
        status: AgentScheduleRunStatus.deferredQuiet,
        at: at,
      );
    }

    final taskId = failure == null
        ? await _createTaskOn(txn, schedule, op)
        : null;
    final run = await _recordRun(
      txn,
      scheduleId: id,
      window: window,
      op: op,
      status: failure == null
          ? AgentScheduleRunStatus.triggered
          : AgentScheduleRunStatus.failed,
      taskId: taskId,
      error: failure?.message,
      at: at,
    );
    await _advanceOn(txn, id, next, at, triggered: taskId != null);
    return run;
  }

  Future<String> _createTaskOn(
    Transaction txn,
    AgentSchedule schedule,
    String op,
  ) async {
    try {
      final input = jsonDecode(schedule.inputJson);
      if (input is! Map<String, Object?>) throw const FormatException();
      return await _ScheduledTaskRuntime(runtime, txn).createTask(
        title: schedule.title,
        steps: [schedule.title],
        input: _localInput(schedule.toolName, input),
        threadId: schedule.threadId,
      );
    } on RecordConflict catch (failure) {
      throw _TaskCreationFailure(op, failure.message);
    } on FormatException {
      throw _TaskCreationFailure(op, '计划的工具输入无效。');
    } on DatabaseException {
      throw _TaskCreationFailure(op, '计划任务未能保存。');
    }
  }

  static bool _validHour(int hour) => hour >= 0 && hour <= 23;

  static Map<String, Object?> _localInput(
    String name,
    Map<String, Object?> input,
  ) {
    if (!AgentToolRegistry.readOnlyToolNames.contains(name)) {
      throw const RecordConflict('计划仅允许使用已登记的只读工具。');
    }
    final local = {...input, 'tool': name};
    try {
      AgentToolRegistry.validatePlan([local]);
    } on AgentToolFailure {
      throw const RecordConflict('请重新核对计划的只读工具参数。');
    }
    return local;
  }

  static String _deferralOperation(String id, DateTime until) =>
      'schedule-deferred:$id:${until.millisecondsSinceEpoch}';

  static Future<DateTime> _nominalOn(
    DatabaseExecutor db,
    AgentSchedule schedule,
  ) async {
    final rows = await db.query(
      'agent_schedule_runs',
      columns: ['window_key'],
      where: "operation_id = ? AND status = 'deferred_quiet'",
      whereArgs: [_deferralOperation(schedule.id, schedule.nextRunAt)],
    );
    if (rows.isEmpty) return schedule.nextRunAt;
    return _date(
      int.parse(rows.single['window_key'] as String),
      schedule.nextRunAt.isUtc,
    );
  }

  static Future<void> _advanceOn(
    DatabaseExecutor db,
    String id,
    DateTime next,
    DateTime at, {
    bool triggered = false,
  }) async {
    await db.update(
      'agent_schedules',
      {
        'next_run_at': next.millisecondsSinceEpoch,
        'updated_at': at.millisecondsSinceEpoch,
        if (triggered) 'last_run_at': at.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<AgentScheduleRun> _recordRun(
    DatabaseExecutor db, {
    required String scheduleId,
    required String window,
    required String op,
    required AgentScheduleRunStatus status,
    required DateTime at,
    String? taskId,
    String? error,
  }) async {
    await db.insert('agent_schedule_runs', {
      'id': const Uuid().v4(),
      'schedule_id': scheduleId,
      'window_key': window,
      'operation_id': op,
      'status': status.storageName,
      'task_id': taskId,
      'error': error,
      'executed_at': at.millisecondsSinceEpoch,
    });
    return (
      scheduleId: scheduleId,
      windowKey: window,
      operationId: op,
      status: status,
      taskId: taskId,
      error: error,
      executedAt: at,
    );
  }

  // Quiet windows are half-open. Equal endpoints mean quiet time is off.
  static bool isQuiet(int hour, int start, int end) => start < end
      ? hour >= start && hour < end
      : start > end && (hour >= start || hour < end);

  static DateTime? _quietUntil(DateTime at, int start, int end) =>
      isQuiet(at.hour, start, end)
      ? _wall(at, at.hour >= end ? 1 : 0, end, 0)
      : null;

  static DateTime _following(
    AgentSchedule schedule,
    DateTime nominal,
    DateTime at, {
    bool allowEqual = false,
  }) {
    final period = switch (schedule.cadence) {
      AgentScheduleCadence.daily => 1,
      AgentScheduleCadence.weekly => 7,
      AgentScheduleCadence.intervalDays => schedule.intervalDays!,
    };
    DateTime day(DateTime value) =>
        DateTime.utc(value.year, value.month, value.day);
    final elapsed = day(at).difference(day(nominal)).inDays;
    final periods = elapsed < period ? 1 : elapsed ~/ period;
    var next = _wall(nominal, period * periods, schedule.hour, schedule.minute);
    if (next.isBefore(at) || (!allowEqual && next.isAtSameMomentAs(at))) {
      next = _wall(
        nominal,
        period * (periods + 1),
        schedule.hour,
        schedule.minute,
      );
    }
    return next;
  }

  // Use civil days rather than adding 24 hours across a DST transition.
  static DateTime _wall(DateTime at, int days, int hour, int minute) {
    final constructor = at.isUtc ? DateTime.utc : DateTime.new;
    return constructor(at.year, at.month, at.day + days, hour, minute);
  }

  static DateTime _date(int value, bool utc) =>
      DateTime.fromMillisecondsSinceEpoch(value, isUtc: utc);

  static AgentSchedule _schedule(Map<String, Object?> row, bool utc) => (
    id: row['id'] as String,
    threadId: row['thread_id'] as String?,
    title: row['title'] as String,
    cadence: AgentScheduleCadence.values.singleWhere(
      (value) => value.storageName == row['cadence'],
    ),
    hour: row['hour'] as int,
    minute: row['minute'] as int,
    weekday: row['weekday'] as int?,
    intervalDays: row['interval_days'] as int?,
    toolName: row['tool_name'] as String,
    inputJson: row['input_json'] as String,
    quietStartHour: row['quiet_start_hour'] as int,
    quietEndHour: row['quiet_end_hour'] as int,
    enabled: row['enabled'] == 1,
    nextRunAt: _date(row['next_run_at'] as int, utc),
    lastRunAt: row['last_run_at'] == null
        ? null
        : _date(row['last_run_at'] as int, utc),
    operationId: row['operation_id'] as String,
    createdAt: _date(row['created_at'] as int, utc),
    updatedAt: _date(row['updated_at'] as int, utc),
  );
}

class _TaskCreationFailure implements Exception {
  const _TaskCreationFailure(this.operationId, this.message);

  final String operationId;
  final String message;
}

/// Temporary bridge for the existing createTask API. Never start a second
/// sqflite transaction while writing the run ledger in the outer transaction.
class _ScheduledTaskRuntime extends AgentRuntime {
  _ScheduledTaskRuntime(AgentRuntime runtime, Transaction txn)
    : database = _ScheduledTaskDatabase(txn),
      super(runtime.repository);

  @override
  final Database database;
}

class _ScheduledTaskDatabase implements Database {
  const _ScheduledTaskDatabase(this._txn);

  final Transaction _txn;

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) => action(_txn);

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) => _txn.query(
    table,
    distinct: distinct,
    columns: columns,
    where: where,
    whereArgs: whereArgs,
    groupBy: groupBy,
    having: having,
    orderBy: orderBy,
    limit: limit,
    offset: offset,
  );

  // Intentionally narrow: a runtime API change that uses another database
  // operation must fail here rather than silently escape the transaction.
  @override
  Never noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation) as Never;
}
