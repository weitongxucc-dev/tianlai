import 'dart:convert';

import 'package:flutter/services.dart';

import 'agent_scheduler.dart';

/// The OS only needs the outstanding windows. SQLite remains authoritative
/// for task creation, quiet deferrals and deduplication on resume.
class ReviewReminders {
  static const channel = MethodChannel('app.yanzhen.tianlai/review');

  static Future<String> status() async =>
      await channel.invokeMethod<String>('status') ?? 'off';

  static Future<String> setEnabled(bool enabled) async =>
      await channel.invokeMethod<String>(enabled ? 'enable' : 'disable') ??
      'off';

  static Future<bool> foreground() async =>
      await channel.invokeMethod<bool>('foreground') ?? false;

  static Future<void> background(List<AgentSchedule> schedules) =>
      channel.invokeMethod<void>(
        'background',
        jsonEncode([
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
