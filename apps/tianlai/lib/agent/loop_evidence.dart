/// A bounded view of a fresh, authorized task read. Item text is untrusted
/// source data. The caller must keep it separate from model instructions.
abstract final class LoopEvidence {
  static const _maxItems = 3;
  static const _maxLength = 320;
  static const _tools = {
    'search_records',
    'get_record',
    'query_life_metrics',
    'search_album_photos',
    'search_music_notes',
    'list_active_memories',
  };

  static final _date = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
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
    final tool = name is String && _tools.contains(name) ? name : null;
    final items = <String>[];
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
          var item = switch (tool) {
            'search_records' ||
            'get_record' ||
            'search_music_notes' => _text(row['body']) ?? _text(row['title']),
            'search_album_photos' =>
              _text(row['noteExcerpt']) ??
                  _text(row['caption']) ??
                  _text(row['linkedRecordTitle']),
            'list_active_memories' => _text(row['text']),
            'query_life_metrics' => _metricItem(row),
            _ => null,
          };
          if (item == null) continue;
          if (tool == 'get_record' || tool == 'search_records') {
            final date = recordDates[row['id']];
            if (date != null) {
              final day = date.toIso8601String().substring(0, 10);
              item = '记录日期 $day · $item';
            }
          }
          if (items.length == _maxItems) {
            truncated = true;
            break;
          }
          if (item.length > _maxLength) {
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
      'state': state,
      'items': items,
      'truncated': truncated,
    };
  }

  static Object? _metricRows(Object? value) =>
      value is Map ? value['items'] : null;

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
    final date = row['date'];
    if (date is! String || !_date.hasMatch(date)) return null;
    final day = DateTime.tryParse(date);
    if (day == null || !day.toIso8601String().startsWith('${date}T')) {
      return null;
    }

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

  /// Validates literal membership in a single available item. This does not
  /// check whether the quote entails a proposed answer.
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
        !_tools.contains(observation?['tool'])) {
      return false;
    }
    final items = observation?['items'];
    return items is List &&
        items.whereType<String>().any((item) => item.contains(quote));
  }
}
