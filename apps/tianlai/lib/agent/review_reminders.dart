import 'dart:convert';

import 'package:flutter/services.dart';

import 'agent_scheduler.dart';
import 'follow_ups.dart';

/// The OS only needs the outstanding windows. SQLite remains authoritative
/// for task creation, quiet deferrals and deduplication on resume.
class ReviewReminders {
  static const channel = MethodChannel('app.yanzhen.tianlai/review');

  static Future<String> status() async =>
      await channel.invokeMethod<String>('status') ?? 'off';

  static Future<String> setEnabled(bool enabled) async =>
      await channel.invokeMethod<String>(enabled ? 'enable' : 'disable') ??
      'off';

  static Future<String?> foreground() =>
      channel.invokeMethod<String>('foreground');

  static Future<bool?> taskAccess() async {
    try {
      return await channel.invokeMethod<bool>('taskAccess');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<bool> openSettings() async {
    try {
      await channel.invokeMethod<void>('settings');
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> allowTask() async =>
      await channel.invokeMethod<String>('allowTask') == 'on';

  static DateTime? delivery(FollowUp item) {
    final at = item.at;
    if (at == null || !item.remind) return null;
    return deliveryAt(at);
  }

  static DateTime deliveryAt(DateTime at) {
    if (at.hour >= 22 || at.hour < 9) {
      return DateTime(at.year, at.month, at.day + (at.hour >= 22 ? 1 : 0), 9);
    }
    return at;
  }

  /// Hand off one current snapshot when the app pauses. The permission check
  /// may outlive a pending edit, so read the database only after it returns.
  /// If a write overlaps the reads or the platform hand-off, refresh before
  /// returning. The native channel replaces all alarms, including an empty set.
  static Future<void> arm(
    AgentScheduler scheduler, {
    required bool Function() isCurrent,
    DateTime Function()? now,
  }) async {
    if (!isCurrent()) return;
    final enabled = await status() == 'on';
    if (!isCurrent()) return;
    final repository = scheduler.runtime.repository;
    final store = FollowUpStore(scheduler.runtime);
    var changed = false;
    void invalidate() => changed = true;

    repository.addListener(invalidate);
    try {
      String? sent;
      DateTime? cutoff;
      do {
        changed = false;
        final plans = enabled
            ? await scheduler.listSchedules()
            : const <AgentSchedule>[];
        if (!isCurrent()) return;
        final tasks = await store.active();
        if (!isCurrent()) return;
        if (changed) continue;
        // Compare the same time range on the verification read. A reminder
        // that just came due must not be cancelled by the passage of time.
        if (cutoff != null && _windows(plans, tasks, cutoff) == sent) return;
        // If a replacement really is needed, exclude already elapsed times.
        cutoff = (now ?? DateTime.now)();
        final windows = _windows(plans, tasks, cutoff);
        if (windows == sent) return;
        sent = windows;
        await channel.invokeMethod<void>('background', windows);
        // Android can acknowledge before an edit already queued in SQLite
        // commits and notifies listeners. Read behind that transaction even
        // when no notification has arrived yet. Equal snapshots exit above.
      } while (isCurrent());
    } finally {
      repository.removeListener(invalidate);
    }
  }

  static Future<void> background(
    List<AgentSchedule> schedules, {
    List<FollowUp> tasks = const [],
  }) => channel.invokeMethod<void>(
    'background',
    _windows(schedules, tasks, DateTime.now()),
  );

  static String _windows(
    List<AgentSchedule> schedules,
    List<FollowUp> tasks,
    DateTime now,
  ) {
    // The system posts one generic notification for a simultaneous group.
    final dueTimes = <int>{
      for (final task in tasks)
        if (delivery(task) case final due?)
          if (due.isAfter(now)) due.millisecondsSinceEpoch,
    };
    return jsonEncode([
      for (final due in dueTimes)
        {'task': true, 'due': due, 'start': 22, 'end': 9},
      for (final plan in schedules)
        if (plan.enabled)
          {
            'due': plan.nextRunAt.millisecondsSinceEpoch,
            'start': plan.quietStartHour,
            'end': plan.quietEndHour,
          },
    ]);
  }
}
