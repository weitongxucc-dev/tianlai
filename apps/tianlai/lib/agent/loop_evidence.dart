import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A bounded view of a fresh, authorized task read. Item text is untrusted
/// source data. The caller must keep it separate from model instructions.
abstract final class LoopEvidence {
  static const _maxItems = 3;
  static const _maxLength = 320;
  static const _textBoundary = '\n\n';
  static const _sources = {
    'search_records': '手札',
    'get_record': '手札',
    'query_life_metrics': '生活数据',
    'search_album_photos': '照片相关文字',
    'search_music_notes': '音乐随感',
    'list_active_memories': '已确认记忆',
  };

  static final _date = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
  static final _dateHeading = RegExp(
    r'^(记录日期|拍摄日期|随感日期) ([0-9]{4}-[0-9]{2}-[0-9]{2}|未知)(（关联手札标题）)?(?: · |$)',
  );
  static final _metricNumber = RegExp(r'[0-9]+(?:\.[0-9]+)?(?:e[+-]?[0-9]+)?');
  static final _localPath = RegExp(
    r'''(?:file:|content:|data:image/|<img\b|!\[[^\r\n]*\]\(|[a-z]:[/\\]|\\\\|'''
    r'''/(?:data|storage|sdcard|mnt|tmp|home|Users|private|var)/|'''
    r'''(?:^|[\s"'“‘(<（：:，,=])(?:/|~[/\\]|\.{1,2}[/\\])(?=\S))''',
    caseSensitive: false,
  );

  static Map<String, Object?> observe(
    int step,
    Map<String, Object?>? data, {
    Map<String, DateTime> recordDates = const {},
  }) {
    if (step < 1) throw ArgumentError.value(step, 'step', 'Must be positive');

    final name = data?['tool'];
    final tool = name is String && _sources.containsKey(name) ? name : null;
    final items = <String>[];
    final clippedDigests = <String, String>{};
    var state = 'unavailable';
    var truncated = false;
    if (tool != null && data != null) {
      final rows = switch (tool) {
        'search_records' => data['records'],
        'get_record' => data['record'] is Map ? [data['record']] : null,
        'search_album_photos' => data['photos'],
        'search_music_notes' => data['notes'],
        'list_active_memories' => data['memories'],
        'query_life_metrics' => _metricRows(data['metrics']),
        _ => null,
      };
      final possibleMatches = data['possibleMatches'];
      if (rows is List &&
          (tool != 'list_active_memories' ||
              possibleMatches == null ||
              possibleMatches is bool)) {
        final ordered = tool == 'query_life_metrics' ? rows.reversed : rows;
        for (final row in ordered) {
          if (row is! Map) continue;
          final item = switch (tool) {
            'search_records' || 'get_record' => _dated(
              '记录日期',
              recordDates[row['id']]?.toIso8601String().split('T').first,
              _recordText(row),
            ),
            'search_music_notes' => _dated(
              '随感日期',
              row['occurredDate'],
              _recordText(row, music: true),
            ),
            'search_album_photos' => _photoItem(row),
            'list_active_memories' => _text(row['text']),
            'query_life_metrics' => _metricItem(row),
            _ => null,
          };
          if (item == null) continue;
          if (items.length == _maxItems) {
            truncated = true;
            break;
          }
          if (item.length > _maxLength) {
            // TaskLoop fingerprints the local observation. A correction past
            // the visible prefix must invalidate its answer too. Neither
            // decision nor review includes these digests in model inputs.
            clippedDigests['${items.length + 1}'] = sha256
                .convert(utf8.encode(item))
                .toString();
            var end = _maxLength;
            final last = item.codeUnitAt(end - 1);
            if (last >= 0xd800 && last <= 0xdbff) end--;
            items.add(item.substring(0, end).trimRight());
            truncated = true;
          } else {
            items.add(item);
          }
        }
        state = items.isEmpty
            ? 'empty'
            : tool == 'list_active_memories' && possibleMatches == true
            ? 'leads'
            : 'available';
      }
    }
    return {
      'step': step,
      'tool': tool,
      if (_validDate(data?['recordDay']) case final String day)
        'recordDay': day,
      'state': state,
      'items': items,
      'truncated': truncated,
      if (clippedDigests.isNotEmpty) 'localClippedDigests': clippedDigests,
    };
  }

  static Object? _metricRows(Object? value) =>
      value is Map ? value['items'] : null;

  static String? _recordText(Map row, {bool music = false}) {
    var title = _text(row['title']);
    final songTitle = row['songTitle'];
    if (music &&
        (title == '音乐随感' ||
            (songTitle is String && title == '《$songTitle》随感'))) {
      title = null;
    }
    final body = _text(row['body']);
    if (title == null || body == null || title == body) return body ?? title;
    return '$title$_textBoundary$body';
  }

  static String? _validDate(Object? value) {
    if (value is! String || !_date.hasMatch(value)) return null;
    final parsed = DateTime.tryParse(value);
    return parsed?.toIso8601String().startsWith('${value}T') == true
        ? value
        : null;
  }

  static String? _photoItem(Map row) {
    final note = _text(row['noteExcerpt']) ?? _text(row['caption']);
    final linked = note == null ? _text(row['linkedRecordTitle']) : null;
    return _dated(
      '拍摄日期',
      row['capturedDate'],
      note ?? linked,
      suffix: linked == null ? '' : '（关联手札标题）',
    );
  }

  static String? _dated(
    String label,
    Object? date,
    String? text, {
    String suffix = '',
  }) {
    final day = _validDate(date);
    if (day == null) {
      // An undated body may itself begin with a date heading. Keep that
      // literal text from being read back as a generated source date.
      return text != null && _dateHeading.hasMatch(text)
          ? '$label 未知$suffix · $text'
          : text;
    }
    return text == null ? '$label $day' : '$label $day$suffix · $text';
  }

  /// Task decisions cite a whole displayed item. Only its generated heading
  /// dates the source. A search scope or a date in the body never does.
  static Map<String, String>? citationContext(Object? tool, String item) {
    final source = _sources[tool];
    if (source == null) return null;
    final heading = _dateHeading.firstMatch(item);
    final day = switch (tool) {
      'query_life_metrics' => _validDate(item.split(' ').first),
      'search_records' ||
      'get_record' when heading?[1] == '记录日期' => _validDate(heading?[2]),
      'search_album_photos' when heading?[1] == '拍摄日期' => _validDate(
        heading?[2],
      ),
      'search_music_notes' when heading?[1] == '随感日期' => _validDate(
        heading?[2],
      ),
      _ => null,
    };
    return {
      'source':
          tool == 'search_album_photos' && day != null && heading?[3] != null
          ? '照片关联手札标题'
          : source,
      'sourceDay': ?day,
    };
  }

  static String? _text(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty || _localPath.hasMatch(text) ? null : text;
  }

  static int? _nonNegativeInt(Object? value) =>
      value is int && value >= 0 ? value : null;

  static int? _positiveInt(Object? value) =>
      value is int && value > 0 ? value : null;

  static String? _metricItem(Map row) {
    final date = _validDate(row['date']);
    if (date == null) return null;

    final systolic = _positiveInt(row['systolic']);
    final diastolic = _positiveInt(row['diastolic']);
    final pulse = _positiveInt(row['pulse']);
    final steps = _nonNegativeInt(row['steps']);
    final weight = row['weightKg'];
    final dietCount = _nonNegativeInt(row['dietCount']);
    final values = [
      if (systolic != null && diastolic != null)
        '血压 $systolic/$diastolic mmHg'
      else ...[
        if (systolic != null) '收缩压 $systolic mmHg',
        if (diastolic != null) '舒张压 $diastolic mmHg',
      ],
      if (pulse != null) '脉搏 $pulse 次/分钟',
      if (weight is num && weight.isFinite && weight > 0) '体重 $weight 千克',
      if (steps != null) '步数 $steps 步',
      if (dietCount != null) '饮食记录 $dietCount 条',
    ];
    return values.isEmpty ? null : '$date ${values.join('，')}';
  }

  /// Validates a literal source excerpt or a complete value within one
  /// displayed metric reading. Headings and separators provide context.
  /// The caller still needs to check whether the quote entails the answer.
  static bool supports(
    List<Map<String, Object?>> observations,
    int step,
    String quote,
  ) {
    if (step < 1 || quote.trim().isEmpty || quote.length > _maxLength) {
      return false;
    }
    Map<String, Object?>? observation;
    for (final candidate in observations) {
      if (candidate['step'] != step) continue;
      if (observation != null) return false;
      observation = candidate;
    }
    if (observation?['state'] != 'available' ||
        !_sources.containsKey(observation?['tool'])) {
      return false;
    }
    final items = observation?['items'];
    if (items is! List) return false;
    final tool = observation?['tool'];
    for (final item in items.whereType<String>()) {
      if (quote == item && tool == 'query_life_metrics') {
        final first = item.substring(item.indexOf(' ') + 1).split('，').first;
        if (_supportsMetric(item, first)) return true;
      }
      if (tool == 'query_life_metrics') {
        if (_supportsMetric(item, quote)) return true;
      } else {
        final text = tool == 'list_active_memories'
            ? item
            : item.replaceFirst(_dateHeading, '');
        if (quote == item && text.trim().isNotEmpty) return true;
        final parts =
            tool == 'list_active_memories' || tool == 'search_album_photos'
            ? [text]
            : text.split(_textBoundary);
        if (parts.any((part) => part.contains(quote))) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _supportsMetric(String item, String quote) {
    final split = item.indexOf(' ');
    if (split < 0 || _validDate(item.substring(0, split)) == null) return false;
    for (final reading in item.substring(split + 1).split('，')) {
      final numbers = _metricNumber.allMatches(reading).toList();
      for (
        var start = reading.indexOf(quote);
        start >= 0;
        start = reading.indexOf(quote, start + 1)
      ) {
        final end = start + quote.length;
        final covered = numbers.where((n) => n.start < end && n.end > start);
        if (covered.isNotEmpty &&
            covered.every((n) => n.start >= start && n.end <= end)) {
          return true;
        }
      }
    }
    return false;
  }
}
