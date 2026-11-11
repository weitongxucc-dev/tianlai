class LyricLine {
  const LyricLine(this.time, this.text);

  final Duration time;
  final String text;
}

class Lyrics {
  const Lyrics(this.lines);

  final List<LyricLine> lines;

  factory Lyrics.parse(String source) {
    final stamps = RegExp(r'\[(\d{1,6}):([0-5]\d)(?:[.:](\d{1,3}))?\]');
    final offsetMatch = RegExp(
      r'\[offset:\s*([+-]?\d{1,9})\]',
      caseSensitive: false,
    ).allMatches(source).lastOrNull;
    final offset = int.tryParse(offsetMatch?.group(1) ?? '') ?? 0;
    final grouped = <int, List<String>>{};
    for (final raw
        in source.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'))) {
      final matches = stamps.allMatches(raw).toList();
      if (matches.isEmpty) continue;
      final text = raw.substring(matches.last.end).trim();
      if (text.isEmpty) continue;
      for (final match in matches) {
        final fraction = (match.group(3) ?? '').padRight(3, '0');
        final millis =
            int.parse(match.group(1)!) * 60000 +
            int.parse(match.group(2)!) * 1000 +
            int.parse(fraction) +
            offset;
        grouped.putIfAbsent(millis < 0 ? 0 : millis, () => []).add(text);
      }
    }
    final times = grouped.keys.toList()..sort();
    return Lyrics(
      List.unmodifiable(
        times.map(
          (time) => LyricLine(
            Duration(milliseconds: time),
            grouped[time]!.join('\n'),
          ),
        ),
      ),
    );
  }

  int activeIndex(Duration position) {
    var lower = 0;
    var upper = lines.length;
    while (lower < upper) {
      final middle = (lower + upper) ~/ 2;
      if (lines[middle].time <= position) {
        lower = middle + 1;
      } else {
        upper = middle;
      }
    }
    return lower - 1;
  }
}
