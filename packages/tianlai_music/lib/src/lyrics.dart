/// 单首歌的歌词偏移上限：±30 秒。
const lyricsOffsetLimit = Duration(seconds: 30);

/// 用户每次调节的歌词偏移步长。
const lyricsOffsetStep = Duration(milliseconds: 500);

/// 把歌曲偏移限制在 [lyricsOffsetLimit] 内；正偏移表示歌词整体延后。
Duration clampLyricsOffset(Duration value) => value > lyricsOffsetLimit
    ? lyricsOffsetLimit
    : value < -lyricsOffsetLimit
    ? -lyricsOffsetLimit
    : value;

class LyricLine {
  const LyricLine(this.time, this.text);

  final Duration time;
  final String text;
}

class Lyrics {
  const Lyrics(this.lines, {this.synced = false});

  final List<LyricLine> lines;

  /// 有可用的 `[mm:ss.xx]` 时间轴时才跟随播放高亮；纯文本歌词只展示。
  final bool synced;

  factory Lyrics.parse(String source) {
    final stamps = RegExp(r'\[(\d{1,6}):([0-5]\d)(?:[.:](\d{1,3}))?\]');
    final offsetMatch = RegExp(
      r'\[offset:\s*([+-]?\d{1,9})\]',
      caseSensitive: false,
    ).allMatches(source).lastOrNull;
    final offset = int.tryParse(offsetMatch?.group(1) ?? '') ?? 0;
    final grouped = <int, List<String>>{};
    for (final raw in source.replaceFirst('﻿', '').split(RegExp(r'\r?\n'))) {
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
    if (grouped.isEmpty) return Lyrics.plain(source);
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
      synced: true,
    );
  }

  /// 内嵌或手选的纯文本歌词：保留空行分隔段落，不参与时间轴定位。
  factory Lyrics.plain(String source) {
    final lines = source
        .replaceFirst('﻿', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.trim())
        .toList();
    while (lines.isNotEmpty && lines.first.isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return Lyrics(
      List.unmodifiable([
        for (final line in lines) LyricLine(Duration.zero, line),
      ]),
    );
  }

  int activeIndex(Duration position) {
    if (!synced) return -1;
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

  /// 高亮与自动滚动使用 `position - offset`：
  /// 正偏移表示歌词整体延后，负偏移表示提前。
  int activeIndexAt(Duration position, Duration offset) =>
      activeIndex(position - offset);

  /// 点歌词定位到 `lyricTime + offset`，与 [activeIndexAt] 保持同一语义。
  Duration seekTimeAt(int index, Duration offset) => lines[index].time + offset;
}
