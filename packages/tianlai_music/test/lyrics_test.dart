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
}
