import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

Widget wrap(RecordRepository repository, {LifeSources? sources}) => MaterialApp(
  theme: buildTheme(),
  home: LifeScreen(
    repository: repository,
    sources: sources ?? LifeSources.notConnected,
  ),
);

/// 已安装但未授权的假来源，用来验证「授权」入口。
class _DeniedSources implements LifeSources, LifeSourceControls {
  int requests = 0;

  @override
  Future<List<LifeSourceReading>> readings(DateTime day) async => [
    for (final kind in LifeMetricKind.values)
      LifeSourceReading(
        kind: kind,
        source: LifeMetricSource.healthConnect,
        state: LifeSourceState.denied,
        message: '还没有授权读取${kind.label}：点「授权」打开 Health Connect 权限；期间手动录入照样可用。',
      ),
  ];

  int settingsOpened = 0;

  @override
  Future<void> requestPermissions() async {
    requests++;
  }

  @override
  Future<void> openSystemSettings() async {
    settingsOpened++;
  }
}

/// 生活页比默认 800×600 视口高，放大视口让所有分区都真正构建出来。
void useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// 本地数据库用同 isolate 工厂，真实 I/O 用 runAsync 推进，再让出一帧。
Future<void> pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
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

Future<void> waitUntilGone(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsNothing);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-life-screen-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    try {
      await repository.close();
    } catch (_) {
      // 「读取失败」用例里数据库已经先关闭了。
    }
    await temporary.delete(recursive: true);
  });

  testWidgets('没有数据时给出可执行的下一步，不出现空卡或报错', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('今天还没有记录'));
    // 空数值用破折号占位，不再每张卡重复一遍「还没有记录」。
    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('录入'), findsNWidgets(3));
    expect(find.text('还没有可画的趋势'), findsOneWidget);
    expect(find.text('这 30 天还没有记录'), findsOneWidget);
    // 自动来源只留一个状态入口，不写长说明。
    expect(find.text('暂时无法读取'), findsNothing);
  });

  testWidgets('今日数值、饮食汇总与趋势都能显示', (tester) async {
    useTallViewport(tester);
    final store = LifeStore.of(repository);
    final now = DateTime.now();
    await tester.runAsync(() async {
      await store.saveWeight(now, 68.4);
      await store.saveSteps(now, 7200);
      await store.saveBloodPressure(
        now,
        systolic: 120,
        diastolic: 80,
        pulse: 72,
      );
      await store.addDiet(
        eatenAt: DateTime(now.year, now.month, now.day, 12),
        name: '番茄炒蛋',
        portion: '一小碗',
        calories: 260,
      );
    });

    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('68.4'));

    expect(find.text('7,200'), findsOneWidget);
    expect(find.text('120/80'), findsOneWidget);
    expect(find.text('1 条已计入'), findsOneWidget);
    expect(find.text('番茄炒蛋'), findsOneWidget);
    expect(find.text('今天还没有记录'), findsNothing);
  });

  testWidgets('照片权限被拒绝时给可操作说明，不显示技术错误', (tester) async {
    useTallViewport(tester);
    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'capture' || call.method == 'pick') {
            throw PlatformException(
              code: 'permission',
              message: 'Permission denied',
            );
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('记录一餐'));
    await tester.tap(find.text('记录一餐'));
    await pumpUi(tester);
    await tester.tap(find.text('拍一张或选一张照片'));
    await pumpUi(tester);

    expect(find.textContaining('没有相机权限'), findsWidgets);
    expect(find.textContaining('系统设置'), findsWidgets);
    expect(find.textContaining('PlatformException'), findsNothing);
  });

  testWidgets('待确认的饮食条目要显式确认后才计入今日汇总', (tester) async {
    useTallViewport(tester);
    final store = LifeStore.of(repository);
    final now = DateTime.now();
    await tester.runAsync(() async {
      await store.addDiet(
        eatenAt: DateTime(now.year, now.month, now.day, 12),
        name: '识别候选的午饭',
        meal: DietMeal.lunch,
        status: DietRecognitionStatus.pending,
      );
    });

    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.textContaining('1 条待确认'));
    expect(find.text('0 条已计入 · 1 条待确认'), findsOneWidget);
    expect(find.text('去确认'), findsOneWidget);

    await tester.tap(find.text('去确认'));
    await waitFor(tester, find.text('确认'));
    // 等页面切换动画结束，否则点在新页面还停在屏幕外的位置。
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('确认'));
    await waitFor(tester, find.text('已确认，这一条计入今日汇总。'));
    await waitFor(tester, find.textContaining('已确认'));
  });

  testWidgets('未授权时给出「授权」入口，来源仍显示手动可用', (tester) async {
    useTallViewport(tester);
    final sources = _DeniedSources();
    await tester.pumpWidget(wrap(repository, sources: sources));
    await waitFor(tester, find.text('健康数据未授权'));

    await tester.tap(find.text('健康数据未授权'));
    await tester.pumpAndSettle();
    expect(find.text('自动来源'), findsWidgets);
  });

  testWidgets('体重越界时留在面板里说明范围，合法后再写入', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('录入'));

    final weightEntry = find.descendant(
      of: find.byKey(const ValueKey('life-metric-weight')),
      matching: find.text('录入'),
    );
    await tester.tap(weightEntry);
    await pumpUi(tester);
    expect(find.byKey(const Key('life-weight-input')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('life-weight-input')), '19.9');
    await tester.tap(find.text('保存'));
    await pumpUi(tester);
    expect(find.text('体重需要在 20–300 kg 之间，最多一位小数。'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('life-weight-input')), '68.4');
    await tester.tap(find.text('保存'));
    await waitUntilGone(tester, find.byKey(const Key('life-weight-input')));
    await waitFor(tester, find.text('修改'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('life-metric-weight')),
        matching: find.text('68.4'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('读取失败时显示重试而不是空白页', (tester) async {
    useTallViewport(tester);
    await repository.close();
    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('暂时无法读取'));
    expect(find.text('重新读取'), findsOneWidget);
  });
}
