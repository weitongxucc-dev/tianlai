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
    if (at.hour >= 22 || at.hour < 9) {
      return DateTime(at.year, at.month, at.day + (at.hour >= 22 ? 1 : 0), 9);
    }
    return at;
  }

  static Future<void> background(
    List<AgentSchedule> schedules, {
    List<FollowUp> tasks = const [],
  }) => channel.invokeMethod<void>(
    'background',
    jsonEncode([
      for (final task in tasks)
        if (delivery(task) case final due?)
          if (due.isAfter(DateTime.now()))
            {
              'task': true,
              'due': due.millisecondsSinceEpoch,
              'start': 22,
              'end': 9,
            },
      for (final plan in schedules)
        if (plan.enabled)
          {
            'due': plan.nextRunAt.millisecondsSinceEpoch,
            'start': plan.quietStartHour,
            'end': plan.quietEndHour,
          },
    ]),
  );
}
