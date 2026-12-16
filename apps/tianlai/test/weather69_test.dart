import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_screen.dart';
import 'package:tianlai/companion/local_weather.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

class _OfflineClient extends Fake implements HttpClient {
  late Uri url;
  int calls = 0;
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async {
    calls++;
    url = uri;
    throw const SocketException('offline');
  }
}

void main() {
  sqfliteFfiInit();
  final night = DateTime(2026, 12, 16, 23);
  LocalWeather parse(int code, {Object? day, int degrees = -4, DateTime? at}) {
    final now = at ?? night;
    return LocalWeather.parse(
      jsonEncode({
        'current': {
          'time': now.millisecondsSinceEpoch ~/ 1000,
          'temperature_2m': degrees,
          'weather_code': code,
          'is_day': ?day,
        },
      }),
      now,
    );
  }

  test('23 点晴天零下四度不提示防晒', () {
    final current = parse(0, day: 0);
    expect(current.tip, isNot(contains('防晒')));
    expect(current.tip, contains('保暖'));
  });

  test('用查询地点的昼夜区分晴天、晴夜，资料不足不猜日照或紫外线', () {
    final noon = DateTime(2026, 12, 16, 12);
    final clearDay = parse(0, day: 1, degrees: 20);
    final clearNight = parse(0, day: 0, degrees: 20, at: noon);
    expect(clearDay.icon, Icons.wb_sunny_outlined);
    expect(clearDay.tip, isNot(contains('防晒')));
    expect(clearNight.icon, Icons.nightlight_outlined);
    expect(clearNight.tip, contains('夜间'));
    for (final value in [null, -1, 2, '0']) {
      final unknown = parse(0, day: value, degrees: 20);
      expect(unknown.icon, Icons.thermostat_outlined);
      expect(unknown.tip, isNot(matches(RegExp('防晒|日照|夜间|白天'))));
    }
    expect(parse(2, day: 0).icon, Icons.nights_stay_outlined);
    expect(parse(2, day: 1).icon, Icons.wb_cloudy_outlined);
  });

  test('雾、雨、冻雨、雪和雷雨按天气给提示，低温不覆盖降水', () {
    for (final (code, icon, tip) in [
      (45, Icons.foggy, '雾'),
      (61, Icons.umbrella_outlined, '伞'),
      (66, Icons.ac_unit_outlined, '防滑'),
      (71, Icons.snowing, '积雪'),
      (95, Icons.thunderstorm_outlined, '雷雨'),
    ]) {
      final current = parse(code, day: 0);
      expect(current.icon, icon);
      expect(current.tip, contains(tip));
    }
  });

  test('在原有查询中取得当地昼夜，失败不发第二次请求', () async {
    final client = _OfflineClient();
    await expectLater(
      requestWeather((lat10: 312, lon10: 1215, km: 5, time: night), client),
      throwsA(isA<SocketException>()),
    );
    expect(client.calls, 1);
    expect(
      client.url.queryParameters['current']!.split(','),
      contains('is_day'),
    );
    expect(client.url.queryParameters['latitude'], '31.2');
    expect(client.url.queryParameters['longitude'], '121.5');
  });

  testWidgets('陪伴页晴夜显示月亮，重开详情能核对来源、时间、提示并清除', (tester) async {
    final repo = (await tester.runAsync(
      () => RecordRepository.open(
        inMemoryDatabasePath,
        factory: databaseFactoryFfiNoIsolate,
      ),
    ))!;
    addTearDown(repo.close);
    tianlaiReduceMotionOverride.value = true;
    addTearDown(() => tianlaiReduceMotionOverride.value = false);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CompanionScreen(repository: repo, now: () => night),
      ),
    );
    final entry = find.text('附近天气');
    for (var i = 0; i < 80 && entry.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.tap(entry);
    await tester.pumpAndSettle();
    final current = parse(0, day: 0);
    tester.widget<WeatherScreen>(find.byType(WeatherScreen)).onWeather(current);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final button = find.ancestor(
      of: find.text('晴  -4°C'),
      matching: find.byWidgetPredicate((widget) => widget is TextButton),
    );
    expect(
      find.descendant(
        of: button,
        matching: find.byIcon(Icons.nightlight_outlined),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('防晒'), findsNothing);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text(current.tip), findsOneWidget);
    expect(find.text('Open-Meteo · 手机时间 23:00 · CC BY 4.0'), findsOneWidget);
    await tester.tap(find.text('清除本次天气'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(entry, findsOneWidget);
    expect(find.text('晴  -4°C'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
