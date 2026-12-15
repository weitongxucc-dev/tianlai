import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'agent_contract.dart';

String _digest(List<Object?> values) =>
    sha256.convert(utf8.encode(jsonEncode(values))).toString();

typedef FollowUpMemory = ({String id, int revision});

typedef NotificationSchedule = ({DateTime date, bool timed});

// Only convert numbers immediately paired with a clock unit.
String _clockNumber(Match match) {
  final text = match[0]!.replaceAll('两', '二');
  const digits = '零一二三四五六七八九';
  final tens = text.split('十');
  if (tens.length == 1) return digits.indexOf(text).toString();
  final high = tens.first.isEmpty ? 1 : digits.indexOf(tens.first);
  final low = tens.last.isEmpty ? 0 : digits.indexOf(tens.last);
  return (high * 10 + low).toString();
}

/// The picker's timestamp anchors relative dates. It is never a due time.
NotificationSchedule? notificationSchedule(String text) {
  final header = RegExp(
    r'【当前通知摘录】(\d{4}-\d\d-\d\d \d\d:\d\d)\s+',
  ).firstMatch(text);
  if (header == null) return null;
  final sent = DateTime.tryParse(header[1]!);
  if (sent == null || sent.toString().substring(0, 16) != header[1]) {
    return null;
  }
  final body = text.substring(header.end);
  if (RegExp(r'是否|能否|暂定|待定|[？?]').hasMatch(body)) return null;
  final change = RegExp(r'(?:改期|改|调整|推迟|延期|延后|提前)(?:为|到|至)').firstMatch(body);
  final target = body
      .substring(change?.end ?? 0)
      .replaceAll('明早', '明天早上')
      .replaceAll('明晚', '明天晚上')
      .replaceAll('今晚', '今天晚上');
  if (RegExp(r'取消|另行通知|另行安排|择期|或|左右|下下(?:周|星期)').hasMatch(target)) {
    return null;
  }
  final dates = RegExp(
    r'(今天|明天|大后天|后天)|(?:(\d{4})[年/-])?(\d{1,2})[月/-](\d{1,2})[日号]?'
    r'|([本这下])(?:周|星期)([一二三四五六日天])',
  ).allMatches(target);
  if (dates.length != 1) return null;
  final match = dates.single;
  final DateTime date;
  if (match[1] != null) {
    final offset = ['今天', '明天', '后天', '大后天'].indexOf(match[1]!);
    date = DateTime(sent.year, sent.month, sent.day + offset);
  } else if (match[5] != null) {
    final weekday = '一二三四五六日'.indexOf(match[6]!.replaceAll('天', '日')) + 1;
    final offset = weekday - sent.weekday + (match[5] == '下' ? 7 : 0);
    date = DateTime(sent.year, sent.month, sent.day + offset);
  } else {
    final month = int.parse(match[3]!);
    final day = int.parse(match[4]!);
    final year = match[2] == null
        ? sent.year + (sent.month == 12 && month == 1 ? 1 : 0)
        : int.parse(match[2]!);
    date = DateTime(year, month, day);
    if (date.month != month || date.day != day) return null;
  }
  if (date.year > 2099) return null;
  final tail = target
      .substring(match.end)
      .trimLeft()
      .replaceAll('点零', '点')
      .replaceAllMapped(
        RegExp(r'(?:[一二三四五]?十[一二三四五六七八九]?|[一二两三四五六七八九])(?=[点分])'),
        _clockNumber,
      );
  // "明天的会议延期" only identifies the old appointment.
  if (RegExp(r'改期|推迟|延期|延后').hasMatch(tail)) return null;
  final times = RegExp(
    r'(上午|下午|晚上|早上|中午)?\s*(\d{1,2})(?:[:：](\d{2})|点(半|\d{1,2}分?)?)',
  ).allMatches(tail);
  if (times.isEmpty) {
    if (RegExp(r'\d[:：点时]|上午|下午|早上|中午|晚上').hasMatch(tail)) return null;
    return (date: date, timed: false);
  }
  if (times.length != 1) return null;
  final time = times.single;
  if (RegExp(
    r'^(\d|[一二三]刻|[至到~–—-]\s*\d)',
  ).hasMatch(tail.substring(time.end))) {
    return null;
  }
  var hour = int.parse(time[2]!);
  if (const {'上午', '早上'}.contains(time[1]) && hour >= 12) return null;
  if (time[1] == '晚上' && hour == 12) return null;
  if (time[1] == '中午') {
    if (hour == 1 || hour == 2) hour += 12;
    if (hour < 11 || hour > 14) return null;
  } else if (const {'下午', '晚上'}.contains(time[1]) && hour < 12) {
    hour += 12;
  }
  final raw = time[3] ?? time[4] ?? '0';
  final minute = raw == '半' ? 30 : int.parse(raw.replaceFirst('分', ''));
  if (hour > 23 || minute > 59) return null;
  return (
    date: DateTime(date.year, date.month, date.day, hour, minute),
    timed: true,
  );
}

/// A source is fixed when the editor opens. Editing an excerpt never changes
/// its provenance. Receipt keys contain neither the excerpt nor the batch ID.
final class LocalFollowUpDraft {
  LocalFollowUpDraft._(this.source, this.operationId, [this.memory]);

  final FollowUpMemory? memory;

  // The same lead reopens its task. Later conversations can reuse this memory.
  factory LocalFollowUpDraft.fromMemory(
    String messageId,
    FollowUpMemory memory,
  ) => LocalFollowUpDraft._(
    '记忆',
    'follow-up:${_digest(['memory', messageId, memory.id, memory.revision])}',
    memory,
  );

  factory LocalFollowUpDraft.fromText(String text, {String? batchId}) {
    final marker = RegExp(r'【(短信|当前通知|联系人|文件|系统分享)摘录】').firstMatch(text);
    final source = batchId != null ? '系统分享' : marker?.group(1) ?? '对话草稿';
    // The phone picker supplies a timestamp and the selected notification.
    // Two separately shared batches may intentionally have identical text.
    final key = batchId != null
        ? ['share', batchId]
        : source == '当前通知'
        ? ['notification', text.substring(marker!.start).trim()]
        : ['draft', const Uuid().v4()];
    return LocalFollowUpDraft._(source, 'follow-up:${_digest(key)}');
  }

  final String source;
  final String operationId;

  // The text picker can return identical excerpts from different apps. Only
  // the person reviewing them can decide that this is a different errand.
  // Keep that choice reproducible on retry without storing another excerpt.
  LocalFollowUpDraft nextNotification() {
    if (source != '当前通知') throw StateError('需要先选择手机通知。');
    return LocalFollowUpDraft._(
      source,
      'follow-up:${_digest(['another-notification', operationId])}',
    );
  }

  /// Only the current reviewed fields are bound to a confirmation. A different
  /// edit cannot claim an earlier write's success.
  LocalFollowUpConfirmation review({
    required String excerpt,
    required String title,
    required DateTime? at,
    required String? day,
  }) => LocalFollowUpConfirmation._(
    operationId: operationId,
    memory: memory,
    source: source,
    title: title.trim(),
    at: at,
    day: day,
    fingerprint: _digest([
      operationId,
      source,
      excerpt.trim(),
      title.trim(),
      at?.millisecondsSinceEpoch,
      day,
    ]),
  );
}

final class LocalFollowUpConfirmation {
  const LocalFollowUpConfirmation._({
    required this.operationId,
    required this.memory,
    required this.source,
    required this.title,
    required this.at,
    required this.day,
    required this.fingerprint,
  });
  final FollowUpMemory? memory;
  final String operationId, source, title, fingerprint;
  final DateTime? at;
  final String? day;
}

typedef FollowUpReceipt = ({
  String taskId,
  AgentTaskStatus status,
  bool replayed,
});
