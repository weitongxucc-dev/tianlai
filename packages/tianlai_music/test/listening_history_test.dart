import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/listening_history.dart';

void main() {
  test(
    'measures continuous play and excludes seeks, pauses and unobserved gaps',
    () {
      final meter = ListeningMeter();
      final start = DateTime(2026, 7, 6, 12);
      Duration sample(
        int elapsedMs,
        int positionMs, {
        String song = 'first',
        bool playing = true,
        bool valid = true,
      }) => meter.sample(
        at: start.add(Duration(milliseconds: elapsedMs)),
        songId: song,
        position: Duration(milliseconds: positionMs),
        advancing: playing,
        valid: valid,
      );

      expect(sample(0, 0), Duration.zero);
      expect(sample(1000, 950), const Duration(milliseconds: 950));
      expect(sample(2000, 950, valid: false), Duration.zero);
      expect(sample(3000, 950), Duration.zero);
      expect(sample(4000, 1950), const Duration(seconds: 1));
      // 跳过的进度不计入聆听，短距离跳转也由播放器标记为无效样本。
      expect(sample(5000, 25000), Duration.zero);
      expect(sample(5200, 25100, valid: false), Duration.zero);
      expect(sample(5300, 25100), Duration.zero);
      expect(
        sample(5800, 25500, playing: false),
        const Duration(milliseconds: 400),
      );
      expect(sample(6000, 25500, playing: false), Duration.zero);
      expect(sample(7000, 25700), Duration.zero);
      expect(sample(18001, 36000), Duration.zero);
      expect(sample(19001, 0, song: 'next'), Duration.zero);
      expect(sample(20001, 1000, song: 'next'), const Duration(seconds: 1));
    },
  );

  test(
    'splits listening at local Monday and retains recorded totals on reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('tianlai_listening_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/listening.json');
      final history = ListeningHistory(file);
      await history.open();
      final sunday = DateTime(2026, 7, 5, 23, 59, 59);
      final monday = DateTime(2026, 7, 6, 0, 0, 1);
      expect(history.thisWeek(monday), isNull);
      history.add(monday, const Duration(seconds: 2));
      history.add(
        monday.add(const Duration(minutes: 1)),
        const Duration(seconds: 3),
      );
      expect(history.thisWeek(sunday), const Duration(seconds: 1));
      expect(history.thisWeek(monday), const Duration(seconds: 4));
      await history.save();

      final reopened = ListeningHistory(file);
      await reopened.open();
      expect(reopened.thisWeek(monday), const Duration(seconds: 4));
      expect(reopened.thisWeek(DateTime(2026, 7, 13)), isNull);
    },
  );

  test(
    'corrupt history is preserved and a fresh measurement can be saved',
    () async {
      final dir = await Directory.systemTemp.createTemp('tianlai_listening_');
      addTearDown(() => dir.delete(recursive: true));
      final file = await File(
        '${dir.path}/listening.json',
      ).writeAsString('坏数据');
      final history = ListeningHistory(file);
      await history.open();
      final now = DateTime(2026, 7, 6, 12);
      expect(history.thisWeek(now), isNull);
      expect(history.failure, contains('无法读取'));
      final retained = await dir.list().single as File;
      expect(await retained.readAsString(), '坏数据');
      history.add(now, const Duration(seconds: 2));
      await history.save();
      expect(history.failure, isNull);
      expect(await retained.readAsString(), '坏数据');
    },
  );
}
