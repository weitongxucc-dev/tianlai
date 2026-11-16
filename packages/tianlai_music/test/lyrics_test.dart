import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/lyrics.dart';

void main() {
  test(
    'LRC supports BOM, CRLF, hundredths, milliseconds and repeated timestamps',
    () {
      final lyrics = Lyrics.parse(
        '\uFEFF[ti:标题]\r\n[00:01.25][00:03.125]第一句\r\n'
        '[00:02.5]第二句\r\n[00:03.125]同一时刻的译文',
      );
      expect(lyrics.lines.map((line) => line.time.inMilliseconds), [
        1250,
        2500,
        3125,
      ]);
      expect(lyrics.lines.last.text, '第一句\n同一时刻的译文');
      expect(lyrics.activeIndex(const Duration(milliseconds: 1249)), -1);
      expect(lyrics.activeIndex(const Duration(milliseconds: 1250)), 0);
      expect(lyrics.activeIndex(const Duration(seconds: 20)), 2);
    },
  );

  test(
    'global offset applies regardless of tag location; negative times clamp to zero',
    () {
      final lyrics = Lyrics.parse('[00:00.10]开头\n[00:01]后文\n[offset:-500]');
      expect(lyrics.lines.map((line) => line.time.inMilliseconds), [0, 500]);
      final shifted = Lyrics.parse('[OFFSET:+250]\n[01:02:05]冒号小数');
      expect(shifted.lines.single.time.inMilliseconds, 62300);
    },
  );

  test(
    'untimed text stays visible but never masquerades as synchronized lyrics',
    () {
      final plain = Lyrics.parse('\uFEFF第一句\r\n\r\n第二句\r\n');
      expect(plain.synced, isFalse);
      expect(plain.lines.map((line) => line.text), ['第一句', '', '第二句']);
      expect(plain.activeIndex(const Duration(seconds: 30)), -1);

      final invalid = Lyrics.parse('[00:99]坏时间\n[ar:艺人]\n普通文本');
      expect(invalid.synced, isFalse);
      expect(invalid.lines.length, 3);

      expect(Lyrics.parse('').lines, isEmpty);
      expect(Lyrics.parse('[00:01]一句').synced, isTrue);
    },
  );

  test('plain lyrics drop the outer blank fill but keep paragraph gaps', () {
    final lyrics = Lyrics.plain('\nA\n\nB\n\n');
    expect(lyrics.lines.map((line) => line.text), ['A', '', 'B']);
  });

  test(
    'song offset shifts highlight and tap target in opposite directions',
    () {
      final lyrics = Lyrics.parse('[00:01.50]第一句\n[00:03]第二句');

      // 正偏移：歌词整体延后，1.8s 时仍停在开头，2.0s 才进入第一句。
      expect(
        lyrics.activeIndexAt(
          const Duration(milliseconds: 1800),
          const Duration(milliseconds: 500),
        ),
        -1,
      );
      expect(
        lyrics.activeIndexAt(
          const Duration(seconds: 2),
          const Duration(milliseconds: 500),
        ),
        0,
      );

      // 负偏移：歌词提前，1.0s 已高亮第一句。
      expect(
        lyrics.activeIndexAt(
          const Duration(seconds: 1),
          const Duration(milliseconds: -500),
        ),
        0,
      );

      // 点行定位到 lyricTime + offset，与高亮保持一致。
      expect(
        lyrics.seekTimeAt(0, const Duration(milliseconds: 500)),
        const Duration(seconds: 2),
      );
      expect(
        lyrics.seekTimeAt(1, const Duration(milliseconds: -500)),
        const Duration(milliseconds: 2500),
      );
    },
  );

  test(
    'song offset clamps to ±30 seconds and stacks on embedded LRC offset',
    () {
      expect(clampLyricsOffset(const Duration(seconds: 31)), lyricsOffsetLimit);
      expect(
        clampLyricsOffset(const Duration(seconds: -31)),
        -lyricsOffsetLimit,
      );
      expect(
        clampLyricsOffset(const Duration(milliseconds: 29500)),
        const Duration(milliseconds: 29500),
      );

      final lyrics = Lyrics.parse('[offset:1000]\n[00:02]第一句');
      // 解析时已经应用内嵌 [offset:]，歌曲偏移再叠加在解析结果之上。
      expect(lyrics.lines.single.time, const Duration(seconds: 3));
      expect(
        lyrics.activeIndexAt(
          const Duration(seconds: 3),
          const Duration(milliseconds: 500),
        ),
        -1,
      );
      expect(
        lyrics.seekTimeAt(0, const Duration(milliseconds: -500)),
        const Duration(milliseconds: 2500),
      );
    },
  );

  test('plain text ignores song offset and never activates a line', () {
    final plain = Lyrics.parse('第一句\n第二句');
    expect(
      plain.activeIndexAt(
        const Duration(seconds: 30),
        const Duration(seconds: -30),
      ),
      -1,
    );
    expect(
      plain.activeIndexAt(const Duration(seconds: 30), lyricsOffsetLimit),
      -1,
    );
  });
}
