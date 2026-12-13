import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_health_rationale_screen.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources_screen.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_health_support.dart';

Widget wrapScreen(Widget child) =>
    MaterialApp(theme: buildTheme(), home: child);

void useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-w8-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    try {
      await repository.close();
    } catch (_) {
      // 个别用例已经先关闭。
    }
    await temporary.delete(recursive: true);
  });

  testWidgets('权限说明页说明只读、不写入、不上传，并能去授权', (tester) async {
    useTallViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      ),
    );
    await tester.pumpWidget(
      wrapScreen(
        LifeHealthRationaleScreen(
          repository: repository,
          sources: FakeHealthSources(reader),
        ),
      ),
    );
    await waitFor(tester, find.text('天籁之声只读步数、体重和血压'));

    expect(find.textContaining('只读取数值与时间，不写入'), findsWidgets);
    expect(find.textContaining('不会往 Health Connect 里加记录'), findsOneWidget);
    expect(find.textContaining('没有上传到服务器'), findsOneWidget);
    expect(find.textContaining('撤销授权后不再自动读取'), findsWidgets);
    expect(find.textContaining('授权：未授权'), findsOneWidget);

    await tester.tap(find.text('去授权'));
    await tester.pump(const Duration(milliseconds: 100));
    await waitFor(tester, find.textContaining('授权流程已结束'));
    expect(reader.permissionRequests, 1);
  });

  testWidgets('自动来源页：未授权时可以重新请求授权', (tester) async {
    useTallViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      ),
    );
    await tester.pumpWidget(
      wrapScreen(
        LifeSourcesScreen(
          repository: repository,
          sources: FakeHealthSources(reader),
        ),
      ),
    );
    await waitFor(tester, find.text('Health Connect'));
    expect(find.text('已安装'), findsOneWidget);
    expect(find.text('未授权'), findsWidgets);
    final authorize = find.widgetWithText(FilledButton, '授权');
    expect(authorize, findsOneWidget);

    await tester.tap(authorize);
    await tester.pump(const Duration(milliseconds: 100));
    await waitFor(tester, find.textContaining('授权流程已结束'));
    expect(reader.permissionRequests, 1);
  });

  testWidgets('自动来源页：已授权可以重新授权与去系统撤销', (tester) async {
    useTallViewport(tester);
    final reader = FakeHealthReader(
      snapshot: HealthConnectDay(
        availability: HealthConnectAvailability.available,
        granted: allMetrics,
        steps: 3000,
        stepsAt: DateTime(2026, 11, 18, 9),
      ),
    );
    await tester.pumpWidget(
      wrapScreen(
        LifeSourcesScreen(
          repository: repository,
          sources: FakeHealthSources(reader),
        ),
      ),
    );
    await waitFor(tester, find.text('重新授权'));
    expect(find.textContaining('已授权：'), findsOneWidget);
    expect(find.text('已授权，今天有数据'), findsOneWidget);
    expect(find.text('已授权，今天没有数据'), findsNWidgets(2));

    await tester.tap(find.text('在系统里撤销授权'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(reader.settingsOpened, 1);
  });

  testWidgets('自动来源页：未安装时说明下一步且没有误导性入口', (tester) async {
    useTallViewport(tester);
    final reader = FakeHealthReader(
      snapshot: const HealthConnectDay.unavailable(
        HealthConnectAvailability.notInstalled,
      ),
    );
    await tester.pumpWidget(
      wrapScreen(
        LifeSourcesScreen(
          repository: repository,
          sources: FakeHealthSources(reader),
        ),
      ),
    );
    await waitFor(tester, find.text('未安装'));
    expect(find.textContaining('到应用商店安装'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '授权'), findsNothing);
    expect(find.text('在系统里撤销授权'), findsNothing);
    expect(reader.permissionRequests, 0);
  });

  testWidgets('撤销授权后：数值保留、来源改标手动、提示可重新授权', (tester) async {
    useTallViewport(tester);
    final today = DateTime.now();
    final seedReader = FakeHealthReader(
      snapshot: HealthConnectDay(
        availability: HealthConnectAvailability.available,
        granted: allMetrics,
        steps: 8200,
        stepsAt: today,
      ),
    );
    await tester.runAsync(() async {
      final seed = LifeStore(
        repository.database,
        repository.attachments,
        sources: FakeHealthSources(seedReader),
      );
      await seed.syncAutomatic(lifeDay(today));
    });

    final deniedReader = FakeHealthReader(
      snapshot: const HealthConnectDay(
        availability: HealthConnectAvailability.available,
      ),
    );
    await tester.pumpWidget(
      wrapScreen(
        LifeScreen(
          repository: repository,
          sources: FakeHealthSources(deniedReader),
        ),
      ),
    );
    await waitFor(tester, find.text('8,200'));
    expect(find.text('手动'), findsWidgets);
    expect(find.textContaining('自动（Health Connect）'), findsNothing);
    expect(find.textContaining('的自动来源已断开'), findsOneWidget);

    // 自动来源入口仍然可以打开。
    await tester.tap(find.textContaining('的自动来源已断开'));
    await waitFor(tester, find.text('Health Connect'));
  });

  testWidgets('自动来源页有权限说明入口', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(
      wrapScreen(
        LifeSourcesScreen(
          repository: repository,
          sources: FakeHealthSources(
            FakeHealthReader(
              snapshot: const HealthConnectDay(
                availability: HealthConnectAvailability.available,
              ),
            ),
          ),
        ),
      ),
    );
    await waitFor(tester, find.text('查看权限说明'));
    await tester.tap(find.text('查看权限说明'));
    await waitFor(tester, find.text('天籁之声只读步数、体重和血压'));
  });

  test('权限说明请求：冷启动可取一次，运行中可推送', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel(healthConnectChannelName);
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'hasRationaleRequest' ? true : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final requests = HealthRationaleRequests();
    addTearDown(requests.dispose);
    expect(await requests.takePending(), isTrue);

    final received = <void>[];
    final subscription = requests.requests.listen(received.add);
    addTearDown(subscription.cancel);

    const codec = StandardMethodCodec();
    await messenger.handlePlatformMessage(
      healthConnectChannelName,
      codec.encodeMethodCall(const MethodCall('rationaleRequested')),
      (_) {},
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(received.length, 1);
  });
}
