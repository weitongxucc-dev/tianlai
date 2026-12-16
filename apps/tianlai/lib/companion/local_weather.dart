import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../agent/phone_sources_screen.dart';
import '../ui/app_theme.dart';

typedef Area = ({int lat10, int lon10, int km, DateTime time});

String _degree(int tenths) => (tenths / 10).toStringAsFixed(1);
String _clock(DateTime time) => time.toLocal().toString().substring(11, 16);

class LocalWeather {
  const LocalWeather(
    this.time,
    this.degrees,
    this.condition,
    this.tip, {
    this.icon = Icons.thermostat_outlined,
  });
  final DateTime time;
  final int degrees;
  final String condition;
  final String tip;
  final IconData icon;

  bool fresh(DateTime now) =>
      DateUtils.isSameDay(now, time) &&
      now.difference(time).inMinutes >= -5 &&
      now.difference(time).inMinutes < 60;

  static LocalWeather parse(String body, DateTime now) {
    final data = jsonDecode(body);
    if (data case {
      'current': {
        'temperature_2m': final num degrees,
        'time': final int seconds,
        'weather_code': final int code,
      },
    }) {
      if (seconds < 0 ||
          seconds > 4102444800 ||
          !degrees.isFinite ||
          degrees < -100 ||
          degrees > 70) {
        throw const FormatException();
      }
      // 当地昼夜以天气观测为准。手机时钟和晴天都不能说明紫外线强度。
      final daylight = switch (data['current']['is_day']) {
        1 => true,
        0 => false,
        _ => null,
      };
      final outing = degrees <= 0
          ? '气温低，出门注意保暖'
          : daylight == false
          ? '夜间出门，留意路面照明'
          : '出门可按气温添减衣物';
      final (condition, tip, icon) = switch (code) {
        0 => (
          '晴',
          outing,
          switch (daylight) {
            true => Icons.wb_sunny_outlined,
            false => Icons.nightlight_outlined,
            null => Icons.thermostat_outlined,
          },
        ),
        1 || 2 => (
          '多云',
          outing,
          daylight == false
              ? Icons.nights_stay_outlined
              : Icons.wb_cloudy_outlined,
        ),
        3 => ('阴', outing, Icons.cloud_rounded),
        45 || 48 => ('有雾', '有雾，路上慢一些', Icons.foggy),
        51 ||
        53 ||
        55 ||
        61 ||
        63 ||
        65 ||
        80 ||
        81 ||
        82 => ('有雨', '出门记得带伞', Icons.umbrella_outlined),
        56 || 57 || 66 || 67 => ('冻雨', '路面可能结冰，注意防滑', Icons.ac_unit_outlined),
        71 || 73 || 75 || 77 || 85 || 86 => ('有雪', '留意积雪，穿防滑鞋', Icons.snowing),
        95 ||
        96 ||
        99 => ('雷雨', '留意当地预警，尽量避开雷雨时段', Icons.thunderstorm_outlined),
        _ => throw const FormatException(),
      };
      final weather = LocalWeather(
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        degrees.round(),
        condition,
        tip,
        icon: icon,
      );
      if (weather.fresh(now)) return weather;
    }
    throw const FormatException();
  }
}

Future<LocalWeather> requestWeather(Area area, HttpClient client) async {
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': _degree(area.lat10),
    'longitude': _degree(area.lon10),
    'current': 'temperature_2m,weather_code,is_day',
    'timeformat': 'unixtime',
  });
  final request = await client.getUrl(uri);
  request.followRedirects = false;
  final response = await request.close();
  if (response.statusCode != 200) throw const HttpException('天气服务不可用');
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    if (bytes.length + chunk.length > 16384) throw const FormatException();
    bytes.add(chunk);
  }
  return LocalWeather.parse(utf8.decode(bytes.takeBytes()), DateTime.now());
}

class WeatherScreen extends StatefulWidget {
  const WeatherScreen({
    super.key,
    this.current,
    this.fetch = requestWeather,
    required this.onWeather,
  });
  final LocalWeather? current;
  final ValueChanged<LocalWeather?> onWeather;
  final Future<LocalWeather> Function(Area, HttpClient) fetch;

  @override
  State<WeatherScreen> createState() => _WeatherState();
}

class _WeatherState extends State<WeatherScreen> with WidgetsBindingObserver {
  Area? area;
  late LocalWeather? weather = widget.current;
  HttpClient? client;
  String? error;
  String? progress;
  int epoch = 0;
  Timer? expiry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    expiry = Timer.periodic(const Duration(seconds: 15), (_) {
      if (area != null && !_valid(area!) ||
          weather != null && !weather!.fresh(DateTime.now())) {
        _clear('本次信息已过期，请重新获取。');
      }
    });
  }

  bool _valid(Area fix) {
    final now = DateTime.now();
    return DateUtils.isSameDay(now, fix.time) &&
        now.difference(fix.time).inSeconds.abs() <= 120;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    expiry?.cancel();
    _cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _clear('已退出本次查询。');
  }

  void _cancel() {
    epoch++;
    client?.close(force: true);
    client = null;
    if (progress != null) unawaited(_stopFix());
  }

  Future<void> _stopFix() async {
    try {
      await phoneChannel.invokeMethod<void>('cancelLocation');
    } on PlatformException {
      // Android also cancels on pause and timeout. Ignore late callbacks.
    } on MissingPluginException {
      return;
    }
  }

  void _clear(String? reason) {
    _cancel();
    widget.onWeather(null);
    setState(() {
      weather = null;
      area = null;
      progress = null;
      error = reason;
    });
  }

  Future<void> _run({bool send = false}) async {
    final ticket = ++epoch;
    bool active() => mounted && ticket == epoch;
    final fix = area;
    setState(() {
      progress = send ? '正在查询天气…' : '正在获取大致位置…';
      error = null;
    });
    HttpClient? connection;
    try {
      if (send && fix != null) {
        final granted = await phoneChannel.invokeMethod<bool>(
          'locationGranted',
        );
        if (!active()) return;
        if (granted != true) throw PlatformException(code: 'denied');
        if (!_valid(fix)) throw PlatformException(code: 'expired');
        connection = HttpClient();
        client = connection;
        final result = await widget
            .fetch(fix, connection)
            .timeout(const Duration(seconds: 10));
        if (!active()) return;
        if (await phoneChannel.invokeMethod<bool>('locationGranted') != true) {
          throw PlatformException(code: 'denied');
        }
        if (!active()) return;
        weather = result;
        area = null;
        widget.onWeather(result);
      } else {
        final allowed = await phoneChannel.invokeMethod<bool>(
          'allowApproximate',
        );
        if (!active()) return;
        if (allowed != true) throw PlatformException(code: 'denied');
        // The system prompt may still own focus when the grant arrives.
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (!active()) return;
        final data = await phoneChannel.invokeMapMethod<String, int>(
          'approximateLocation',
        );
        if (!active()) return;
        if (data
            case {
              'lat10': final int lat,
              'lon10': final int lon,
              'km': final int km,
              'time': final int ms,
            }
            when lat.abs() <= 900 &&
                lon.abs() <= 1800 &&
                km > 0 &&
                ms > 0 &&
                ms < 4102444800000) {
          final value = (
            lat10: lat,
            lon10: lon,
            km: km,
            time: DateTime.fromMillisecondsSinceEpoch(ms),
          );
          if (!_valid(value)) throw PlatformException(code: 'expired');
          area = value;
        } else {
          throw PlatformException(code: 'unavailable');
        }
      }
    } on PlatformException catch (e) {
      if (!active()) return;
      area = null;
      error = switch (e.code) {
        'denied' => '未获得位置权限，可在系统设置中管理。',
        'disabled' => '手机的网络定位未开启，请检查系统位置设置。',
        'expired' => '位置已过期，请重新获取。',
        'timeout' => '定位超时，请稍后重试。',
        _ => '暂时无法获取位置，请在前台重试。',
      };
    } on MissingPluginException {
      if (active()) error = '此设备不支持大致位置。';
    } on IOException {
      if (active()) error = '天气服务暂不可用，请检查网络后重试。';
    } on TimeoutException {
      if (active()) error = '天气查询超时，请稍后重试。';
    } on FormatException {
      if (active()) error = '天气数据有误或已过期，请稍后重试。';
    } finally {
      connection?.close(force: true);
      if (active()) {
        setState(() {
          client = null;
          progress = null;
        });
      }
    }
  }

  Future<void> _settings() async {
    _clear(null);
    try {
      await phoneChannel.invokeMethod<void>('appSettings');
    } on PlatformException {
      if (mounted) setState(() => error = '请到手机的应用设置中管理位置权限。');
    } on MissingPluginException {
      if (mounted) setState(() => error = '请到手机的应用设置中管理位置权限。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final fix = area;
    final result = weather;
    return PopScope<void>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _cancel();
      },
      child: TianlaiSpaceScaffold(
        appBar: AppBar(title: const Text('附近天气')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
            children: [
              if (result != null) ...[
                Text(
                  '${result.condition}  ${result.degrees}°C',
                  style: t.headlineLarge,
                ),
                const SizedBox(height: 8),
                Text(result.tip, style: t.titleLarge),
                Text('Open-Meteo · 手机时间 ${_clock(result.time)} · CC BY 4.0'),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('回到陪伴'),
                ),
                TextButton(
                  onPressed: () => _clear(null),
                  child: const Text('清除本次天气'),
                ),
              ] else ...[
                Text(
                  fix == null ? '先获取一次大致位置' : '核对查询范围',
                  style: t.headlineSmall,
                ),
                const SizedBox(height: 12),
                if (fix == null)
                  const Text(
                    '由手机网络定位提供。仅在前台获取一次，保留到小数点后一位。应用不保存坐标，也不交给对话模型。\n\n你确认查询后，才会把取整后的坐标发送至 Open-Meteo。',
                  )
                else ...[
                  Text(
                    '纬度 ${_degree(fix.lat10)}°   经度 ${_degree(fix.lon10)}°',
                    style: t.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '手机网络定位 · ${_clock(fix.time)}\n系统估计精度约 ${fix.km} 公里，坐标另取整至 0.1°，天气仅供附近区域参考。',
                  ),
                  const SizedBox(height: 16),
                  const Text('查询将向 Open-Meteo 发送上面的经纬度。对方也会收到网络地址。'),
                ],
                const SizedBox(height: 20),
                if (error != null) Text(error!, style: t.titleMedium),
                if (progress != null)
                  Text(progress!, style: t.titleMedium)
                else
                  FilledButton(
                    onPressed: () => _run(send: fix != null),
                    child: Text(fix == null ? '获取一次大致位置' : '发送坐标并查天气'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
              ],
              const TianlaiRule(),
              TextButton(
                onPressed: progress == null ? _settings : null,
                child: const Text('在系统设置中管理位置权限'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
