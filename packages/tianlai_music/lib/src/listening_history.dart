import 'dart:convert';
import 'dart:io';

/// 只累计实际观测到的连续位置增量。缓冲、跳转和观测中断会重新取样。
class ListeningMeter {
  ({DateTime at, String songId, Duration position, bool advancing})? _previous;

  Duration sample({
    required DateTime at,
    required String? songId,
    required Duration position,
    required bool advancing,
    required bool valid,
  }) {
    final previous = _previous;
    _previous = songId == null || !valid
        ? null
        : (at: at, songId: songId, position: position, advancing: advancing);
    if (previous == null ||
        _previous == null ||
        !previous.advancing ||
        previous.songId != songId) {
      return Duration.zero;
    }
    final elapsed = at.difference(previous.at);
    final advanced = position - previous.position;
    if (elapsed <= Duration.zero ||
        elapsed > const Duration(seconds: 10) ||
        advanced <= Duration.zero ||
        advanced > elapsed + const Duration(milliseconds: 250)) {
      return Duration.zero;
    }
    return advanced <= elapsed ? advanced : elapsed;
  }
}

/// 存本机量得的时长，与旧版最近播放列表独立保存。
class ListeningHistory {
  ListeningHistory(this.file);

  final File file;
  final Map<int, int> _days = {};
  bool _dirty = false;
  bool _canSave = true;
  String? failure;

  static int _dateKey(DateTime date) =>
      date.year * 10000 + date.month * 100 + date.day;

  Duration? thisWeek(DateTime now) {
    final local = now.toLocal();
    final start = _dateKey(
      DateTime(local.year, local.month, local.day - local.weekday + 1),
    );
    final today = _dateKey(local);
    var total = 0;
    for (final day in _days.entries) {
      if (day.key >= start && day.key <= today) total += day.value;
    }
    return total == 0 ? null : Duration(microseconds: total);
  }

  void add(DateTime at, Duration duration) {
    if (duration <= Duration.zero) return;
    final end = at.toLocal();
    final midnight = DateTime(end.year, end.month, end.day);
    final beforeMidnight = duration - end.difference(midnight);
    if (beforeMidnight > Duration.zero) {
      _addDay(DateTime(end.year, end.month, end.day - 1), beforeMidnight);
      _addDay(end, duration - beforeMidnight);
    } else {
      _addDay(end, duration);
    }
    final oldest = _dateKey(DateTime(end.year, end.month, end.day - 13));
    _days.removeWhere((day, _) => day < oldest);
    _dirty = true;
  }

  void _addDay(DateTime date, Duration amount) {
    if (amount == Duration.zero) return;
    _days.update(
      _dateKey(date),
      (previous) => previous + amount.inMicroseconds,
      ifAbsent: () => amount.inMicroseconds,
    );
  }

  Future<void> open() async {
    try {
      if (!await file.exists()) return;
      if (await file.length() > 4096) {
        throw const FormatException('聆听统计文件过大');
      }
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (data['version'] != 1) throw const FormatException('聆听统计版本无效');
      final days = data['days'] as Map<String, dynamic>;
      final parsed = <int, int>{};
      for (final entry in days.entries) {
        final day = int.parse(entry.key);
        final date = DateTime(day ~/ 10000, day ~/ 100 % 100, day % 100);
        final elapsed = entry.value as int;
        if (day < 19700101 ||
            day > 99991231 ||
            _dateKey(date) != day ||
            elapsed <= 0 ||
            elapsed > const Duration(days: 2).inMicroseconds) {
          throw const FormatException('聆听统计条目无效');
        }
        parsed[day] = elapsed;
      }
      _days.addAll(parsed);
    } on FileSystemException {
      _canSave = false;
      failure = '无法读取本机聆听统计';
    } on FormatException {
      await _preserveInvalidFile();
    } on TypeError {
      await _preserveInvalidFile();
    }
  }

  Future<void> _preserveInvalidFile() async {
    failure = '过往聆听统计无法读取';
    try {
      await file.rename(
        '${file.path}.corrupt-${DateTime.now().microsecondsSinceEpoch}',
      );
    } on FileSystemException {
      _canSave = false;
    }
  }

  Future<void> save() async {
    if (!_dirty || !_canSave) return;
    _dirty = false;
    final temporary = File('${file.path}.pending');
    try {
      await temporary.writeAsString(
        jsonEncode({
          'version': 1,
          'days': {for (final day in _days.entries) '${day.key}': day.value},
        }),
        flush: true,
      );
      await temporary.rename(file.path);
      failure = null;
    } on FileSystemException {
      _dirty = true;
      failure = '本机聆听统计未保存';
      try {
        await temporary.delete();
      } on FileSystemException {
        // 临时副本可能还没创建，下次保存仍使用此路径。
      }
    }
  }
}
