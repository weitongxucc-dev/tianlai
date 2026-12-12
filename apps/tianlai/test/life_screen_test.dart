import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/health_connect.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/life/life_timeline.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_health_support.dart';
import 'recording_store_test.dart' show writeTestWav;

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

  testWidgets('生活页停留到跨年，自动加载新一天并恢复录入按钮', (tester) async {
    var now = DateTime(2026, 12, 31, 23, 59);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: LifeScreen(
          repository: repository,
          sources: LifeSources.notConnected,
          now: () => now,
        ),
      ),
    );
    await waitFor(tester, find.text('记录一餐'));
    expect(find.textContaining('2026年12月31日'), findsWidgets);
    now = DateTime(2027);
    await tester.pump(const Duration(minutes: 1));
    await waitFor(tester, find.textContaining('2027年1月1日'));
    await waitFor(tester, find.text('记录一餐'));
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == '指标录入',
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox());
  });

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
    await waitFor(tester, find.text('当天还没有记录'));
    expect(find.text('待记录'), findsNWidgets(4));
    expect(find.byTooltip('指标录入').hitTestable(), findsOneWidget);
    expect(find.text('记录一餐').hitTestable(), findsOneWidget);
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
    expect(find.text('72'), findsOneWidget);
    expect(find.text('次/分'), findsOneWidget);
    expect(find.text('已入账'), findsOneWidget);
    for (final diagnosis in ['偏高', '偏低', '正常', '异常', '平稳']) {
      expect(find.textContaining(diagnosis), findsNothing);
    }
    expect(find.text('番茄炒蛋'), findsOneWidget);
    expect(find.text('当天还没有记录'), findsNothing);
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
    await waitFor(tester, find.text('待确认'));
    expect((await tester.runAsync(() => store.dietSummary(now)))?.counted, 0);
    await tester.tap(find.text('确认'));
    await waitFor(tester, find.text('已入账'));
    expect(find.text('待确认'), findsNothing);
    expect((await tester.runAsync(() => store.dietSummary(now)))?.counted, 1);
    expect(
      (await tester.runAsync(
        () => store.dietRevisions(day: now),
      ))?.single.field,
      'status',
    );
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
    final weightEntry = find.byKey(const ValueKey('life-metric-weight'));
    await waitFor(tester, weightEntry);
    await tester.tap(weightEntry);
    await waitFor(tester, find.text('录入体重'));
    await pumpUi(tester);
    await tester.tap(find.text('录入体重'));
    await pumpUi(tester);
    expect(find.byKey(const Key('life-weight-input')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('life-weight-input')), '19.9');
    await tester.tap(find.text('保存'));
    await pumpUi(tester);
    expect(find.text('体重需要在 20–300 kg 之间，最多一位小数。'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('life-weight-input')), '68.4');
    await tester.tap(find.text('保存'));
    await waitUntilGone(tester, find.byKey(const Key('life-weight-input')));
    await waitFor(tester, find.text('68.4 kg'));
    await tester.pageBack();
    await pumpUi(tester);
    await waitFor(tester, find.text('68.4'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('life-metric-weight')),
        matching: find.text('68.4'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('时间轴按发生时间混排，原音和手札详情可达', (tester) async {
    useTallViewport(tester);
    final day = lifeDay(DateTime.now());
    final yesterday = DateTime(day.year, day.month, day.day - 1);
    DateTime at(int hour) => DateTime(day.year, day.month, day.day, hour);
    RecordDraft draft(
      String id,
      DateTime when, {
      SongSnapshot? song,
      List<String> audio = const [],
    }) => RecordDraft(
      id: id,
      scope: id,
      kind: DraftKind.create,
      entryId: id,
      targetId: null,
      baseRevision: null,
      occurredAt: when,
      title: id,
      body: '隔离测试正文',
      song: song,
      recordingIds: audio,
    );
    await tester.runAsync(() async {
      await repository.save(
        draft(
          '深夜手札',
          at(21),
          song: const SongSnapshot(
            id: 'song',
            title: '测试曲目',
            artist: '测试作者',
            positionMs: 12000,
          ),
        ),
      );
      await repository.save(draft('晨间手札', at(9)));
      await repository.save(draft('昨天发生的补记', yesterday));
      final audio = draft('原音手札', at(10), audio: ['fixture-audio']);
      await repository.recordings.create('fixture-audio', audio);
      await writeTestWav(repository.recordings.sessionPath('fixture-audio'));
      await repository.recordings.setStatus('fixture-audio', 'ready');
      await repository.recordings.reconcile('fixture-audio');
      await repository.save(audio);
      await LifeStore.of(repository).addDiet(eatenAt: at(8), name: '测试早餐');
      expect(
        (await loadLifeTimelineRecords(
          repository,
          yesterday,
        )).single.entry.title,
        '昨天发生的补记',
      );
    });

    await tester.pumpWidget(
      wrap(
        repository,
        sources: FakeHealthSources(
          FakeHealthReader(
            snapshot: HealthConnectDay(
              availability: HealthConnectAvailability.available,
              granted: {LifeMetricKind.steps},
              steps: 3200,
              stepsAt: at(11),
            ),
          ),
        ),
      ),
    );
    await waitFor(tester, find.text('测试曲目 · 测试作者 · 00:12'));
    await waitFor(tester, find.byTooltip('回听原音'));
    expect(find.text('昨天发生的补记'), findsNothing);
    final positions = [
      for (final label in ['测试早餐', '晨间手札', '原音手札', '3,200 步', '深夜手札'])
        tester.getTopLeft(find.text(label)).dy,
    ];
    expect(positions, orderedEquals([...positions]..sort()));
    expect(positions.toSet(), hasLength(5));
    for (final hour in ['08:00', '09:00', '10:00', '11:00', '21:00']) {
      expect(find.text(hour), findsOneWidget);
    }
    await tester.tap(find.byTooltip('生活选项'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('仅看手札'),
        matching: find.byWidgetPredicate(
          (widget) => widget is CheckedPopupMenuItem,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('测试早餐'), findsNothing);
    expect(find.byKey(const ValueKey('life-metric-pressure')), findsNothing);
    await tester.tap(find.text('晨间手札'));
    await waitFor(tester, find.byType(RecordDetail));
    await tester.pumpAndSettle();
    await waitFor(tester, find.text('晨间手札'));
    expect(find.text('隔离测试正文'), findsOneWidget);
  });

  testWidgets('读取失败时显示重试而不是空白页', (tester) async {
    useTallViewport(tester);
    await repository.close();
    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('暂时无法读取'));
    expect(find.text('重新读取'), findsOneWidget);
  });
}
