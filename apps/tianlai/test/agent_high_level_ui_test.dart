import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:tianlai/media/original_waveform.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record.dart';
import 'recording_store_test.dart' show writeTestWav;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_artifact_cards.dart';
import 'package:tianlai/agent/agenda_suggestion.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/agent_scheduler.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/follow_up_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/local_follow_up.dart';
import 'package:tianlai/agent/linked_issue.dart';
import 'package:tianlai/agent/phone_sources_screen.dart';
import 'package:tianlai/life/health_connect.dart' show healthConnectChannelName;
import 'package:tianlai/agent/text_excerpt.dart';
import 'package:tianlai/companion/local_weather.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/companion_screen.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_trend.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/companion/memory_screen.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_registry.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/ai/ai_config_screen.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/sync_queue.dart' show SupabaseProject;
import 'package:tianlai/sync/sync_account_screen.dart';
import 'package:tianlai/companion/archive_screen.dart';
import 'package:tianlai/connectors/connector_manage_screen.dart';
import 'package:tianlai/records/record_editor.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/settings/my_screen.dart';
import 'package:tianlai/settings/personal_profile_screen.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/share/shared_text.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'package:tianlai/album/album_stories.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/song_moments.dart';
import 'package:tianlai_music/tianlai_music.dart';
import 'package:tianlai_music/src/music_library.dart';
import '../../../packages/tianlai_music/test/support/fake_playback.dart';
import '../../../packages/tianlai_music/test/support/synthetic_audio.dart';
import 'companion_test_support.dart';

class _BriefFixture implements ReadOnlyConnector {
  _BriefFixture(this.id, {this.tasks = false});
  final bool tasks;
  final String id;
  @override
  Future<ConnectorItem> readItem(String externalId) async => ConnectorItem(
    connectorId: id,
    kind: ConnectorKind.githubIssues,
    externalId: externalId,
    title: '#8 核对周末行程',
    completed: true,
    excerpt: '',
    sourceUrl: Uri.https('github.com'),
    fetchedAt: DateTime.now(),
  );
  @override
  Future<List<ConnectorItem>> search(String query, {int limit = 20}) async =>
      tasks
      ? [
          for (final (key, title, day) in [
            ('1', '确认明天的出发时间', '2026-12-12'),
            ('2', '归还图书', '2026-12-11'),
            ('3', '整理相册', null),
          ])
            ConnectorItem(
              connectorId: id,
              kind: ConnectorKind.microsoftTodo,
              externalId: key,
              title: title,
              dueDay: day,
              excerpt: '',
              sourceUrl: Uri.https('example.org'),
              fetchedAt: DateTime.now(),
            ),
        ]
      : [await readItem('8')];
}

class _FixtureConnector implements ReadOnlyConnector {
  const _FixtureConnector(this.id);
  final String id;

  @override
  Future<List<ConnectorItem>> search(String query, {int limit = 20}) async => [
    await readItem('sample'),
  ];

  @override
  Future<ConnectorItem> readItem(String externalId) async => ConnectorItem(
    connectorId: id,
    kind: ConnectorKind.feishu,
    externalId: externalId,
    title: '试读文档',
    excerpt: '隔离的外部测试文本',
    sourceUrl: Uri.https('example.feishu.cn', '/docx/$externalId'),
    fetchedAt: DateTime.utc(2026, 12, 1),
  );
}

class _AccountPreview extends CloudSync {
  _AccountPreview(super.repository);
  @override
  SupabaseProject get project => const SupabaseProject(
    projectUrl: 'https://example.test',
    publishableKey: 'fixture',
  );
  @override
  Future<CloudSyncSummary> summary() async => CloudSyncSummary(
    session: null,
    owner: null,
    pending: 0,
    queue: [],
    lastRun: null,
    conflicts: [],
    originals: [],
  );
}

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late GlobalKey boundary;

  setUp(() async {
    boundary = GlobalKey();
    repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() => repo.close());

  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    double scale = 1,
    double width = 390,
    bool awaitShell = false,
    bool asDetail = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tianlaiReduceMotionOverride.value = true;
    addTearDown(() => tianlaiReduceMotionOverride.value = false);
    if (Platform.environment.containsKey('TL027_CAPTURES')) {
      await tester.runAsync(() async {
        for (final (family, file) in [
          ('MiSans', 'MiSansVF'),
          ('Noto Sans SC', 'notosanssc'),
          ('JetBrains Mono', 'jetbrainsmono'),
          ('Noto Serif SC', 'notoserifsc'),
        ]) {
          await (FontLoader(
            family,
          )..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
        }
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorObservers: [
            if (screen is TianlaiHome && screen.routes != null) screen.routes!,
          ],
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: asDetail ? const SizedBox.shrink() : screen,
        ),
      ),
    );
    if (asDetail) {
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push<void>(MaterialPageRoute(builder: (_) => screen)),
      );
      await tester.pump();
    }
    if (screen is CompanionScreen || awaitShell) {
      for (var i = 0; i < 40 && find.text('每日简报').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(find.text('每日简报'), findsOneWidget);
    }
    // 生活页先等待本地读取。加载中的进度条不会自行停帧。
    if (screen is LifeScreen) return;
    if (screen is AgentWorkbenchScreen) {
      for (
        var i = 0;
        i < 30 && find.byType(TextField).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(find.byType(TextField), findsOneWidget);
    }
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final dir = Platform.environment['TL027_CAPTURES'];
    if (dir == null) return;
    if (name == 'opening' || name.startsWith('long-chat-')) {
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/visuals/life-lake.webp'),
          tester.element(find.byType(Scaffold).last),
        ),
      );
      await tester.pumpAndSettle();
    }
    if (name.startsWith('origins-') ||
        name.startsWith('copy-') ||
        name.startsWith('archive-')) {
      const path = TianlaiVisualAssets.objectMemoryEnvelope;
      await tester.runAsync(
        () => precacheImage(
          AssetImage(path),
          tester.element(find.byType(Scaffold).last),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.runAsync(() async {
      final image =
          await (boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(dir).create(recursive: true);
        await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  Future<void> waitForLocal(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(finder, findsWidgets);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    // 等待滚动后的布局，避免在大字号下命中固定的对话输入栏。
    if (finder.hitTestable().evaluate().isEmpty) await tester.pump();
    await tester.tap(finder.hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> startShell(
    WidgetTester tester,
    double scale, {
    Future<void> Function()? playback,
  }) async {
    const share = MethodChannel('app.yanzhen.tianlai/share');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(share, (call) async {
      if (call.method == 'takePending') return [];
      throw StateError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(share, null));
    final now = DateTime.now();
    final store = FollowUpStore(repo.agent);
    await store.save((
      title: '取回冲洗好的照片',
      at: DateTime(now.year, now.month, now.day, 16, 30),
    ), source: '手动填写');
    await LifeStore.of(repo).saveSteps(now, 5276);
    await insertRecord(
      repo,
      id: 'hike',
      title: '河边的傍晚',
      body: '今天走了另一条回家的路。',
      createdAt: now,
    );
    final memories = CompanionMemoryStore(repo.database);
    await memories.confirm(
      await CompanionMemoryStore.sourceOn(repo.database, 'hike'),
      '我喜欢在晚饭后沿河散步。',
    );
    await open(
      tester,
      TianlaiHome(
        repository: repo,
        storageDirectory: Directory.systemTemp,
        initializePlayback: playback ?? () async {},
      ),
      scale: scale,
      width: scale > 1 ? 340 : 390,
      awaitShell: true,
    );
    await waitForLocal(tester, find.text('每日简报'));
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('对话手动补线索只查一次，展开两个来源 $scale', (tester) async {
      for (final key in ['蓝色', '绿色']) {
        await insertRecord(
          repo,
          id: key,
          title: '去$key展厅',
          createdAt: DateTime.now(),
        );
        await CompanionMemoryStore(repo.database).confirm(
          await CompanionMemoryStore.sourceOn(repo.database, key),
          '周末在$key展厅看画。',
        );
      }
      final agent = AgentRuntime(
        repo,
        memoryEncoder: (texts) async => [
          for (final _ in texts) Float32List.fromList([1, 0]),
        ],
      );
      final thread = await agent.generalThread();
      await agent.answerLocally(await agent.send(thread.id, '上次去哪个馆看油画来着？'));
      await open(
        tester,
        AgentWorkbenchScreen(runtime: agent),
        scale: scale,
        width: scale > 1 ? 340 : 390,
      );
      await waitForLocal(tester, find.text('再给个线索'));
      await tap(tester, find.text('再给个线索'));
      expect(find.text('只在本机查找'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '周末');
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      await waitForLocal(tester, find.text('线索 2 · 展开核对'));
      expect(find.text('再给个线索'), findsNothing);
      expect(find.text('补充线索'), findsNothing);
      await tap(tester, find.text('线索 1 · 展开核对'));
      await waitForLocal(tester, find.textContaining('展厅看画'));
      await capture(tester, 'refine-$scale');
      final action = find.text('记为待办');
      await tap(tester, action);
      await waitForLocal(tester, find.text('来自对话中的记忆'));
      expect(find.text('用 DeepSeek 提取'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(await FollowUpStore(agent).active(), isEmpty);
      await tap(tester, action);
      await waitForLocal(tester, find.text('新建待办'));
      final title = find.byKey(const Key('follow-up-title'));
      await tester.enterText(title, '预约周末看展');
      await tester.pumpAndSettle();
      await capture(tester, 'memory-task-$scale');
      await tap(tester, find.text('确认保存'));
      final adjust = find.text('调整待办');
      await waitForLocal(tester, adjust);
      final task = (await FollowUpStore(agent).active()).single;
      expect(task.task.title, '预约周末看展');
      expect(task.task.inputJson, isNot(contains('展厅看画')));
      expect(task.memory, isNotNull);
      expect(task.remind, isFalse);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, adjust);
      await waitForLocal(tester, find.text('修改待办'));
      expect(tester.widget<TextField>(title).controller!.text, '预约周末看展');
      final tomorrow = DateUtils.addDaysToDate(
        DateTime.now(),
        1,
      ).toString().substring(0, 10);
      await tap(tester, find.byKey(ValueKey('due-date-$tomorrow')));
      await tap(tester, find.text('确认保存'));
      await waitForLocal(
        tester,
        find.descendant(
          of: find.byType(ExpansionTile),
          matching: find.text('待办 · $tomorrow'),
        ),
      );
      final updated = (await FollowUpStore(agent).active()).single;
      expect(updated.task.id, task.task.id);
      expect(updated.day, tomorrow);
      final complete = find.text('完成待办');
      await tester.ensureVisible(complete);
      await tester.pumpAndSettle();
      await capture(tester, 'task-actions-$scale');
      await tap(tester, complete);
      await tap(tester, find.widgetWithText(TextButton, '返回'));
      expect(
        (await FollowUpStore(agent).active()).single.task.id,
        task.task.id,
      );
      await tap(tester, complete);
      await tap(tester, find.text('确认完成'));
      await waitForLocal(tester, find.text('已完成 · 预约周末看展'));
      expect(await FollowUpStore(agent).active(), isEmpty);
      expect(action, findsNothing);
      expect(complete, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('话题接近时先由本人展开核对，不在回答中补猜 $scale', (tester) async {
      const fact = '上周去看展时，我把门票夹进了蓝色画册。';
      await insertRecord(
        repo,
        id: 'museum',
        title: '周末的展览',
        body: fact,
        createdAt: DateTime.now(),
      );
      await CompanionMemoryStore(repo.database).confirm(
        await CompanionMemoryStore.sourceOn(repo.database, 'museum'),
        fact,
      );
      final agent = AgentRuntime(
        repo,
        memoryEncoder: (texts) async => [
          for (final _ in texts) Float32List.fromList([1, 0]),
        ],
      );
      final thread = await agent.generalThread();
      await agent.answerLocally(await agent.send(thread.id, '看展那天门票花了多少钱？'));
      await open(
        tester,
        AgentWorkbenchScreen(runtime: agent),
        scale: scale,
        width: scale > 1 ? 340 : 390,
      );
      await waitForLocal(tester, find.text('展开核对'));
      expect(find.text(fact), findsNothing);
      await tester.ensureVisible(find.text('展开核对'));
      await tester.tap(find.text('展开核对'));
      await waitForLocal(tester, find.text(fact));
      await tester.ensureVisible(find.text('查看原文 · 周末的展览'));
      await tester.pumpAndSettle();
      await capture(tester, 'semantic-review-$scale');
      await tester.tap(find.text('查看原文 · 周末的展览'));
      await waitForLocal(tester, find.byType(RecordDetail));
    });

    testWidgets('未发送草稿在记忆里找，返回不发消息 $scale', (tester) async {
      await insertRecord(
        repo,
        id: 'lookup',
        title: '回家路上',
        createdAt: DateTime.now(),
      );
      await CompanionMemoryStore(repo.database).confirm(
        await CompanionMemoryStore.sourceOn(repo.database, 'lookup'),
        '周末我会沿着河堤骑车。',
      );
      final thread = await repo.agent.generalThread();
      await open(
        tester,
        AgentWorkbenchScreen(runtime: repo.agent, initialDraft: '沿着河堤'),
        scale: scale,
        width: scale > 1 ? 340 : 390,
      );
      await waitForLocal(tester, find.text('在记忆里找'));
      await tester.tap(find.text('在记忆里找'));
      await waitForLocal(tester, find.text('周末我会沿着河堤骑车。'));
      expect(find.text('本机查找'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        '沿着河堤',
      );
      expect(await repo.agent.messages(thread.id), isEmpty);
    });

    testWidgets('对话先看进度再做一步，退出后保留后续步骤 $scale', (tester) async {
      final thread = await repo.agent.generalThread();
      await insertRecord(
        repo,
        id: 'weekend',
        title: '沿河散步',
        body: '在桥边听见鸟叫。',
        createdAt: DateTime.now(),
      );
      final id = await repo.agent.createTask(
        title: '整理周末的回忆',
        threadId: thread.id,
        steps: ['翻看周末手札', '找相关照片', '看看记下的事情'],
        stepInputs: [
          {'tool': 'get_record', 'id': 'weekend'},
          {'tool': 'search_album_photos'},
          {'tool': 'list_active_memories'},
        ],
      );
      final runner = AgentTaskRunner(repo.agent);
      await runner.run(
        id,
        onlyStep: (await runner.progress(thread.id, id))!.next!,
      );
      final before = await repo.agent.taskSteps(id);
      await open(
        tester,
        AgentWorkbenchScreen(runtime: repo.agent),
        scale: scale,
        width: scale > 1 ? 340 : 390,
      );
      await tap(tester, find.text('查看进度'));
      await waitForLocal(tester, find.text('在桥边听见鸟叫。'));
      await capture(tester, 'task-progress-$scale');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await repo.agent.taskSteps(id), before);
      await tap(tester, find.text('查看进度'));
      await waitForLocal(tester, find.text('只做这一步'));
      await tap(tester, find.text('只做这一步'));
      await waitForLocal(tester, find.textContaining('已完成 2/3'));
      final steps = await repo.agent.taskSteps(id);
      expect(steps.first, before.first);
      expect(steps[1].status, AgentTaskStepStatus.succeeded);
      expect(steps.last.status, AgentTaskStepStatus.pending);
      await tap(tester, find.text('继续'));
      await waitForLocal(tester, find.text('在桥边听见鸟叫。'));
      expect(find.byKey(PageStorageKey('lookup:$id')), findsOneWidget);
      expect((await repo.agent.taskSteps(id)).take(2), steps.take(2));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await waitForLocal(tester, find.text('查看整理结果'));
      expect((await repo.agent.task(id)).status, AgentTaskStatus.succeeded);
    });

    testWidgets('整理成果选入手札，取消不写入，续写保存后回到同一原件 $scale', (tester) async {
      final agent = repo.agent;
      final thread = await agent.generalThread();
      await insertRecord(
        repo,
        id: 'coast',
        title: '去看海',
        body: '潮水漫过了脚背。',
        createdAt: DateTime.now(),
      );
      final id = await agent.createTask(
        title: '周末的片段',
        threadId: thread.id,
        steps: ['回看海边手札', '找相关记忆'],
        stepInputs: [
          {'tool': 'get_record', 'id': 'coast'},
          {'tool': 'list_active_memories'},
        ],
      );
      await AgentTaskRunner(agent).run(id);
      await open(
        tester,
        AgentWorkbenchScreen(runtime: agent),
        scale: scale,
        width: scale > 1 ? 340 : 390,
      );
      await tap(tester, find.text('查看整理结果'));
      await waitForLocal(tester, find.text('选入手札'));
      await capture(tester, 'result-$scale');
      await tap(tester, find.text('选入手札'));
      await tap(tester, find.text('取消').last);
      expect(await repo.listDrafts(), isEmpty);
      await tap(tester, find.text('选入手札'));
      await tap(tester, find.byType(CheckboxListTile).last);
      await capture(tester, 'select-$scale');
      await tap(tester, find.text('生成草稿（1）'));
      final body = find.byKey(const Key('record-body'));
      await waitForLocal(tester, body);
      expect((await repo.listDrafts()).single.body, contains('潮水漫过了脚背'));
      await tester.enterText(body, '在海边度过一个安静的下午。');
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('返回并保留草稿'));
      await waitForLocal(tester, find.text('继续写手札'));
      await tap(tester, find.text('继续写手札'));
      await waitForLocal(tester, body);
      expect(tester.widget<TextField>(body).controller!.text, '在海边度过一个安静的下午。');
      await tap(tester, find.text('保存').last);
      await waitForLocal(tester, find.text('打开手札'));
      expect(await repo.listDrafts(), isEmpty);
      await tap(tester, find.text('打开手札'));
      await waitForLocal(tester, find.byType(RecordDetail));
      await waitForLocal(tester, find.textContaining('安静的下午'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('打开手札'), findsOneWidget);
      expect((await repo.get('coast')).body, '潮水漫过了脚背。');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('结果复用先核对步骤，取消无任务，确认后按原范围重新执行 $scale', (tester) async {
      final agent = repo.agent;
      final thread = await agent.generalThread();
      final id = await agent.createTask(
        title: '周末的片段',
        threadId: thread.id,
        steps: ['找手札', '找记忆'],
        stepInputs: [
          {'tool': 'search_records', 'query': '周末'},
          {'tool': 'list_active_memories'},
        ],
      );
      await AgentTaskRunner(agent).run(id);
      await open(
        tester,
        AgentWorkbenchScreen(runtime: agent),
        scale: scale,
        width: scale > 1 ? 340 : 390,
      );
      await tap(tester, find.text('查看整理结果'));
      await waitForLocal(tester, find.text('再整理一次'));
      await tap(tester, find.text('再整理一次'));
      await capture(tester, 'repeat-$scale');
      await tap(tester, find.text('取消').last);
      expect(await agent.tasks(), hasLength(1));
      await tap(tester, find.text('再整理一次'));
      await tap(tester, find.text('开始整理'));
      await waitForLocal(tester, find.text('整理结果'));
      final tasks = await agent.tasks();
      expect(tasks, hasLength(2));
      final next = tasks.singleWhere((t) => t.id != id);
      await waitForLocal(
        tester,
        find.byKey(PageStorageKey('lookup:${next.id}')),
      );
      expect(find.byKey(PageStorageKey('lookup:$id')), findsNothing);
      expect(next.status, AgentTaskStatus.succeeded);
      expect(await agent.taskSteps(next.id), hasLength(2));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('日常对话复查整理结果，系统返回后保留对话入口 $scale', (tester) async {
      final thread = await repo.agent.generalThread();
      await insertRecord(
        repo,
        id: 'river',
        title: '沿河散步',
        body: '傍晚从小桥出发，绕到芦苇荡，刚好赶上日落。',
        createdAt: DateTime.now(),
      );
      await CompanionMemoryStore(repo.database).confirm(
        await CompanionMemoryStore.sourceOn(repo.database, 'river'),
        '我喜欢在晚饭后沿河散步。',
      );
      await LifeStore.of(repo).saveSteps(DateTime.now(), 5276);
      final id = await repo.agent.createTask(
        threadId: thread.id,
        title: '这一周的散步',
        steps: ['找出散步时写的手札', '我喜欢的散步方式', '看看这一周走了多少步'],
        stepInputs: [
          {'tool': 'search_records', 'query': '芦苇荡'},
          {'tool': 'list_active_memories', 'query': '散步'},
          {'tool': 'query_life_metrics', 'days': 7},
        ],
      );
      final runner = AgentTaskRunner(repo.agent);
      await runner.run(id);
      await open(
        tester,
        AgentWorkbenchScreen(runtime: repo.agent),
        scale: scale,
        width: scale > 1 ? 340 : 390,
      );
      await waitForLocal(tester, find.text('查看整理结果'));
      await tester.tap(find.text('查看整理结果'));
      await waitForLocal(tester, find.text('我喜欢在晚饭后沿河散步。'));
      expect(find.text('沿河散步'), findsOneWidget);
      expect(find.textContaining('5276 步'), findsOneWidget);
      await capture(tester, 'review-results-$scale');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('查看整理结果'), findsOneWidget);
    });

    testWidgets('场景改版 手札书写、日期、切页与自动草稿 $scale', (tester) async {
      await open(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openRecordEditor(context, repo),
              child: const Text('写一页'),
            ),
          ),
        ),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await tap(tester, find.text('写一页'));
      final title = find.byKey(const Key('record-title'));
      final body = find.byKey(const Key('record-body'));
      await waitForLocal(tester, body);
      await tester.enterText(title, '风从桥的那头来');
      const words = '沿着河，一直走到旧桥那儿。\n小桐问我，冬天是不是也有香味？';
      await tester.enterText(body, words);
      await waitForLocal(tester, find.textContaining('草稿已保存'));
      await tap(tester, find.byKey(const Key('journal-date')));
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text('草稿箱'));
      await tap(tester, find.text('新记录'));
      expect(tester.widget<TextField>(body).controller!.text, words);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pumpAndSettle();
      for (final label in ['添加照片', '添加视频', '添加链接']) {
        final button = find.byTooltip(label);
        expect(button, findsOneWidget);
        expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
      }
      expect(
        tester.getCenter(find.byTooltip('添加照片')).dy,
        tester.getCenter(find.byTooltip('添加链接')).dy,
      );
      await capture(tester, 'paper-$scale');
      final controller = tester.widget<TextField>(body).controller!;
      controller.selection = const TextSelection.collapsed(offset: 4);
      await tap(tester, find.byTooltip('文字预览'));
      expect(find.text(words), findsOneWidget);
      await capture(tester, 'leaf-$scale');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(controller.selection.baseOffset, 4);
      expect(controller.text, words);
      await tap(tester, find.byTooltip('返回并保留草稿'));
      final draft = await repo.readDraft('new:independent');
      expect(draft?.body, words);
      expect(await repo.list(), isEmpty);
    });

    testWidgets('场景改版 待办周带、时间拨轮、取消与仅日期回读 $scale', (tester) async {
      final tomorrow = DateUtils.addDaysToDate(DateTime.now(), 1);
      final iso = tomorrow.toString().substring(0, 10);
      await startShell(tester, scale);
      await tap(tester, find.text('每日简报'));
      await tap(tester, find.text('新建待办'));
      await tester.enterText(
        find.byKey(const Key('follow-up-title')),
        '把冲洗好的照片装进相框',
      );
      await tap(tester, find.byKey(ValueKey('due-date-$iso')));
      expect(find.text('$iso · 仅日期'), findsOneWidget);
      await tap(tester, find.byKey(const Key('due-time')));
      await capture(tester, 'time-$scale');
      await tap(tester, find.text('取消'));
      expect(find.text('$iso · 仅日期'), findsOneWidget);
      await tap(tester, find.byKey(const Key('due-time')));
      await tester.drag(
        find.byKey(const ValueKey('due-clock-60')),
        const Offset(0, -62),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('due-time-done')));
      expect(find.byTooltip('清除日期和时间'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d{2}:01$')), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('quick-hour-16')));
      expect(find.text('$iso 16:00'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('follow-up-title')));
      await tester.pumpAndSettle();
      await capture(tester, 'schedule-$scale');
      await tap(tester, find.text('不指定时间'));
      await tap(tester, find.text('确认保存'));
      final item = (await FollowUpStore(
        repo.agent,
      ).active()).singleWhere((f) => f.task.title.startsWith('把冲洗'));
      expect(item.day, iso);
      expect(item.at, isNull);
      expect(item.remind, isFalse);
    });
  }

  testWidgets('场景改版 陪伴只展开一个时刻，直达对应待办', (tester) async {
    await FollowUpStore(repo.agent).save((
      title: '和小桐去看画展',
      at: DateTime.now().add(const Duration(minutes: 95)),
    ), source: '手动填写');
    await startShell(tester, 1);
    await tap(tester, find.byKey(const ValueKey('agenda-moment-0')));
    expect(find.text('调整待办'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('agenda-moment-1')));
    expect(find.text('调整待办'), findsOneWidget);
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 460),
    );
    await tester.pumpAndSettle();
    await capture(tester, 'moments');
    final secondTitle = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('agenda-moment-1')),
            matching: find.byType(Text),
          ),
        )
        .map((x) => x.data)
        .firstWhere((x) => x == '和小桐去看画展' || x == '取回冲洗好的照片');
    await tap(tester, find.text('调整待办'));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('follow-up-title')))
          .controller!
          .text,
      secondTitle,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('每日简报'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('聊天调整记录回到称呼编辑，旧名字不会带回来 $scale', (tester) async {
      await repo.saveProfile(
        PersonalProfile(
          address: '小满',
          chatStyle: ReplyStyle.concise,
          recordStyle: ReplyStyle.detailed,
        ),
      );
      await repo.saveProfile(
        repo.profile.copyWith(address: '小夏', chatStyle: ReplyStyle.automatic),
      );
      await open(
        tester,
        PersonalProfileScreen(repository: repo),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await tap(tester, find.text('调整记录'));
      await waitForLocal(tester, find.text('已更改称呼'));
      expect(find.text('小满'), findsNothing);
      await capture(tester, 'preference-history-$scale');
      await tap(tester, find.text('已更改称呼').first);
      await tester.pumpAndSettle();
      expect(find.text('小夏'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .focusNode!
            .hasFocus,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('相同通知可查看原待办或另建，返回不改动 $scale', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(phoneChannel, (call) async {
        if (call.method == 'agendaStatus') return false;
        return {'notices': true};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
      final store = FollowUpStore(repo.agent);
      const draft = '【当前通知摘录】2026-12-15 12:00  图书即将到期，请及时归还';
      final original = await store.confirm(
        LocalFollowUpDraft.fromText(
          draft,
        ).review(excerpt: draft, title: '去图书馆还书', at: null, day: '2026-12-16'),
      );
      await open(
        tester,
        FollowUpScreen(store: store, draft: draft),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await waitForLocal(tester, find.text('用当前草稿建待办'));
      await tap(tester, find.text('用当前草稿建待办'));
      await waitForLocal(tester, find.text('是同一件事吗？'));
      expect(find.text('查看或修改'), findsOneWidget);
      expect(find.text('是另一件事'), findsOneWidget);
      await capture(tester, 'notice-review-$scale');
      await tap(tester, find.widgetWithText(TextButton, '返回'));
      expect((await store.active()).single.task.id, original.taskId);
      expect((await store.active()).single.revision, 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('称呼与回忆在对话中核对 $scale', (tester) async {
      final thread = await repo.agent.generalThread();
      await repo.agent.answer(await repo.agent.send(thread.id, '以后叫我小满吧'));
      await open(
        tester,
        AgentWorkbenchScreen(runtime: repo.agent),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await waitForLocal(tester, find.text('核对称呼'));
      await tap(tester, find.text('核对称呼'));
      await capture(tester, 'address-review-$scale');
      await tap(tester, find.text('取消'));
      expect(repo.profile.address, isEmpty);
      await tester.pumpWidget(const SizedBox());
      final store = CompanionMemoryStore(repo.database);
      for (final name in ['蓝色', '红色']) {
        await insertRecord(
          repo,
          id: name,
          title: '$name收纳盒',
          createdAt: DateTime(2026, 10, 3),
        );
        await store.confirm(
          await CompanionMemoryStore.sourceOn(repo.database, name),
          '相机放在$name收纳盒',
        );
      }
      await repo.agent.answer(await repo.agent.send(thread.id, '还记得相机放在哪里吗？'));
      await open(
        tester,
        AgentWorkbenchScreen(runtime: repo.agent),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await waitForLocal(tester, find.text('补充线索'));
      await capture(tester, 'memory-ask-$scale');
      expect(find.textContaining('红色收纳盒'), findsNothing);
      final input = find.byType(TextField).last;
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.text('换个话题'), findsOneWidget);
      await tester.enterText(input, '蓝色的那个');
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      await waitForLocal(tester, find.textContaining('蓝色收纳盒'));
      expect(find.text('补充线索'), findsNothing);
      expect(find.textContaining('红色收纳盒'), findsNothing);
      await capture(tester, 'memory-answer-$scale');
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('逐次确认的资料和费用说明 $scale', (tester) async {
      final thread = await repo.agent.generalThread();
      await repo.agent.answerLocally(
        await repo.agent.send(thread.id, '上次看海是什么时候？'),
      );
      await open(
        tester,
        AgentWorkbenchScreen(runtime: repo.agent),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await waitForLocal(tester, find.text('在本机处理'));
      await tap(tester, find.text('在本机处理'));
      await waitForLocal(tester, find.textContaining('没有把问题发给在线对话服务'));
      await capture(tester, 'reply-origin-$scale');
      const settings = MethodChannel('app.yanzhen.tianlai/ai_config');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        settings,
        (call) async => {
          'minimaxApiKey': 'fixture',
          'deepseekApiKey': 'fixture',
          'useBuildDefaults': false,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(settings, null));
      await tap(tester, find.text('在本机处理'));
      await tester.tap(find.byTooltip('刷新对话'));
      await waitForLocal(tester, find.text('在线对话 · DeepSeek'));
      final context = tester.element(find.byType(AgentWorkbenchScreen));
      for (final custom in [false, true]) {
        final decision = showDialog<bool>(
          context: context,
          builder: (_) => ReplyServiceReview(
            review: (
              destination: custom
                  ? 'https://dialog.example.test'
                  : 'https://api.deepseek.com',
              customDestination: custom,
              historyCount: custom ? 0 : 3,
              memoryCount: custom ? 0 : 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('可能另外收费'), findsOneWidget);
        expect(find.textContaining('0 条'), findsNothing);
        expect(find.textContaining('系统提示'), findsNothing);
        expect(
          find.textContaining('https://dialog.example.test'),
          custom ? findsOneWidget : findsNothing,
        );
        if (!custom) expect(find.textContaining('3 条以往消息'), findsOneWidget);
        await capture(
          tester,
          custom ? 'review-custom-$scale' : 'review-once-$scale',
        );
        if (custom) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(
            find.widgetWithText(TextButton, '在本机处理').hitTestable(),
          );
        }
        await tester.pumpAndSettle();
        expect(await decision, isNot(true));
        expect(find.text('在本机处理'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('MiSans 主题、应用内署名与协议入口', (tester) async {
    for (final space in TianlaiVisualSpace.values) {
      final text = buildTheme(space: space).textTheme;
      expect(text.headlineLarge!.fontFamily, 'MiSans');
      expect(text.headlineLarge!.fontWeight!.value, 200);
      expect(text.bodyMedium!.fontWeight!.value, 250);
      expect(
        [
          text.headlineLarge,
          text.titleLarge,
          text.titleMedium,
          text.bodyLarge,
          text.bodyMedium,
          text.bodySmall,
        ].map((e) => e!.fontSize),
        [26, 20, 17, 15, 14, 12],
      );
    }
    await open(tester, MyScreen(repository: repo));
    await tap(tester, find.text('关于天籁'));
    expect(find.textContaining('本应用使用小米 MiSans'), findsOneWidget);
    await tap(tester, find.text('字体与第三方许可'));
    await tap(tester, find.text('MiSans 字体知识产权许可协议'));
    await waitForLocal(tester, find.byType(SelectableText));
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      contains('MiSans Font Intellectual Property License Agreement'),
    );
  });

  testWidgets('生活刻度 空白仅浏览不写入，精确输入取消不污染草稿', (tester) async {
    await startShell(tester, 1);
    await tap(tester, find.text('生活').last);
    await tap(tester, find.byTooltip('指标录入'));
    await tap(tester, find.byKey(const ValueKey('metric-tab-bloodPressure')));
    await tap(tester, find.byKey(const ValueKey('precise-input')));
    await tester.enterText(
      find.byKey(const ValueKey('life-entry-systolic')),
      '111',
    );
    await tap(tester, find.text('取消'));
    await tap(tester, find.text('保存'));
    await waitForLocal(tester, find.text('记录一餐'));
    final day = await LifeStore.of(repo).day(DateTime.now());
    expect(day!.weight, isNull);
    expect(day.bloodPressure, isNull);
    expect(day.steps!.value, 5276);
  });

  testWidgets('生活刻度 拨动三项、单位、步数组与血压独立保存', (tester) async {
    final day = DateTime.now();
    final store = LifeStore.of(repo);
    await store.saveWeight(day, 65.4);
    await store.saveBloodPressure(day, systolic: 120, diastolic: 80, pulse: 72);
    await startShell(tester, 1);
    await tap(tester, find.text('生活').last);
    await tap(tester, find.byTooltip('指标录入'));
    Future<void> snap(String name) async {
      if (!Platform.environment.containsKey('TL027_CAPTURES')) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'misans-$name');
    }

    Future<void> slide(String id, double y) async {
      final wheel = find.byKey(ValueKey('wheel-$id'));
      await tester.drag(wheel, Offset(0, y));
      await tester.pumpAndSettle();
    }

    await snap('weight');
    await slide('weight', -60);
    expect(find.text('65.5 kg'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('metric-tab-steps')));
    await snap('steps');
    await slide('steps-1000', -60);
    await slide('steps-1', 60);
    expect(find.text('6,275 步'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('metric-tab-bloodPressure')));
    await snap('pressure');
    await slide('systolic', -60);
    await slide('diastolic', 60);
    expect(find.text('121 / 79'), findsOneWidget);
    await tap(tester, find.text('保存'));
    await waitForLocal(tester, find.text('记录一餐'));
    final saved = (await store.day(day))!;
    expect(saved.weight!.value, 65.5);
    expect(saved.steps!.value, 6275);
    expect(saved.bloodPressure!.value.systolic, 121);
    expect(saved.bloodPressure!.value.diastolic, 79);
    expect(saved.bloodPressure!.value.pulse, 72);
  });

  testWidgets('生活刻度 滑动中保存采用当下的刻度，未动的列仍为空', (tester) async {
    await startShell(tester, 1);
    tianlaiReduceMotionOverride.value = false;
    await tap(tester, find.text('生活').last);
    await tap(tester, find.byTooltip('指标录入'));
    final wheel = find.byKey(const ValueKey('wheel-weight'));
    await tester.fling(wheel, const Offset(0, -105), 1300);
    await tester.pump(const Duration(milliseconds: 16));
    final label = tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('metric-tab-weight')),
            matching: find.textContaining('kg'),
          ),
        )
        .data!;
    final expected = double.parse(label.split(' ').first);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await waitForLocal(tester, find.text('记录一餐'));
    final day = await LifeStore.of(repo).day(DateTime.now());
    expect(day!.weight!.value, expected);
    expect(day.bloodPressure, isNull);
  });

  testWidgets('生活刻度 步数上限和单侧血压不会误写', (tester) async {
    await startShell(tester, 1);
    await tap(tester, find.text('生活').last);
    await tap(tester, find.byTooltip('指标录入'));
    await tap(tester, find.byKey(const ValueKey('metric-tab-steps')));
    await tap(tester, find.byKey(const ValueKey('precise-input')));
    await tester.enterText(
      find.byKey(const ValueKey('life-entry-steps')),
      '100000',
    );
    await tap(tester, find.text('完成'));
    final ones = find.byKey(const ValueKey('wheel-steps-1'));
    await tester.drag(ones, const Offset(0, -60));
    await tester.pumpAndSettle();
    await tap(tester, find.text('保存'));
    expect(find.textContaining('步数需要在'), findsOneWidget);
    await tester.drag(ones, const Offset(0, 60));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('metric-tab-bloodPressure')));
    await tester.drag(
      find.byKey(const ValueKey('wheel-systolic')),
      const Offset(0, -60),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('保存'));
    expect(find.text('收缩压和舒张压需要一起填写。'), findsOneWidget);
    final day = await LifeStore.of(repo).day(DateTime.now());
    expect(day!.steps!.value, 5276);
    expect(day.bloodPressure, isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('全站走查 首页与跨栏查找 $scale', (tester) async {
      await startShell(tester, scale);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'companion-$scale');
      await tap(tester, find.text('生活').last);
      await waitForLocal(tester, find.text('记录一餐'));
      await capture(tester, 'life-$scale');
      await tap(tester, find.text('记忆').last);
      await waitForLocal(tester, find.text('我对你的了解'));
      await capture(tester, 'memory-$scale');
      await tap(tester, find.text('我的').last);
      await capture(tester, 'settings-$scale');
      final archive = find.text('备份与找回记录');
      await tester.scrollUntilVisible(
        archive,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tap(tester, archive);
      await waitForLocal(tester, find.text('本机查找'));
      await capture(tester, 'archive-$scale');
      await tap(tester, find.text('本机查找'));
      final search = find.byKey(const Key('companion-search'));
      expect(search, findsOneWidget);
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      await tester.enterText(search, '散步');
      await waitForLocal(tester, find.text('记忆结果'));
      await capture(tester, 'lookup-$scale');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('留给未来预览'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('备份与找回记录'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('转场 主栏快速换向保留草稿，减少动效立即落位，连点只开一层', (tester) async {
    await startShell(tester, 1);
    tianlaiReduceMotionOverride.value = false;
    final draft = find.byType(TextField).last;
    await tester.enterText(draft, '写到一半');
    double x() => tester
        .widget<Transform>(find.byKey(const Key('section-arrival')))
        .transform
        .storage[12];
    await tester.tap(find.text('我的').last);
    await tester.pump();
    expect(x(), greaterThan(0));
    await tester.pump(const Duration(milliseconds: 80));
    expect(x(), inExclusiveRange(0, 16));
    expect(find.byKey(const ValueKey('nav-wave-3')), findsOneWidget);
    await tester.tap(find.text('生活').last);
    await tester.pump();
    expect(x(), lessThan(0));
    await tester.pump(const Duration(milliseconds: 270));
    expect(x(), 0);
    tianlaiReduceMotionOverride.value = true;
    await tester.tap(find.text('我的').last);
    await tester.pump();
    expect(x(), 0);
    final account = tester.getCenter(find.text('账号与同步').hitTestable());
    await tester.tapAt(account);
    await tester.tapAt(account);
    await waitForLocal(tester, find.text('本机记录'));
    await tap(tester, find.byType(BackButton));
    expect(find.byTooltip('音乐').hitTestable(), findsOneWidget);
    await tap(tester, find.text('陪伴').last);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '写到一半',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('转场 进入和返回保持相同方向，系统减少动效跳过位移', (tester) async {
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const Scaffold(body: Text('第二页')),
                  ),
                ),
                child: const Text('打开第二页'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开第二页'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final second = find.text('第二页');
      expect(
        tester.getTopLeft(second).dx,
        reduced ? equals(0) : greaterThan(0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(second).dx, 0);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      if (!reduced) expect(tester.getTopLeft(second).dx, greaterThan(0));
      await tester.pumpAndSettle();
      expect(find.text('打开第二页'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('全站走查 中央音乐连点只开一层，失败重试后加载中也可返回', (tester) async {
    final pending = Completer<void>();
    var calls = 0;
    await startShell(
      tester,
      1,
      playback: () async {
        if (++calls == 1) throw StateError('播放服务未就绪');
        await pending.future;
      },
    );
    await tap(tester, find.text('生活').last);
    final music = find.byTooltip('音乐');
    final spot = tester.getCenter(music.hitTestable());
    await tester.tapAt(spot);
    await tester.tapAt(spot);
    await tester.pumpAndSettle();
    final retry = find.text('重新读取');
    expect(retry.hitTestable(), findsOneWidget);
    expect(find.textContaining('Bad state'), findsNothing);
    await capture(tester, 'music-error');
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(calls, 2);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('正在打开音乐…'), findsOneWidget);
    await capture(tester, 'music-loading');
    await tap(tester, find.byType(BackButton));
    expect(find.text('记录一餐').hitTestable(), findsOneWidget);
    pending.complete();
    await tester.pumpWidget(const SizedBox());
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('第四批 个人收藏与相册年龄滑尺 $scale', (tester) async {
      final temp = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('album-preview-'),
      ))!;
      final local = (await tester.runAsync(
        () => RecordRepository.open(
          '${temp.path}/records.sqlite',
          factory: databaseFactoryFfiNoIsolate,
        ),
      ))!;
      addTearDown(() async {
        await local.close();
        await temp.delete(recursive: true);
      });
      await tester.runAsync(() async {
        final originals = await local.attachments.originalsDirectory.create(
          recursive: true,
        );
        await local.album.configureBirthDate(DateTime(2020, 1, 2));
        for (final (i, asset) in [
          'life-lake',
          'life-path',
          'life-dusk',
          'companion-noon',
        ].indexed) {
          final bytes = await rootBundle.load('assets/visuals/$asset.webp');
          final image = await ui.instantiateImageCodec(
            bytes.buffer.asUint8List(),
          );
          final frame = await image.getNextFrame();
          final file = await File(
            '${originals.path}/$asset.webp',
          ).writeAsBytes(bytes.buffer.asUint8List());
          final media = await local.attachments.registerCopied(
            id: asset,
            filePath: file.path,
            kind: AttachmentKind.image,
            mime: 'image/webp',
            displayName: '$asset.webp',
            width: frame.image.width,
            height: frame.image.height,
            durationMs: 0,
          );
          frame.image.dispose();
          image.dispose();
          final photo = await local.album.addPhoto(
            mediaId: media.id,
            capturedAt: i == 3 ? albumPendingDate : DateTime(2026 - i, 4, 18),
          );
          if (i == 0) {
            await local.save(
              RecordDraft(
                id: 'note',
                scope: 'photo',
                kind: DraftKind.create,
                entryId: 'caption',
                targetId: null,
                baseRevision: null,
                occurredAt: DateTime(2026, 4, 18),
                body: '那天风很轻，小桐一直望着湖上的小船。',
                albumPhotoId: photo.id,
              ),
            );
          }
        }
        await insertRecord(
          local,
          id: 'first',
          createdAt: DateTime(2026, 4, 18),
          title: '春天的风',
        );
      });
      await open(
        tester,
        MyScreen(repository: local),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await waitForLocal(tester, find.text('4 张'));
      expect(find.text('1 篇'), findsOneWidget);
      await tester.runAsync(() async {
        for (final photo in await local.album.list()) {
          final file = FileImage(File(photo.media.path));
          await precacheImage(file, tester.element(find.byType(MyScreen)));
          await precacheImage(
            ResizeImage(file, width: 420),
            tester.element(find.byType(MyScreen)),
          );
        }
        for (final asset in [
          TianlaiVisualAssets.objectGrowthAlbum,
          TianlaiVisualAssets.objectVoiceJournal,
          'assets/editorial/xiaotong-mosaic-hero-v1.png',
        ]) {
          await precacheImage(
            AssetImage(asset),
            tester.element(find.byType(MyScreen)),
          );
        }
      });
      await tester.pumpAndSettle();
      await capture(tester, 'personal-$scale');
      await tap(tester, find.text('成长相册'));
      await waitForLocal(tester, find.text('2026年4月18日'));

      await tester.pumpAndSettle();
      await capture(tester, 'growth-$scale');
      expect(find.text('6 岁'), findsOneWidget);
      await tap(tester, find.byTooltip('下一组照片'));
      expect(find.text('2025年4月18日'), findsOneWidget);
      await tap(tester, find.text('2025年4月18日'));
      await waitForLocal(tester, find.text('修改拍摄日期'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await waitForLocal(tester, find.text('2025年4月18日'));
      await tester.drag(
        find.byKey(const Key('album-age-ruler')),
        Offset(scale == 1 ? -76 : -166, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('2024年4月18日'), findsOneWidget);
      await tap(tester, find.byTooltip('下一组照片'));
      expect(find.text('拍摄日期待确认'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('album-period:6 岁')));
      await waitForLocal(tester, find.text('2026年4月18日'));
      await tap(tester, find.byType(BackButton));
      expect(find.text('4 张'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets('第四批 随感书签预览确认与换歌 $scale', (tester) async {
      final temp = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('music-preview-'),
      ))!;
      final playback = FakePlayback();
      final music = MusicSession(
        MusicLibrary(Directory('${temp.path}/music')),
        playback,
        probe: (_) async => const Duration(seconds: 224),
      );
      addTearDown(() async {
        music.dispose();
        playback.dispose();
        await music.library.pendingWrites.timeout(const Duration(seconds: 5));
        await temp.delete(recursive: true);
      });
      await tester.runAsync(() async {
        await music.open();
        await music.importFiles([
          await writeSyntheticWave(temp, '山川之间'),
          await writeSyntheticWave(temp, '晴朗', frequency: 510),
        ]);
        await music.select(0);
        final lrc = await File('${temp.path}/山川之间.lrc').writeAsString(
          [
            '[00:00.00]石阶还留着雨水',
            '[00:16.00]鞋尖碰响一片小小的天',
            '[00:32.00]慢一点吧',
            '[00:48.00]听见树叶把风翻了个面',
            '[01:00.00]我们走过低低的桥',
            '[01:10.00]日光在袖口打转',
            '[01:20.00]一只白鸟把河面轻轻划开',
            '[01:30.00]山影又慢慢合拢',
            '[01:42.00]我把这段路折进信里',
            '[01:54.00]等下一场雨来拆',
            '[02:16.00]慢一点吧',
            '[02:38.00]让鞋尖的水珠落下来',
            '[03:00.00]远处有一盏灯',
            '[03:22.00]一闪一闪地等我',
          ].join('\n'),
        );
        await music.addLyrics(music.current!.reference.id, lrc);
        await music.seek(const Duration(seconds: 82));
      });
      final song = music.current!.reference;
      for (final (second, words) in [
        (35, '弦乐刚刚进来。'),
        (91, '那一年的夏天，我们沿着河堤走到日落。'),
        (95, '这里想再听一遍。'),
        (173, '像远处的风声。'),
      ]) {
        await repo.save(
          RecordDraft(
            id: 'draft-$second',
            scope: 'song:$second',
            kind: DraftKind.create,
            entryId: 'note-$second',
            targetId: null,
            baseRevision: null,
            occurredAt: DateTime(2026, 12, 13),
            body: words,
            song: SongSnapshot(
              id: song.id,
              title: song.title,
              artist: song.artist,
              positionMs: second * 1000,
            ),
          ),
        );
      }
      await open(
        tester,
        Theme(
          data: buildTheme(brightness: Brightness.dark),
          child: MusicPlayerScreen(
            session: music,
            onCreateRecord: (_) {},
            recordsBuilder: (_, _) => const SizedBox(),
            momentsBuilder: (context, session, song, duration) => SongMoments(
              repository: repo,
              session: session,
              song: song,
              duration: duration,
            ),
          ),
        ),
        width: scale == 1 ? 390 : 340,
        scale: scale,
      );
      final cluster = find.byKey(const ValueKey('song-mark:note-91'));
      await waitForLocal(tester, cluster);
      expect(find.byKey(const ValueKey('song-mark:note-95')), findsNothing);
      await capture(tester, 'disc-$scale');
      final line = find.byKey(const Key('playing-lyric'));
      if (scale == 1) {
        expect(line, findsOneWidget);
        expect(
          find.descendant(of: line, matching: find.text('一只白鸟把河面轻轻划开')),
          findsOneWidget,
        );
      }
      await tester.tap(scale == 1 ? line : find.text('歌词').first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('歌词偏移'), findsOneWidget);
      await capture(tester, 'lines-$scale');
      await tester.tap(find.text('播放').last);
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(cluster));
      await tester.pumpAndSettle();
      expect(playback.position, const Duration(seconds: 82));
      await capture(tester, 'bookmarks-$scale');
      final jump = find.byKey(const ValueKey('return-to:note-91'));
      await tester.ensureVisible(jump);
      await tester.runAsync(() => tester.tap(jump));
      await tester.pumpAndSettle();
      for (var i = 0; i < 60 && music.busy; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(music.busy, isFalse);
      expect(playback.position, const Duration(seconds: 91));
      await tap(tester, cluster);
      await tester.runAsync(() => music.select(1));
      await tester.pumpAndSettle();
      expect(find.text('歌曲已切换'), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(cluster, findsNothing);
      expect(playback.position, Duration.zero);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets('第三批 实际 WAV 波形与定位 $scale', (tester) async {
      final folder = await tester.runAsync(
        () => Directory.systemTemp.createTemp('original-preview-'),
      );
      final local = (await tester.runAsync(
        () => RecordRepository.open(
          '${folder!.path}/local.sqlite',
          factory: databaseFactoryFfiNoIsolate,
        ),
      ))!;
      addTearDown(() async {
        await local.close();
        await folder!.delete(recursive: true);
      });
      final draft = RecordDraft(
        id: 'voice',
        scope: 'audio:echo',
        kind: DraftKind.create,
        entryId: 'entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 13, 16),
        title: '风从桥的那头来',
        body: '走到旧桥那儿，我停下来，录了一小段河边的声音。',
        recordingIds: const ['echo'],
      );
      await tester.runAsync(() async {
        await local.recordings.create('echo', draft);
        final dir = local.recordings.sessionPath('echo');
        for (var i = 0; i < 2; i++) {
          await writeTestWav(dir, ordinal: i, seconds: 12);
          final wav = File('$dir/segment-00000$i.wav');
          final bytes = await wav.readAsBytes();
          final pcm = ByteData.sublistView(bytes);
          for (var j = 44; j < bytes.length; j += 2) {
            final t = (j - 44) / 32000 + 12 * i;
            final amp = t < 1 || t > 22
                ? 0
                : math.pow(math.sin(t * .57), 2) * .6 + .25;
            pcm.setInt16(
              j,
              (29000 * amp * math.sin(t * 1710) * math.cos(t * 4.6)).round(),
              Endian.little,
            );
          }
          await wav.writeAsBytes(bytes);
        }
        await local.recordings.setStatus('echo', 'ready');
        await local.recordings.reconcile('echo');
        await local.save(draft);
      });
      await open(
        tester,
        RecordDetail(repository: local, entryId: draft.entryId),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      final slider = find.byKey(const Key('original-wave-seek'));
      await waitForLocal(tester, slider);
      await tester.ensureVisible(slider);
      for (
        var i = 0;
        i < 60 &&
            tester
                .widget<OriginalWaveform>(find.byType(OriginalWaveform))
                .peaks
                .isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      final peaks = tester
          .widget<OriginalWaveform>(find.byType(OriginalWaveform))
          .peaks;
      expect(peaks.first, 0);
      expect(peaks.reduce(math.max), greaterThan(.5));
      final rect = tester.getRect(slider);
      await tester.tapAt(Offset(rect.left + rect.width * .4, rect.center.dy));
      await tester.pumpAndSettle();
      expect(find.text('00:09'), findsOneWidget);
      await capture(tester, 'wave-$scale');
      await tap(tester, find.byKey(const Key('original-chapters')));
      await capture(tester, 'parts-$scale');
      await tap(tester, find.byKey(const Key('original-part-1')));
      expect(find.text('00:12'), findsOneWidget);
      expect(find.byTooltip('回听原音'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets('第三批 记忆逐条溯源与撤回 $scale', (tester) async {
      final store = CompanionMemoryStore(repo.database);
      for (final (id, day, title, body, note) in [
        ('film', 9, '第一卷胶片', '洗出来的照片有点糊，却比手机里那张更像那天的风。', '我在学着用胶片拍照。'),
        ('music', 11, '雨天听的唱片', '下雨的晚上，放了一张轻轻的钢琴曲。', '我喜欢在雨天听钢琴。'),
      ]) {
        await insertRecord(
          repo,
          id: id,
          createdAt: DateTime(2026, 12, day),
          title: title,
          body: body,
        );
        await store.confirm(
          await CompanionMemoryStore.sourceOn(repo.database, id),
          note,
        );
      }
      await startShell(tester, scale);
      await tap(tester, find.text('记忆').last);
      await waitForLocal(tester, find.text('我喜欢在晚饭后沿河散步。'));
      await tap(tester, find.text('我喜欢在晚饭后沿河散步。'));
      expect(find.textContaining('今天走了另一条'), findsOneWidget);
      await capture(tester, 'origins-$scale');
      await tap(tester, find.text('回到记录  ↗'));
      await waitForLocal(tester, find.text('今天走了另一条回家的路。'));
      expect(
        tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
        'hike',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('今天走了另一条'), findsOneWidget);
      await tap(tester, find.text('我喜欢在雨天听钢琴。'));
      expect(find.textContaining('今天走了另一条'), findsNothing);
      expect(find.textContaining('下雨的晚上'), findsOneWidget);
      await store.stop(
        (await store.list()).firstWhere((m) => m.source.id == 'music'),
      );
      // 双倍字号下第二条已滚出页首计数所在的惰性列表窗口。
      Scrollable.of(tester.element(find.text('我喜欢在雨天听钢琴。'))).position.jumpTo(0);
      repo.notifyChanged();
      await waitForLocal(tester, find.textContaining('2 条记忆'));
      expect(find.textContaining('下雨的晚上'), findsNothing);
      await tap(tester, find.text('我喜欢在晚饭后沿河散步。'));
      expect(find.textContaining('今天走了另一条'), findsOneWidget);
      await repo.database.update(
        'entries',
        {'allow_ai': 0},
        where: 'id = ?',
        whereArgs: ['hike'],
      );
      repo.notifyChanged();
      await waitForLocal(tester, find.textContaining('1 条记忆'));
      expect(find.textContaining('今天走了另一条'), findsNothing);
      expect(find.text('河边的傍晚'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets('第十批 长对话回到末尾和展开书写保留草稿 $scale', (tester) async {
      final agent = repo.agent;
      final thread = await agent.generalThread();
      for (final (question, answer) in [
        ('今天又去河边走了走。', '还是上次那条小路吗？'),
        ('嗯，河边的柳树都黄了。', '想把这一幕写进手札吗？'),
        ('我想从声音写起。', '那就闭上眼睛想一想，先听到了什么？'),
        ('风声，树叶沙沙响。', '风停的时候呢？'),
        ('一辆自行车从身后经过。', '还记得车铃是什么声音吗？'),
        ('很轻，像碰了一下杯沿。', '“风停了。身后叮的一声，像谁轻轻碰了一下杯沿。”\n\n这样开头，像你记得的那个傍晚吗？'),
      ]) {
        final id = await agent.send(thread.id, question);
        await agent.answer(
          id,
          overrideProvider: FakeAgentProvider([
            (content: answer, toolCalls: []),
          ]),
        );
      }
      var draft = '';
      await open(
        tester,
        AgentWorkbenchScreen(
          runtime: agent,
          onDraftChanged: (s, _) => draft = s,
        ),
        asDetail: true,
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      final scroll = find.byType(CustomScrollView).first;
      tianlaiReduceMotionOverride.value = scale > 1;
      await tester.drag(scroll, const Offset(0, 600));
      await tester.pumpAndSettle();
      final controller = tester.widget<CustomScrollView>(scroll).controller!;
      final reading = controller.offset;
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(reading, 1));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('回到最新回复'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('回到最新回复'), findsNothing);
      expect(controller.position.extentAfter, lessThan(1), reason: '回到最新');
      const words = '沿着桥下的小路走了一会儿。\n我还想写一写那辆自行车。';
      await tester.enterText(find.byType(TextField).last, words);
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1), reason: '草稿展开');
      await capture(tester, 'draft-chat-$scale');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      expect(find.byTooltip('展开书写').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('展开书写'));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const Key('agent-long-draft'));
      await tester.enterText(sheet, '$words\n还有消失在河湾的船。');
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(sheet).dy, lessThanOrEqualTo(544));
      expect(find.text('收起').hitTestable(), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await capture(tester, 'long-chat-$scale');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft, endsWith('河湾的船。'));
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        draft,
      );
      expect(await agent.messages(thread.id), hasLength(12));
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets('第三批 对话引用保留草稿不发送 $scale', (tester) async {
      final agent = repo.agent;
      final thread = await agent.generalThread();
      const answer = '可以先写一个声音。比如风穿过桥洞的那一刻，你听见了什么？';
      for (final (question, reply) in [
        ('想记下今天傍晚的散步，却不知道从哪儿写起。', answer),
        ('有一辆自行车经过，铃声特别清楚。', '那就从这声车铃开始吧。\n\n“桥下的风正好停了一下，一声车铃从身后追上来。”'),
      ]) {
        final message = await agent.send(thread.id, question);
        await agent.answer(
          message,
          overrideProvider: FakeAgentProvider([
            (content: reply, toolCalls: []),
          ]),
        );
      }
      final turns = await agent.messages(thread.id);
      await open(
        tester,
        AgentWorkbenchScreen(runtime: agent),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await capture(tester, 'dialogue-$scale');
      await tester.enterText(find.byType(TextField), '原来的想法');
      await tap(tester, find.byKey(ValueKey('agent-quote:${turns.last.id}')));
      await capture(tester, 'pick-quote-$scale');
      await tap(tester, find.byKey(const ValueKey('agent-paragraph:2')));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '原来的想法\n「${turns.last.text.split('\n').last}」\n',
      );
      expect((await agent.messages(thread.id)).length, turns.length);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('第三批 开场建议只写入草稿', (tester) async {
    await open(tester, AgentWorkbenchScreen(runtime: repo.agent));
    await capture(tester, 'opening');
    await tap(tester, find.text('一起回顾今天的记录'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '一起回顾今天的记录',
    );
    expect(
      await repo.agent.messages((await repo.agent.generalThread()).id),
      isEmpty,
    );
  });
  testWidgets('全站走查 记忆入口与撤权后实时更新', (tester) async {
    await startShell(tester, 1);
    await tap(tester, find.byTooltip('记忆与待确认提议'));
    await waitForLocal(tester, find.text('我对你的了解'));
    expect(find.byTooltip('音乐'), findsOneWidget);
    final store = CompanionMemoryStore(repo.database);
    await store.stop((await store.list()).single);
    repo.notifyChanged();
    await waitForLocal(tester, find.text('我还没有记住你的偏好。'));
    expect(find.text('我喜欢在晚饭后沿河散步。'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('每日简报'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  for (final scale in [1.0, 2.0]) {
    Future<void> showTool(WidgetTester tester, Widget page) async {
      await open(
        tester,
        Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                ctx,
                MaterialPageRoute(builder: (_) => page),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
        scale: scale,
        width: scale == 1 ? 390 : 340,
      );
      await tap(tester, find.text('打开'));
    }

    testWidgets('第五批 登录与注册的切换不带入密码 $scale', (tester) async {
      await showTool(
        tester,
        SyncAccountScreen(repository: repo, cloud: _AccountPreview(repo)),
      );
      await capture(tester, 'account-$scale');
      await tester.enterText(find.byType(TextField).first, 'demo@example.test');
      await tester.enterText(find.byType(TextField).last, 'sample');
      await tap(tester, find.byTooltip('显示密码'));
      expect(
        tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isFalse,
      );
      await tester.scrollUntilVisible(
        find.text('注册'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('注册'));
      final password = tester.widget<TextField>(find.byType(TextField).last);
      expect(password.controller!.text, isEmpty);
      expect(password.obscureText, isTrue);
      await capture(tester, 'signup-$scale');
      await tester.scrollUntilVisible(
        find.text('创建账号'),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('创建账号'));
      expect(find.text('密码至少 8 位。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('第五批 在线服务下钻与清除取消 $scale', (tester) async {
      const channel = MethodChannel('app.yanzhen.tianlai/ai_config');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'read');
        return <String, String>{};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await showTool(tester, AiConfigScreen(repository: repo));
      expect(find.byType(TextField), findsNothing);
      await capture(tester, 'services-$scale');
      await tap(tester, find.text('文字对话与润色'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        isTrue,
      );
      await capture(tester, 'service-key-$scale');
      await tester.enterText(find.byType(TextField), 'fixture-only');
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text('继续编辑'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'fixture-only',
      );
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tap(tester, find.text('文字对话与润色'));
      await tester.scrollUntilVisible(
        find.text('高级设置'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, find.text('高级设置'));
      expect(find.byType(TextField), findsNWidgets(7));
      await tap(tester, find.text('高级设置'));
      await tester.scrollUntilVisible(
        find.text('清除本机服务设置'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, find.text('清除本机服务设置'));
      await tap(tester, find.text('取消'));
      expect(find.text('清除服务设置？'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('第五批 手机资料不主动授权 $scale', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(phoneChannel, (call) async {
        if (call.method == 'agendaStatus') return true;
        if (call.method == 'agendaToday') {
          final today = DateUtils.dateOnly(DateTime.now());
          return [
            for (final hour in [10, 13])
              {
                'title': '站立锻炼',
                'all': false,
                'start': today
                    .add(Duration(hours: hour, minutes: 30))
                    .millisecondsSinceEpoch,
                'end': today
                    .add(Duration(hours: hour, minutes: 40))
                    .millisecondsSinceEpoch,
              },
          ];
        }
        expect(call.method, 'status');
        return {'sms': false, 'notices': true};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
      const health = MethodChannel(healthConnectChannelName);
      messenger.setMockMethodCallHandler(health, (call) async {
        expect(call.method, 'grantedKinds');
        return <String>[];
      });
      addTearDown(() => messenger.setMockMethodCallHandler(health, null));
      await showTool(tester, PhoneSourcesScreen(repository: repo));
      await waitForLocal(tester, find.text('连接').at(2));
      await capture(tester, 'access-$scale');
      expect(find.text('已连接'), findsOneWidget);
      expect(find.text('站立锻炼'), findsNWidgets(2));
      await tap(tester, find.text('短信'));
      await capture(tester, 'allow-$scale');
      await tap(tester, find.text('暂不允许'));
      await tap(tester, find.text('当前通知'));
      expect(find.text('在系统设置中撤回权限'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('第五批 飞书范围表单取消 $scale', (tester) async {
      await showTool(tester, ConnectorManageScreen(repository: repo));
      await waitForLocal(tester, find.text('连接飞书'));
      await capture(tester, 'sources-$scale');
      await tap(tester, find.text('连接飞书'));
      await capture(tester, 'feishu-$scale');
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextField).last);
      await tester.pumpAndSettle();
      await tap(tester, find.text('保存授权'));
      expect(find.text('请填写显示名和访问令牌。').hitTestable(), findsOneWidget);
      await tap(tester, find.text('取消'));
      expect(await repo.agent.connectorAccounts(), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('第五批 备份附加范围默认关闭 $scale', (tester) async {
      await showTool(tester, ArchiveScreen(repository: repo));
      await waitForLocal(tester, find.textContaining('文字记录与补充'));
      await capture(tester, 'copy-$scale');
      await tester.ensureVisible(find.text('保存一份副本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存一份副本'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .map((e) => e.value),
        [false, false, false, false],
      );
      await capture(tester, 'include-$scale');
      await tap(tester, find.text('取消'));
      expect(find.text('导出'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('连接应用 授权后查找，取消核对保留结果，确认只追加到已有草稿', (tester) async {
    await startShell(tester, 1);
    final messenger = tester.binding.defaultBinaryMessenger;
    var granted = false;
    final requests = <String>[];
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      requests.add(call.method);
      switch (call.method) {
        case 'agendaStatus':
          return false;
        case 'status':
          return {'sms': granted, 'notices': false};
        case 'allowSms':
          granted = true;
          return true;
        case 'sms':
          expect(call.arguments, '取件');
          return [
            {'text': '请到青禾驿站取件', 'time': 1796961600000},
          ];
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await tester.enterText(find.byType(TextField).last, '帮我记一下');
    await tap(tester, find.text('我的').last);
    await tap(tester, find.text('连接应用'));
    await tap(tester, find.text('短信'));
    expect(requests, isNot(contains('allowSms')));
    await tap(tester, find.text('继续授权'));
    expect(find.text('查找短信'), findsOneWidget);
    expect(requests, isNot(contains('sms')));
    await capture(tester, 'sms-search');
    await tap(tester, find.text('取件'));
    await capture(tester, 'sms-result');
    await tap(tester, find.text('请到青禾驿站取件'));
    await tap(tester, find.text('取消'));
    await tap(tester, find.text('请到青禾驿站取件'));
    await capture(tester, 'sms-check');
    await tap(tester, find.text('放入草稿'));
    expect(find.byType(PhoneSourcesScreen), findsNothing);
    final draft = tester
        .widget<TextField>(find.byType(TextField).last)
        .controller!
        .text;
    expect(draft, startsWith('帮我记一下\n【短信摘录】'));
    expect(draft, endsWith('请到青禾驿站取件'));
    expect(requests.where((m) => m == 'sms'), hasLength(1));
    // 我的 → 连接应用 → 陪伴草稿 → 记忆，两次系统返回应逐级返回。
    await tap(tester, find.byTooltip('记忆与待确认提议'));
    await waitForLocal(tester, find.text('我对你的了解'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('每日简报'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('连接应用'), findsOneWidget);
    await tap(tester, find.text('陪伴').last);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      draft,
    );
    expect(requests.where((m) => m == 'sms'), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('连接应用 搜索列表、日历开关、管理、联系人单次选取', (tester) async {
    var calendar = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      switch (call.method) {
        case 'status':
          return {'sms': false, 'notices': false};
        case 'agendaStatus':
          return calendar;
        case 'agendaOn':
          calendar = true;
          return true;
        case 'agendaOff':
          calendar = false;
          return null;
        case 'agendaToday':
          expect(calendar, isTrue);
          return [];
        case 'contact':
          return {'name': '林夏', 'number': '888888'};
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await open(tester, PhoneSourcesScreen(repository: repo), asDetail: true);
    await tap(tester, find.byTooltip('搜索应用'));
    await tester.enterText(find.byType(TextField), '联系人');
    await tester.pumpAndSettle();
    expect(find.text('短信'), findsNothing);
    await tap(tester, find.text('联系人').last);
    expect(find.textContaining('林夏'), findsOneWidget);
    expect(find.textContaining('888888'), findsNothing);
    await capture(tester, 'contact');
    await tap(tester, find.text('取消'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('日历'));
    await tap(tester, find.text('继续授权'));
    expect(calendar, isTrue);
    expect(find.text('今天 0 项'), findsOneWidget);
    await tap(tester, find.text('管理'));
    await tap(tester, find.text('日历').last);
    await tap(tester, find.text('停止显示今日日历'));
    expect(calendar, isFalse);
    expect(find.text('今天 0 项'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('连接应用 通知授权返回后等本人搜索，系统返回保留筛选', (tester) async {
    var allowed = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    var settings = 0;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      switch (call.method) {
        case 'status':
          return {'sms': false, 'notices': allowed};
        case 'notificationSettings':
          settings++;
          return null;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await open(tester, const PhoneSourcesScreen.picker(), asDetail: true);
    await tap(tester, find.byTooltip('搜索应用'));
    await tester.enterText(find.byType(TextField), '通知');
    await tester.pumpAndSettle();
    await tap(tester, find.text('当前通知'));
    await tap(tester, find.text('继续授权'));
    expect(settings, 1);
    allowed = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('查找当前通知'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '通知',
    );
    expect(find.text('查找'), findsOneWidget);
    expect(find.text('短信'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('全站走查 我的各组入口和三级返回', (tester) async {
    await startShell(tester, 1);
    final input = find.byType(TextField).last;
    await tester.enterText(input, '尚未发送的文字');
    await tap(tester, find.text('我的').last);
    expect(tester.testTextInput.isVisible, isFalse);
    for (final (entry, title) in [
      ('账号与同步', '账号与同步'),
      ('成长相册', '成长相册'),
      ('全部手札记录', '记录'),
      ('对话与语音', '对话与语音'),
      ('熟悉的声音与音色', '声音管理'),
      ('连接应用', '连接应用'),
      ('备份与找回记录', '备份与找回记录'),
    ]) {
      final row = find.text(entry);
      await tester.scrollUntilVisible(
        row,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(row);
      await waitForLocal(
        tester,
        find.descendant(of: find.byType(AppBar), matching: find.text(title)),
      );
      if (entry == '连接应用') {
        for (final nested in ['健康数据', '其他应用']) {
          await tester.ensureVisible(find.text(nested));
          await tester.pumpAndSettle();
          await tester.tap(find.text(nested).hitTestable());
          await waitForLocal(
            tester,
            find.text(nested == '健康数据' ? '自动读取' : '连接飞书'),
          );
          expect(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.text(nested),
            ),
            findsOneWidget,
          );
          if (nested == '健康数据') await capture(tester, 'health');
          await tap(tester, find.byType(BackButton));
          expect(find.text('连接应用'), findsOneWidget);
        }
      }
      if (entry == '账号与同步') await capture(tester, 'local-account');
      final back = find.byType(BackButton);
      expect(back.hitTestable(), findsOneWidget, reason: entry);
      if (entry == '成长相册') {
        await tap(tester, find.byTooltip('成长故事'));
        await waitForLocal(tester, find.text('成长故事'));
        await tap(tester, back);
        expect(find.byTooltip('成长故事'), findsOneWidget);
      }
      if (entry == '全部手札记录') {
        await tap(tester, find.byTooltip('草稿与更多操作'));
        expect(find.text('从副本找回'), findsOneWidget);
        await tap(tester, find.text('保存一份副本'));
        expect(find.textContaining('ZIP 文件未加密'), findsOneWidget);
        await tap(tester, find.text('取消'));
        await tap(tester, find.byKey(const Key('record-calendar')));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('new-record')), findsOneWidget);
      }
      await tap(tester, back);
      expect(row.hitTestable(), findsOneWidget, reason: entry);
    }
    await tap(tester, find.text('陪伴').last);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller?.text,
      '尚未发送的文字',
    );
    await tester.pumpWidget(const SizedBox());
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('编辑走查 待办校验、返回确认、恢复原值与连点 $scale', (tester) async {
      await startShell(tester, scale);
      await tap(tester, find.text('每日简报'));
      await tap(tester, find.text('新建待办'));
      final save = find.text('确认保存');
      expect(
        find.descendant(of: find.byType(AppBar), matching: save).hitTestable(),
        findsOneWidget,
      );
      await tap(tester, save);
      expect(find.textContaining('请填写 1 到 80'), findsOneWidget);
      final title = find.byType(TextField).last;
      await tester.enterText(title, '取回新相框');
      await tester.pumpAndSettle();
      expect(find.textContaining('请填写 1 到 80'), findsNothing);
      await capture(tester, 'task-$scale');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('继续编辑'), findsOneWidget);
      await capture(tester, 'exit-$scale');
      await tap(tester, find.text('继续编辑'));
      expect(find.text('取回新相框'), findsOneWidget);
      await tester.enterText(title, '');
      await tester.pump();
      await tap(tester, find.byType(BackButton));
      expect(find.text('新建待办'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tap(tester, find.text('新建待办'));
      await tester.enterText(find.byType(TextField).last, '取回新相框');
      await tester.pump();
      final spot = tester.getCenter(save.hitTestable());
      await tester.tapAt(spot);
      await tester.tapAt(spot);
      await tester.pumpAndSettle();
      expect(
        (await FollowUpStore(
          repo.agent,
        ).active()).where((v) => v.task.title == '取回新相框'),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('编辑走查 生活清除、放弃、失败重试与连点 $scale', (tester) async {
      await startShell(tester, scale);
      await tap(tester, find.text('生活').last);
      await tap(tester, find.byTooltip('指标录入'));
      Future<void> changeSteps(String value) async {
        await tap(tester, find.byKey(const ValueKey('metric-tab-steps')));
        await tap(tester, find.byKey(const ValueKey('precise-input')));
        await tester.enterText(
          find.byKey(const ValueKey('life-entry-steps')),
          value,
        );
        await tap(tester, find.text('完成'));
      }

      final meal = find.byKey(const ValueKey('life-entry-meal'));
      final save = find.widgetWithText(TextButton, '保存');
      final store = LifeStore.of(repo);
      final now = DateTime.now();
      await capture(tester, 'wheel-empty-$scale');
      await changeSteps('');
      await tester.pump();
      await tap(tester, save);
      expect(find.text('清除已有指标？'), findsOneWidget);
      await capture(tester, 'clear-$scale');
      await tap(tester, find.text('继续编辑'));
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.text('放弃修改'));
      expect((await store.day(now))!.steps!.value, 5276);
      await tap(tester, find.byTooltip('指标录入'));
      await changeSteps('6000');
      await tester.ensureVisible(meal);
      await tester.enterText(meal, '蔬菜面');
      await tester.pumpAndSettle();
      await repo.database.execute(
        "CREATE TEMP TRIGGER fail_diet BEFORE INSERT ON life_diet_entries BEGIN SELECT RAISE(ABORT, 'private_test_error'); END",
      );
      await tap(tester, save);
      await waitForLocal(tester, find.textContaining('未能保存'));
      expect(find.textContaining('private_test_error'), findsNothing);
      expect((await store.day(now))!.steps!.value, 5276);
      expect(find.text('蔬菜面'), findsOneWidget);
      await capture(tester, 'retry-$scale');
      await repo.database.execute('DROP TRIGGER fail_diet');
      final spot = tester.getCenter(save.hitTestable());
      await tester.tapAt(spot);
      await tester.tapAt(spot);
      await tester.pumpAndSettle();
      await waitForLocal(tester, find.text('记录一餐'));
      expect(find.textContaining('未能保存'), findsNothing);
      expect((await store.day(now))!.steps!.value, 6000);
      expect((await store.dietFor(now)).single.name, '蔬菜面');
      await tap(tester, find.byTooltip('指标录入'));
      await changeSteps('');
      await tester.pump();
      await tap(tester, save);
      await tap(tester, find.text('清除并保存'));
      await waitForLocal(tester, find.text('记录一餐'));
      expect((await store.day(now))?.steps, isNull);
      expect((await store.dietFor(now)).single.name, '蔬菜面');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('全站走查 简报新建取消与生活历史逐层返回', (tester) async {
    await startShell(tester, 1);
    await tap(tester, find.text('每日简报'));
    await tap(tester, find.text('新建待办'));
    expect(find.text('确认保存'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await FollowUpStore(repo.agent).active(), hasLength(1));
    await tap(tester, find.byType(BackButton));
    // SQLite 在真实时钟里返回，先等内容出现，再等待转场结束。
    await tester.tap(find.text('生活').last.hitTestable());
    final steps = find.byKey(const ValueKey('life-metric-steps'));
    await waitForLocal(tester, steps);
    await tester.ensureVisible(steps);
    await tester.pump();
    await tester.tap(steps.hitTestable());
    await waitForLocal(tester, find.text('步数历史'));
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.byTooltip('指标录入'));
    expect(find.text('今日生活录入'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('生活选项'));
    await tap(
      tester,
      find.ancestor(
        of: find.text('仅看手札'),
        matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
      ),
    );
    expect(find.text('显示全部'), findsOneWidget);
    await tap(tester, find.text('显示全部'));
    expect(find.text('记录一餐'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  for (final scale in [1.0, 1.55]) {
    testWidgets('简报手动核对与撤回完成 $scale', (tester) async {
      final account = await repo.connectors.register(
        kind: ConnectorKind.githubIssues,
        displayName: 'GitHub · team/demo',
        configJson: '{"repository":"team/demo"}',
      );
      final runtime = AgentRuntime(
        repo,
        connectorFactory: (a) => _BriefFixture(a.id),
      );
      final store = FollowUpStore(runtime);
      final issue = await LinkedIssue.fromItem(
        repo.database,
        account,
        ConnectorItem(
          connectorId: account.id,
          kind: account.kind,
          externalId: '8',
          title: '#8 核对周末行程',
          excerpt: '',
          sourceUrl: Uri.https('github.com'),
          fetchedAt: DateTime.now(),
        ),
      );
      await store.save(
        (title: '核对周末行程', at: null),
        source: 'GitHub',
        issue: issue,
      );
      await open(
        tester,
        FollowUpScreen(store: store, draft: ''),
        scale: scale,
        width: scale == 1 ? 390 : 348,
      );
      await tap(tester, find.text('核对外部事项'));
      expect(find.text('状态  进行中 → 已关闭'), findsOneWidget);
      await capture(tester, scale == 1 ? 'brief-review' : 'brief-large');
      await tap(tester, find.text('完成待办'));
      await tap(tester, find.text('返回'));
      expect(await store.active(), hasLength(1));
      await tap(tester, find.text('保留本机'));
      await tap(tester, find.text('核对外部事项'));
      expect(find.text('完成待办'), findsNothing);
      expect(await store.active(), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('只读清单预览、取消、确认后日期不会变成午夜提醒', (tester) async {
    await repo.connectors.register(
      kind: ConnectorKind.microsoftTodo,
      displayName: 'Microsoft To Do · 日常',
      configJson: '{"listId":"demo","owner":"local"}',
    );
    final store = FollowUpStore(
      AgentRuntime(
        repo,
        connectorFactory: (a) => _BriefFixture(a.id, tasks: true),
      ),
    );
    await open(
      tester,
      FollowUpScreen(
        store: store,
        draft: '',
        now: () => DateTime(2026, 12, 12, 10),
      ),
    );
    expect(find.text('归还图书'), findsNothing);
    await tap(tester, find.text('核对外部事项'));
    expect(find.text('今天到期 · 1'), findsOneWidget);
    expect(find.text('已逾期 · 1'), findsOneWidget);
    await capture(tester, 'todo-preview');
    await tap(tester, find.text('确认明天的出发时间'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(await store.active(), isEmpty);
    await tap(tester, find.text('确认明天的出发时间'));
    await tap(tester, find.text('确认保存'));
    final task = (await store.active()).single;
    expect(task.day, '2026-12-12');
    expect(task.at, isNull);
    expect(task.remind, false);
    await open(
      tester,
      CompanionScreen(repository: repo, now: () => DateTime(2026, 12, 12, 10)),
    );
    expect(find.text('今日待办 1 项'), findsOneWidget);
    expect(find.textContaining('此前未完'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('首页建议只用当次资料，重叠优先，未授权和无依据不补写', () {
    final now = DateTime(2026, 12, 12, 9);
    final plan = (
      title: '去公园散步',
      at: now.add(const Duration(minutes: 20)),
      end: null,
      source: '待办',
    );
    final AgendaContext scope = (
      weather: (tip: '出门记得带伞', source: 'Open-Meteo · 有雨'),
      memories: ['晚饭后喜欢散步', '无关样例'],
      completed: 0,
      records: 0,
      write: () {},
      dismiss: () async {},
    );
    final hint = suggestNext(now, [plan], scope)!;
    const external = (headline: '外部已关闭', reason: '合成事项', action: '核对变化');
    expect(suggestNext(now, [plan], scope, external: external), hint);
    expect(suggestNext(now, [], scope, external: external), external);
    expect(hint.headline, contains('带伞'));
    expect(hint.reason, contains('晚饭后喜欢散步'));
    expect(hint.reason, isNot(contains('无关样例')));
    final AgendaContext empty = (
      weather: null,
      memories: <String>[],
      completed: 0,
      records: 0,
      write: () {},
      dismiss: () async {},
    );
    expect(suggestNext(now, [plan], empty)!.headline, '去公园散步 · 20 分钟后');
    expect(suggestNext(now, [], empty), isNull);
    expect(
      suggestNext(now, [
        plan,
        (
          title: '通话',
          at: now,
          end: now.add(const Duration(minutes: 30)),
          source: '日历',
        ),
      ], scope)!.headline,
      contains('重叠'),
    );
    expect(
      suggestNext(now.add(const Duration(hours: 1)), [plan], empty)!.action,
      '处理待办',
    );
    expect(
      suggestNext(DateTime(2026, 12, 12, 19), [], (
        weather: null,
        memories: <String>[],
        completed: 1,
        records: 0,
        write: () {},
        dismiss: () async {},
      ))!.action,
      '写今天',
    );
  });

  testWidgets('首页建议可回记忆原文，撤权后返回只保留安排', (tester) async {
    final now = DateTime(2026, 12, 12, 10);
    await insertRecord(
      repo,
      id: 'lesson',
      title: '第一节课',
      body: '我想试试木刻。',
      createdAt: now,
    );
    await CompanionMemoryStore(repo.database).confirm(
      await CompanionMemoryStore.sourceOn(repo.database, 'lesson'),
      '木版画课记得带宣纸',
    );
    await FollowUpStore(repo.agent).save((
      title: '木版画课',
      at: now.add(const Duration(minutes: 25)),
    ), source: '手动填写');
    await open(tester, CompanionScreen(repository: repo, now: () => now));
    expect(find.text('查看记忆原文'), findsNothing);
    await tap(tester, find.textContaining('有一条相关记忆'));
    await tester.ensureVisible(find.text('查看记忆原文'));
    await tester.pumpAndSettle();
    await capture(tester, 'agenda-origin');
    await tap(tester, find.text('查看记忆原文'));
    await waitForLocal(tester, find.byType(RecordDetail));
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      'lesson',
    );
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['lesson'],
    );
    await tester.binding.handlePopRoute();
    await waitForLocal(tester, find.textContaining('25 分钟后'));
    expect(find.textContaining('宣纸'), findsNothing);
    expect(find.text('查看记忆原文'), findsNothing);
    expect(
      (await FollowUpStore(repo.agent).active()).single.task.title,
      '木版画课',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('首页建议显示依据，今天收起不影响待办，次日恢复', (tester) async {
    var now = DateTime(2026, 12, 12, 10);
    final store = FollowUpStore(repo.agent);
    await store.save((
      title: '晨练',
      at: now.add(const Duration(minutes: 25)),
    ), source: '手动填写');
    await open(tester, CompanionScreen(repository: repo, now: () => now));
    await tap(tester, find.textContaining('25 分钟后'));
    expect(find.textContaining('待办 · 手动填写'), findsOneWidget);
    await capture(tester, 'suggestion');
    await tap(tester, find.byTooltip('今天收起建议'));
    await tester.pumpWidget(const SizedBox());
    await open(tester, CompanionScreen(repository: repo, now: () => now));
    expect(find.byTooltip('今天收起建议'), findsNothing);
    expect((await store.active()).single.task.title, '晨练');
    now = now.add(const Duration(days: 1));
    await tester.pump(const Duration(minutes: 1));
    for (
      var i = 0;
      i < 40 && find.byTooltip('今天收起建议').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(find.textContaining('完成或改期'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('GitHub 只读配置限制范围，令牌只进设备，取消转待办不写入', (tester) async {
    const channel = MethodChannel('app.yanzhen.tianlai/connector_credentials');
    final messenger = tester.binding.defaultBinaryMessenger;
    final secrets = <String, Object?>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      final id = call.arguments['connectorId'];
      if (call.method == 'write') secrets[id] = call.arguments['secrets'];
      if (call.method == 'delete') secrets.remove(id);
      return call.method == 'read' ? secrets[id] : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await open(tester, MyScreen(repository: repo));
    await tap(tester, find.text('连接应用'));
    await tap(tester, find.text('其他应用'));
    await capture(tester, 'connectors');
    await tap(tester, find.text('添加 GitHub Issues'));
    await capture(tester, 'github-scope');
    await tester.enterText(find.byType(TextField).first, 'team/..');
    await tap(tester, find.text('保存只读授权'));
    expect(secrets, isEmpty);
    await tester.enterText(find.byType(TextField).first, 'team/demo');
    final sample = 'github_pat_${'fixture_' * 4}';
    await tester.enterText(find.byType(TextField).last, sample);
    await tap(tester, find.text('保存只读授权'));
    final account = (await repo.agent.connectorAccounts()).single;
    expect(account.kind, ConnectorKind.githubIssues);
    expect(secrets[account.id], {'accessToken': sample});
    expect(
      (await repo.database.query('agent_connectors')).toString(),
      isNot(contains(sample)),
    );
    expect(find.text('查看开放事项'), findsOneWidget);
    await capture(tester, 'github');
    final store = FollowUpStore(repo.agent);
    Future<void> review() async {
      unawaited(
        reviewExternalTask(
          tester.element(find.text('查看开放事项')),
          store,
          account,
          ConnectorItem(
            connectorId: account.id,
            kind: account.kind,
            externalId: '8',
            title: '#8 调整日程',
            excerpt: '',
            sourceUrl: Uri.https('github.com', '/team/demo/issues/8'),
            fetchedAt: DateTime.now(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await review();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(await store.active(), isEmpty);
    await review();
    await tap(tester, find.text('确认保存'));
    final item = (await store.active()).single;
    expect(item.source, 'GitHub');
    expect(item.task.title, '#8 调整日程');
    await review();
    expect(find.textContaining('已有待办'), findsOneWidget);
    expect(find.text('GitHub · team/demo #8'), findsOneWidget);
    await capture(tester, 'linked-issue');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await store.finish(item, done: true);
    await review();
    await tap(tester, find.text('返回'));
    expect(await store.active(), isEmpty);
    await review();
    await tap(tester, find.text('重新创建'));
    await tap(tester, find.text('确认保存'));
    expect((await store.active()).single.task.id, isNot(item.task.id));
    await tap(tester, find.text('撤销授权'));
    await tap(tester, find.text('确认撤销'));
    expect(secrets, isEmpty);
    expect(find.text('查看开放事项'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await open(tester, FollowUpScreen(store: store, draft: ''));
    await tap(tester, find.byTooltip('管理待办'));
    await tap(tester, find.text('查看出处与修改'));
    expect(find.textContaining('来源已失效'), findsOneWidget);
    expect(find.text('查看原项'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('分享文字冷启动核对、热投递保留草稿与手动建待办', (tester) async {
    const channel = MethodChannel('app.yanzhen.tianlai/share');
    final messenger = tester.binding.defaultBinaryMessenger;
    final pending = <Map<String, Object>>[];
    void add(String id, String text) => pending.add({
      'id': id,
      'text': text,
      'reviewText': true,
      'action': 'android.intent.action.SEND',
      'mimeType': 'text/plain',
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'takePending') return [...pending];
      if (call.method == 'ack') {
        pending.removeWhere((e) => e['id'] == call.arguments['id']);
        return true;
      }
      throw StateError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> deliver(String id, String text) async {
      add(id, text);
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('shareReceived'),
        ),
        (_) {},
      );
      await tester.pump();
      await tester.pumpAndSettle();
    }

    add('cold', '下周二开会，带设计稿');
    await open(
      tester,
      TianlaiHome(
        routes: ReminderRoutes(),
        repository: repo,
        storageDirectory: Directory.systemTemp,
        initializePlayback: () async {},
      ),
    );
    expect(find.text('系统分享'), findsOneWidget);
    await capture(tester, 'share-review');
    await tester.tap(find.text('追加到对话草稿'));
    // The share route can close before the home database read has finished.
    await waitForLocal(tester, find.text('每日简报'));
    expect(find.text('【系统分享摘录】下周二开会，带设计稿'), findsOneWidget);
    expect(await repo.readDraft('share:cold'), isNull);
    await tester.tap(find.byTooltip('继续对话'));
    await waitForLocal(
      tester,
      find.descendant(
        of: find.byType(AgentWorkbenchScreen),
        matching: find.byType(TextField),
      ),
    );
    await deliver('hot', '出发前带好车票');
    await tap(tester, find.text('追加到对话草稿'));
    expect(find.text('【系统分享摘录】下周二开会，带设计稿\n【系统分享摘录】出发前带好车票'), findsOneWidget);
    await deliver('hot', '出发前带好车票');
    expect(find.text('系统分享'), findsNothing);
    await deliver('sensitive', '验 证 码 12-34-56');
    expect(find.textContaining('请删除敏感内容'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, '追加到对话草稿'),
          )
          .onPressed,
      isNull,
    );
    await tap(tester, find.text('取消'));
    await deliver('task', '2027-01-20 14:00 讨论会，补充信息');
    await tap(tester, find.text('核对并建待办'));
    // Review checks for an existing task on disk before opening the editor.
    final title = find.byKey(const Key('follow-up-title'));
    await waitForLocal(tester, title);
    await tester.enterText(title, '参加讨论会');
    await tap(tester, find.text('确认保存'));
    final task = (await FollowUpStore(repo.agent).active()).single;
    expect(task.source, '系统分享');
    expect(task.task.inputJson, isNot(contains('补充信息')));
    expect(await repo.readDraft('share:task'), isNull);
    expect(await repo.agent.messages(task.task.threadId!), isEmpty);
    await deliver('note', '手札节选 原文');
    await tester.enterText(find.byType(TextField).last, '手札节选');
    await tap(tester, find.text('保存为手札草稿'));
    expect((await repo.readDraft('share:note'))?.body, '手札节选');
    expect(pending, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('双倍字号分享可截取，空白和长文不能直接交付', (tester) async {
    await open(
      tester,
      SharedTextReview('文本' * 300, onAppend: (_) => false),
      scale: 2,
      width: 340,
    );
    expect(find.textContaining('请截取'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  ');
    await tester.pumpAndSettle();
    expect(find.textContaining('请保留要使用的文字'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '下午四点开会');
    await tester.pumpAndSettle();
    await capture(tester, 'share-large');
    await tap(tester, find.text('追加到对话草稿'));
    expect(find.textContaining('请稍后再试'), findsOneWidget);
  });

  test('文本只接受非空 UTF-8，去 BOM 并拒绝二进制与超限输入', () {
    expect(decodeDocument([239, 187, 191, ...utf8.encode('原文')]), '原文');
    for (final data in [
      [255],
      [0, 1],
      [32],
      Uint8List(65537),
    ]) {
      expect(() => decodeDocument(data), throwsFormatException);
    }
  });

  testWidgets('文件摘录需核对，取消和无权读取不写入，确认只带选段进草稿', (tester) async {
    var tries = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      if (call.method == 'status') return {'sms': false, 'notices': false};
      if (call.method != 'pickText') throw StateError(call.method);
      tries++;
      if (tries == 1) return null;
      if (tries == 2) throw PlatformException(code: 'denied');
      return utf8.encode('会议纪要\n整理照片\n仅在原文');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await open(tester, AgentWorkbenchScreen(runtime: repo.agent));
    await tap(tester, find.byTooltip('引用手机资料'));
    await tap(tester, find.text('文件'));
    expect(find.text('摘录文字'), findsNothing);
    await tap(tester, find.text('文件'));
    expect(find.textContaining('权限受限'), findsOneWidget);
    await tap(tester, find.text('文件'));
    await tap(tester, find.text('核对全文'));
    await tap(tester, find.text('取消'));
    await tap(tester, find.text('文件'));
    await tester.enterText(find.byType(TextField).first, '整理照片');
    await tap(tester, find.byTooltip('查找下一处'));
    await capture(tester, 'excerpt');
    await tap(tester, find.text('核对选段'));
    expect(find.textContaining('仅在原文'), findsNothing);
    await tap(tester, find.text('放入草稿'));
    expect(find.text('【文件摘录】整理照片'), findsOneWidget);
    await tap(tester, find.byTooltip('每日简报与待办'));
    await tap(tester, find.text('用当前草稿建待办'));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '选出三张照片');
    await tap(tester, find.text('确认保存'));
    final item = (await FollowUpStore(repo.agent).active()).single;
    expect(item.source, '文件');
    expect(item.task.inputJson, isNot(contains('整理照片')));
    expect(await repo.agent.messages(item.task.threadId!), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('大字号长文需先裁剪，切到后台丢弃预览', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      phoneChannel,
      (call) async => call.method == 'pickText'
          ? utf8.encode('样例' * 300 + '末尾')
          : <String, bool>{},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await open(tester, const PhoneSourcesScreen.picker(), width: 340, scale: 2);
    await tap(tester, find.text('文件'));
    expect(find.text('请先选段'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '末尾');
    await tap(tester, find.byTooltip('查找下一处'));
    final editor = tester.state<EditableTextState>(
      find.byType(EditableText).last,
    );
    final render = editor.renderEditable;
    final end = render.getLocalRectForCaret(
      editor.widget.controller.selection.extent,
    );
    expect(end.bottom, lessThanOrEqualTo(render.size.height + 1));
    expect(find.text('核对选段'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('摘录文字'), findsNothing);
  });

  test('天气响应拒绝过期、未知天气和无效数据', () {
    final now = DateTime(2026, 12, 12, 10, 5);
    String body(int code) => jsonEncode({
      'current': {
        'time': now.millisecondsSinceEpoch ~/ 1000,
        'temperature_2m': 12.1,
        'weather_code': code,
      },
    });
    expect(LocalWeather.parse(body(61), now).tip, contains('伞'));
    expect(() => LocalWeather.parse(body(100), now), throwsFormatException);
    expect(
      () => LocalWeather.parse(body(3), now.add(const Duration(hours: 2))),
      throwsFormatException,
    );
    expect(() => LocalWeather.parse('{}', now), throwsFormatException);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('定位和查天气分别确认，拒绝、取消、撤权不会查询 $scale', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      var allowed = false;
      var fixes = 0;
      var sent = 0;
      final lateReply = Completer<LocalWeather>();
      LocalWeather? shown;
      messenger.setMockMethodCallHandler(phoneChannel, (call) async {
        if (call.method == 'allowApproximate' ||
            call.method == 'locationGranted') {
          return allowed;
        }
        if (call.method == 'cancelLocation') return null;
        if (call.method != 'approximateLocation') throw StateError(call.method);
        fixes++;
        return {
          'lat10': 312,
          'lon10': 1215,
          'km': 3,
          'time': DateTime.now().millisecondsSinceEpoch,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => WeatherScreen(
                  onWeather: (value) => shown = value,
                  fetch: (area, client) async {
                    sent++;
                    expect(area.lat10, 312);
                    if (sent == 1) throw const SocketException('offline');
                    if (sent == 2) return lateReply.future;
                    return LocalWeather(DateTime.now(), 12, '有雨', '出门记得带伞');
                  },
                ),
              ),
            ),
            child: const Text('查天气'),
          ),
        ),
        scale: scale,
        width: scale == 2 ? 340 : 390,
      );
      Future<void> locate() async {
        await tap(tester, find.text('获取一次大致位置'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
      }

      await tap(tester, find.text('查天气'));
      expect(fixes, 0);
      await locate();
      expect(find.textContaining('未获得位置权限'), findsOneWidget);
      allowed = true;
      await locate();
      expect(fixes, 1);
      await capture(tester, 'weather-$scale');
      await tap(tester, find.text('取消'));
      await tap(tester, find.text('查天气'));
      await locate();
      allowed = false;
      await tap(tester, find.text('发送坐标并查天气'));
      expect(sent, 0);
      expect(find.textContaining('纬度'), findsNothing);
      allowed = true;
      await locate();
      await tap(tester, find.text('发送坐标并查天气'));
      expect(find.textContaining('检查网络'), findsOneWidget);
      await tap(tester, find.text('发送坐标并查天气'));
      await tester.tap(find.text('取消'));
      await tester.pump();
      lateReply.complete(LocalWeather(DateTime.now(), 20, '晴', ''));
      await tester.pumpAndSettle();
      expect(shown, isNull);
      await tap(tester, find.text('查天气'));
      await locate();
      await tap(tester, find.text('发送坐标并查天气'));
      expect(shown?.degrees, 12);
      expect(find.textContaining('Open-Meteo'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(shown, isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('本机查找同名待办、记忆回源与筛选 $scale', (tester) async {
      final store = FollowUpStore(repo.agent);
      final now = DateTime(2026, 12, 12, 9);
      await insertRecord(
        repo,
        id: 'lake',
        title: '湖边的冬日清晨',
        body: '风很轻，芦苇在岸边摇动。',
        createdAt: now,
      );
      final memory = CompanionMemoryStore(repo.database);
      await memory.confirm(
        await CompanionMemoryStore.sourceOn(repo.database, 'lake'),
        '喜欢清晨沿湖边散步',
      );
      for (final source in ['文件', '手动填写']) {
        await store.save((
          title: '整理湖边照片',
          at: source == '文件' ? now : null,
        ), source: source);
      }
      await open(
        tester,
        CompanionScreen(repository: repo, now: () => now),
        scale: scale,
        width: scale == 2 ? 340 : 390,
      );
      await tap(tester, find.byTooltip('本机查找'));
      final search = find.byKey(const Key('companion-search'));
      await tester.enterText(search, '清晨');
      await tester.enterText(search, '湖边');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await waitForLocal(tester, find.text('喜欢清晨沿湖边散步'));
      await capture(tester, 'search-$scale');
      await tap(tester, find.text('喜欢清晨沿湖边散步'));
      await waitForLocal(tester, find.textContaining('芦苇'));
      await tester.pageBack();
      await waitForLocal(tester, find.text('记忆结果'));
      await tap(tester, find.text('待办').first);
      await waitForLocal(tester, find.text('待办结果'));
      expect(find.text('整理湖边照片'), findsNWidgets(2));
      final item = (await store.active()).last;
      await tap(tester, find.byKey(ValueKey('follow-up:${item.task.id}')));
      await waitForLocal(tester, find.text('修改待办'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(await store.active(), hasLength(2));
      await memory.stop((await memory.list()).single);
      repo.notifyChanged();
      await tester.pump();
      await tap(tester, find.text('记忆').first);
      await waitForLocal(tester, find.text('没有找到可用的已确认记忆'));
      expect(find.text('喜欢清晨沿湖边散步'), findsNothing);
      // The home view reloads local data. Give real I/O a turn before settling.
      final clear = find.byKey(const Key('companion-clear-search'));
      await tester.ensureVisible(clear);
      await tester.pump();
      await tester.tap(clear.hitTestable());
      await waitForLocal(tester, find.text('今日晨报'));
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets('空回顾、凌晨恢复与晨报分界 $scale', (tester) async {
      var now = DateTime(2026, 12, 12, 23, 59);
      await open(
        tester,
        CompanionScreen(repository: repo, now: () => now),
        scale: scale,
        width: scale == 2 ? 340 : 390,
      );
      expect(find.textContaining('今日回顾'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime(2026, 12, 13, 0, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await waitForLocal(tester, find.textContaining('昨日回顾'));
      await tap(tester, find.textContaining('昨日回顾'));
      await waitForLocal(tester, find.text('这一天没有新增记录。'));
      expect(find.text('2026年12月12日'), findsOneWidget);
      await tester.pageBack();
      now = DateTime(2026, 12, 13, 5);
      await tester.pump(const Duration(minutes: 1));
      await waitForLocal(tester, find.text('今日晨报'));
      expect(find.text('今日待办 0 项'), findsOneWidget);
      expect(find.textContaining('昨日回顾'), findsNothing);
      now = DateTime(2026, 12, 13, 11);
      await tester.pump(const Duration(minutes: 1));
      await waitForLocal(tester, find.text('中午好。'));
      expect(find.text('今日晨报'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('晨报标出日历截断，今天早些时候到期的任务只计入今天', (tester) async {
    final day = DateTime(2026, 12, 12);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      if (call.method == 'agendaStatus') return true;
      if (call.method == 'agendaToday') {
        return List.generate(
          51,
          (i) => {
            'title': '日程 $i',
            'start': day.millisecondsSinceEpoch,
            'end': day.add(const Duration(days: 1)).millisecondsSinceEpoch,
            'all': true,
          },
        );
      }
      throw StateError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    final store = FollowUpStore(repo.agent);
    await store.save((
      title: '早餐',
      at: DateTime(2026, 12, 12, 8),
    ), source: '手动填写');
    await store.save((
      title: '另一天',
      at: DateTime(2026, 12, 13, 8),
    ), source: '手动填写');
    await open(
      tester,
      CompanionScreen(repository: repo, now: () => DateTime(2026, 12, 12, 9)),
    );
    expect(find.text('日历 50+ 项'), findsOneWidget);
    expect(find.text('今日待办 1 项'), findsOneWidget);
    expect(find.textContaining('此前未完'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('白天保留下一件与到期待办，跨入晚间回顾完成数', (tester) async {
    final today = DateTime.now();
    var now = DateTime(today.year, today.month, today.day, 17);
    final store = FollowUpStore(repo.agent);
    await store.save((title: '已处理的事情', at: null), source: '手动填写');
    await store.finish((await store.active()).single, done: true);
    await insertRecord(repo, id: 'walk', title: '在公园听见了鸟鸣', createdAt: now);
    for (final (hour, title) in [
      (16, '取回照片'),
      (18, '买水果'),
      (19, '晚饭'),
      (20, '散步'),
    ]) {
      await store.save((
        title: title,
        at: DateTime(today.year, today.month, today.day, hour),
      ), source: '文件');
    }
    await LifeStore.of(repo).saveSteps(now, 5628);
    await open(tester, CompanionScreen(repository: repo, now: () => now));
    expect(find.text('接下来'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('取回照片')).dy,
      greaterThan(tester.getTopLeft(find.text('买水果')).dy),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await capture(tester, 'day');
    now = now.add(const Duration(hours: 1, minutes: 10));
    await tester.pump(const Duration(minutes: 1));
    for (var i = 0; i < 40 && find.text('晚上好。').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(find.textContaining('完成 1 项'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('5628 步')).dy,
      lessThan(tester.getTopLeft(find.text('每日简报')).dy),
    );
    await tester.pumpAndSettle();
    await capture(tester, 'evening');
    await tap(tester, find.textContaining('完成 1 项'));
    await waitForLocal(tester, find.text('已处理的事情'));
    expect(find.text('在公园听见了鸟鸣'), findsOneWidget);
    await capture(tester, 'review');
    await tap(tester, find.text('买水果'));
    await waitForLocal(tester, find.text('修改待办'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(await store.active(), hasLength(4));
    await tester.pumpWidget(const SizedBox());
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('陪伴首页展示真实顺序，日历关闭后不留标题 $scale', (tester) async {
      final now = DateTime(2026, 12, 12, 10);
      final store = FollowUpStore(repo.agent);
      await store.save((
        title: '归还图书',
        at: DateTime(2026, 12, 11, 17),
      ), source: '手动填写');
      await store.save((
        title: '取回洗好的照片',
        at: DateTime(2026, 12, 12, 16),
      ), source: '短信');
      await store.save((
        title: '和家人一起散步',
        at: DateTime(2026, 12, 12, 19, 30),
      ), source: '手动填写');
      for (final (i, value) in [
        3200,
        6300,
        5100,
        8200,
        4800,
        7500,
        4218,
      ].indexed) {
        await LifeStore.of(repo).saveSteps(DateTime(2026, 12, 6 + i), value);
      }
      var on = true;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(phoneChannel, (call) async {
        if (call.method == 'agendaStatus') return on;
        if (call.method == 'agendaOff') {
          on = false;
          return null;
        }
        if (call.method == 'agendaToday' && on) {
          return [
            {
              'title': '设计讨论会',
              'start': DateTime(2026, 12, 12, 11).millisecondsSinceEpoch,
              'end': DateTime(2026, 12, 12, 12).millisecondsSinceEpoch,
              'all': false,
            },
          ];
        }
        throw StateError(call.method);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
      await open(
        tester,
        CompanionScreen(repository: repo, now: () => now),
        scale: scale,
        width: scale == 2 ? 340 : 390,
      );
      expect(find.text('设计讨论会'), findsOneWidget);
      expect(find.text('今日待办 2 项'), findsOneWidget);
      expect(find.text('此前未完 1 项'), findsOneWidget);
      expect(find.text('日历 1 项'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('设计讨论会')).dy,
        lessThan(tester.getTopLeft(find.text('取回洗好的照片')).dy),
      );
      expect(find.text('4218 步'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'home-$scale');
      await tap(tester, find.text('每日简报'));
      await capture(tester, 'brief-$scale');
      await tester.scrollUntilVisible(
        find.text('显示今日日历'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('显示今日日历'));
      expect(on, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('设计讨论会'), findsNothing);
      expect(find.text('日历 1 项'), findsNothing);
      expect(find.text('取回洗好的照片'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('冲突覆盖今天较晚的重叠、相同时间和正在进行的日历，结束边界与跨日不算', () {
    final now = DateTime(2026, 12, 12, 10);
    PlanMoment plan(int start, [int? end]) => (
      title: '同名',
      source: end == null ? '待办' : '日历',
      at: now.add(Duration(hours: start)),
      end: end == null ? null : now.add(Duration(hours: end)),
    );
    expect(firstConflict(now, [plan(1), plan(2, 4), plan(3)]), (
      first: 1,
      second: 2,
    ));
    expect(firstConflict(now, [plan(1), plan(1)]), isNotNull);
    expect(firstConflict(now, [plan(-2, 1), plan(-1, 2)]), isNotNull);
    expect(
      firstConflict(now, [plan(1, 2), plan(2), plan(14), plan(14)]),
      isNull,
    );
    expect(firstConflict(now, [plan(-1), plan(-1)]), isNull);
  });

  for (final scale in [1.0, 1.65]) {
    testWidgets('简报冲突可直接修改，返回不写入，失去日历权限后清除冲突 $scale', (tester) async {
      final now = DateTime(2026, 12, 12, 10);
      final store = FollowUpStore(repo.agent);
      await store.save(
        (title: '去取修好的相机', at: DateTime(2026, 12, 12, 11, 30)),
        source: '手动填写',
        remind: true,
      );
      await store.save(
        (title: '给家人回电话', at: DateTime(2026, 12, 12, 22, 30)),
        source: '手动填写',
        remind: true,
      );
      var calendar = true;
      var access = true;
      var settings = 0;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
        if (call.method == 'taskAccess') return access;
        if (call.method == 'settings') {
          settings++;
          return null;
        }
        throw StateError(call.method);
      });
      messenger.setMockMethodCallHandler(phoneChannel, (call) async {
        if (call.method == 'agendaStatus') return calendar;
        if (call.method == 'agendaToday' && calendar) {
          return [
            {
              'title': '周末读书会',
              'start': DateTime(2026, 12, 12, 11).millisecondsSinceEpoch,
              'end': DateTime(2026, 12, 12, 12).millisecondsSinceEpoch,
              'all': false,
            },
          ];
        }
        throw StateError(call.method);
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(phoneChannel, null);
        messenger.setMockMethodCallHandler(ReviewReminders.channel, null);
      });
      await open(
        tester,
        FollowUpScreen(store: store, draft: '', now: () => now),
        scale: scale,
        width: scale == 1 ? 390 : 350,
      );
      expect(find.text('时间有重叠'), findsOneWidget);
      expect(find.text('去取修好的相机'), findsOneWidget);
      expect(find.text('周末读书会'), findsOneWidget);
      expect(find.textContaining('静默顺延至12月13日 09:00'), findsOneWidget);
      await capture(tester, scale == 1 ? 'clash' : 'clash-large');
      await tap(tester, find.text('调整待办'));
      expect(find.text('修改待办'), findsOneWidget);
      expect(find.text('去取修好的相机'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect((await store.active()).first.at, DateTime(2026, 12, 12, 11, 30));
      calendar = false;
      access = false;
      Future<void> resume() async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
      }

      await resume();
      expect(find.text('时间有重叠'), findsNothing);
      expect(find.text('周末读书会'), findsNothing);
      expect(find.textContaining('已设提醒'), findsNothing);
      expect(find.textContaining('通知已关闭'), findsNWidgets(2));
      await capture(tester, scale == 1 ? 'permissions' : 'permissions-large');
      await tap(tester, find.text('检查通知设置'));
      expect(settings, 1);
      access = true;
      await resume();
      expect(find.text('检查通知设置'), findsNothing);
      expect(find.textContaining('已设提醒'), findsOneWidget);
      expect((await store.active()).every((t) => t.remind), true);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('待办提醒需确认，拒绝不启用，关闭时不重复申请', (tester) async {
    final store = FollowUpStore(repo.agent);
    final now = DateTime.now();
    await store.save((
      title: '出发去车站',
      at: DateTime(now.year, now.month, now.day + 2, 12),
    ), source: '手动填写');
    final messenger = tester.binding.defaultBinaryMessenger;
    var attempts = 0;
    messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
      if (call.method == 'taskAccess') return attempts == 2;
      expect(call.method, 'allowTask');
      return ++attempts == 1 ? 'blocked' : 'on';
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(ReviewReminders.channel, null),
    );
    await open(tester, FollowUpScreen(store: store, draft: ''));
    for (final choice in ['返回', '开启提醒', '开启提醒']) {
      await tap(tester, find.byTooltip('管理待办'));
      await tap(tester, find.text('到时提醒'));
      await tap(tester, find.text(choice));
      expect((await store.active()).single.remind, attempts == 2);
    }
    expect(find.textContaining('已设提醒'), findsOneWidget);
    await tap(tester, find.byTooltip('管理待办'));
    await tap(tester, find.text('关闭提醒'));
    expect((await store.active()).single.remind, isFalse);
    expect(attempts, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('手机资料单独申请和撤回，拒绝或预览后失权不返回摘录', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <String>[];
    var granted = true;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      requests.add(call.method);
      return switch (call.method) {
        'status' => {'sms': false, 'notices': granted},
        'allowSms' => false,
        'notices' => [
          {'text': '周五开会', 'time': 1796961600000},
        ],
        _ => throw StateError(call.method),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await open(tester, const PhoneSourcesScreen.picker());
    expect(requests, ['status']);
    await capture(tester, 'phone-sources');
    await tap(tester, find.text('短信'));
    await tap(tester, find.text('暂不允许'));
    expect(requests, ['status']);
    await tap(tester, find.text('短信'));
    await tap(tester, find.text('继续授权'));
    expect(find.textContaining('未获得短信权限'), findsOneWidget);
    await tap(tester, find.text('当前通知'));
    await tester.enterText(find.byType(TextField), '开会');
    await tap(tester, find.byTooltip('本机搜索'));
    await tap(tester, find.textContaining('周五开会'));
    await capture(tester, 'phone-preview');
    granted = false;
    await tap(tester, find.text('放入草稿'));
    expect(find.textContaining('周五开会'), findsNothing);
    expect(find.text('权限已变更，请重新搜索。'), findsOneWidget);
    expect(requests.where((m) => m == 'notices'), hasLength(1));
  });

  testWidgets('已核对记忆在下一轮仍可接着办，点列表中的待办直达对应事项', (tester) async {
    final runtime = repo.agent;
    final store = FollowUpStore(runtime);
    await insertRecord(
      repo,
      id: 'camera',
      title: '收好相机',
      createdAt: DateTime.now(),
    );
    await CompanionMemoryStore(repo.database).confirm(
      await CompanionMemoryStore.sourceOn(repo.database, 'camera'),
      '相机放在蓝色抽屉',
    );
    final thread = await runtime.generalThread();
    await runtime.answerLocally(await runtime.send(thread.id, '还记得相机放在哪里吗？'));
    await runtime.answerLocally(await runtime.send(thread.id, '谢谢'));
    await store.save((title: '整理书架', at: null), source: '手动填写');
    await open(
      tester,
      AgentWorkbenchScreen(runtime: runtime, initialDraft: '给朋友的草稿'),
    );
    await waitForLocal(tester, find.text('记为待办'));
    await tap(tester, find.text('记为待办'));
    await waitForLocal(tester, find.text('来自对话中的记忆'));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '给相机充电');
    await tap(tester, find.text('确认保存'));
    await waitForLocal(tester, find.text('调整待办'));
    await tap(tester, find.text('整理书架'));
    await waitForLocal(tester, find.text('修改待办'));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('follow-up-title')))
          .controller!
          .text,
      '整理书架',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('给朋友的草稿'), findsOneWidget);
    await tap(tester, find.text('完成待办'));
    await tap(tester, find.text('确认完成'));
    await waitForLocal(tester, find.text('已完成 · 给相机充电'));
    expect((await store.active()).single.task.title, '整理书架');
  });

  testWidgets('从草稿建待办，取消不写入，保存后不发送原文，可修改与完成', (tester) async {
    final store = FollowUpStore(repo.agent);
    const input = '【短信摘录】周末去取件，隐私样例';
    await open(
      tester,
      AgentWorkbenchScreen(runtime: repo.agent, initialDraft: input),
    );
    await capture(tester, 'workbench');
    await tap(tester, find.byTooltip('每日简报与待办'));
    await tap(tester, find.text('用当前草稿建待办'));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '周末取件');
    await tester.pumpAndSettle();
    await capture(tester, 'follow-up-editor');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('放弃修改'));
    expect(await store.active(), isEmpty);
    await tap(tester, find.text('用当前草稿建待办'));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '周末取件');
    await tap(tester, find.text('确认保存'));
    final item = (await store.active()).single;
    expect(item.task.inputJson, isNot(contains('隐私样例')));
    expect(item.source, '短信');
    expect(await repo.agent.messages(item.task.threadId!), isEmpty);
    await tap(tester, find.byTooltip('管理待办'));
    await tap(tester, find.text('修改'));
    await tester.enterText(find.byType(TextField).last, '去驿站');
    await tap(tester, find.text('确认保存'));
    expect((await store.active()).single.task.title, '去驿站');
    await tap(tester, find.byTooltip('管理待办'));
    await tap(tester, find.text('完成'));
    await tap(tester, find.text('确认完成'));
    expect(await store.active(), isEmpty);
    expect(
      (await repo.agent.task(item.task.id)).status,
      AgentTaskStatus.succeeded,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      input,
    );
  });

  testWidgets('交给日历前核对，取消不调用，打开编辑器不等同于已保存', (tester) async {
    final store = FollowUpStore(repo.agent);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final at = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 15);
    await store.save((title: '带设计稿参加讨论会', at: at), source: '短信');
    await store.save((title: '去驿站取包裹', at: null), source: '当前通知');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      if (call.method == 'agendaStatus') return false;
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    await open(tester, FollowUpScreen(store: store, draft: ''));
    await capture(tester, 'follow-ups');
    await tap(tester, find.byTooltip('管理待办').first);
    await tap(tester, find.text('交给日历'));
    await capture(tester, 'calendar-confirm');
    await tap(tester, find.text('返回'));
    expect(calls, isEmpty);
    await tap(tester, find.byTooltip('管理待办').first);
    await tap(tester, find.text('交给日历'));
    await tap(tester, find.text('打开日历'));
    expect(calls.single.method, 'calendarDraft');
    expect(calls.single.arguments, {
      'title': '带设计稿参加讨论会',
      'start': at.millisecondsSinceEpoch,
    });
    expect(await store.active(), hasLength(2));
    await tap(tester, find.byTooltip('管理待办').last);
    await tap(tester, find.text('取消待办'));
    await tap(tester, find.text('确认取消'));
    expect((await store.active()).single.task.title, '带设计稿参加讨论会');
    expect(calls, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  for (final choice in ['保留旧的', '用新的替换', '编辑合并']) {
    testWidgets('未检测的提议先展示差异，再按「$choice」落盘', (tester) async {
      await insertRecord(repo, id: 'source', createdAt: DateTime(2026));
      final old = await repo.agent.proposeMemory(
        sourceId: 'source',
        text: '我喜欢咖啡',
      );
      await repo.agent.confirmMemory(old);
      final proposal = await repo.agent.proposeMemory(
        sourceId: 'source',
        text: '我不喜欢咖啡',
        type: 'preference',
      );
      await open(tester, MemoryScreen(repository: repo));
      await tap(tester, find.byTooltip('确认记住'));
      expect(find.text('原有记忆'), findsOneWidget);
      expect(find.text('新提议'), findsOneWidget);
      expect(find.textContaining('偏好 ·'), findsOneWidget);
      expect(
        (await repo.agent.memoryProposals(
          status: AgentMemoryProposalStatus.pending,
        )).single.id,
        proposal,
      );
      if (choice == '编辑合并') await capture(tester, 'memory-conflict');
      await tap(tester, find.text(choice));
      if (choice == '编辑合并') {
        await tester.enterText(find.byType(TextFormField), '只在周末喝咖啡');
        await tap(tester, find.text('保存合并'));
      }
      expect(await repo.memoryGovernance.openConflicts(), isEmpty);
      final memory = (await CompanionMemoryStore(
        repo.database,
      ).list(forModel: true)).single;
      expect(memory.text, switch (choice) {
        '保留旧的' => '我喜欢咖啡',
        '用新的替换' => '我不喜欢咖啡',
        _ => '只在周末喝咖啡',
      });
    });
  }

  for (final scale in [1.0, 2.0]) {
    final width = scale == 1 ? 368.0 : 340.0;
    testWidgets('第七批 静默跨夜提示、取消和关闭 $scale', (tester) async {
      await open(
        tester,
        MemoryScreen(repository: repo),
        width: width,
        scale: scale,
      );
      await waitForLocal(tester, find.text('定时回顾'));
      await capture(tester, 'origins-empty-$scale');
      await tap(tester, find.text('定时回顾'));
      await waitForLocal(tester, find.text('新建回顾计划'));
      await tap(tester, find.text('新建回顾计划'));
      final top = tester.getTopLeft(find.text('每周')).dy;
      // 直接点可见选项。ensureVisible 会把整张表单向上滚到控件顶端。
      await tester.tap(find.text('每周').hitTestable());
      await tester.pumpAndSettle();
      final days = [
        for (int i = 1; i <= 7; i++)
          tester.getRect(find.byKey(Key('weekday-$i'))),
      ];
      expect(days.every((r) => r.width >= 48 && r.height >= 48), isTrue);
      expect(days.last.top, days[scale == 1 ? 0 : 4].top);
      expect(tester.getTopLeft(find.text('每周')).dy, closeTo(top, 1));
      await tap(tester, find.byKey(const Key('weekday-6')));
      await tap(tester, find.text('静默时段'));
      await tap(tester, find.text('关闭静默'));
      expect(find.text('已关闭'), findsOneWidget);
      await tap(tester, find.text('取消'));
      expect(await repo.scheduler.listSchedules(), isEmpty);
      await tap(tester, find.text('新建回顾计划'));
      await tap(tester, find.byTooltip('键盘输入'));
      await tester.enterText(find.byKey(const Key('input-hour')), '24');
      await tester.enterText(find.byKey(const Key('input-minute')), '60');
      await tap(tester, find.text('完成'));
      expect(find.text('0–23'), findsOneWidget);
      expect(find.text('0–59'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('input-hour')), '18');
      await tester.enterText(find.byKey(const Key('input-minute')), '15');
      await tap(tester, find.text('完成'));
      expect(tester.takeException(), isNull);
      final hours = find.byKey(const Key('review-24'));
      await tester.ensureVisible(hours);
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.drag(hours, const Offset(0, -62));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('顺延到次日09:00'), findsOneWidget);
      await capture(tester, 'night-$scale');
      await tap(tester, find.text('创建计划'));
      await waitForLocal(tester, find.text('每日生活回顾'));
      final saved = (await repo.scheduler.listSchedules()).single;
      expect(saved.hour, 22);
      expect(saved.minute, 15);
      expect(saved.quietStartHour, 22);
      await tap(tester, find.text('删除计划'));
      await tap(tester, find.text('取消'));
      expect(await repo.scheduler.listSchedules(), hasLength(1));
      await tap(tester, find.text('关闭'));
      expect(find.text('定时回顾').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('第七批 空生活页进入手札，空记忆从原文确认 $scale', (tester) async {
      await open(
        tester,
        LifeScreen(repository: repo, sources: LifeSources.notConnected),
        width: width,
        scale: scale,
      );
      await waitForLocal(tester, find.text('当天还没有记录'));
      await capture(tester, 'empty-life-$scale');
      await tap(tester, find.text('记身体指标'));
      await waitForLocal(tester, find.byKey(const Key('wheel-weight')));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      await waitForLocal(tester, find.text('写手札'));
      await tap(tester, find.text('写手札'));
      await waitForLocal(tester, find.byKey(const Key('record-body')));
      await tap(tester, find.byTooltip('返回并保留草稿'));
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        MemoryScreen(repository: repo),
        width: width,
        scale: scale,
      );
      await waitForLocal(tester, find.text('选择一份来源记录'));
      await tap(tester, find.text('选择一份来源记录'));
      await waitForLocal(tester, find.text('还没有可选的记录'));
      await tap(tester, find.text('写手札').last);
      final body = find.byKey(const Key('record-body'));
      await waitForLocal(tester, body);
      await tester.enterText(body, '傍晚走了二十分钟。');
      await tester.pumpAndSettle();
      await tap(tester, find.text('保存'));
      await waitForLocal(tester, find.text('确认记忆'));
      expect(await CompanionMemoryStore(repo.database).list(), isEmpty);
      await tester.enterText(find.byType(TextFormField).last, '喜欢晚饭后散步');
      await tester.pumpAndSettle();
      await capture(tester, 'confirm-memory-$scale');
      await tap(tester, find.text('确认使用'));
      await waitForLocal(tester, find.text('喜欢晚饭后散步'));
      expect(
        (await CompanionMemoryStore(repo.database).list()).single.text,
        '喜欢晚饭后散步',
      );
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('第九批 简报收放、整行编辑、返回后保留分组 $scale', (tester) async {
      final now = DateTime(2026, 12, 13, 14, 35);
      final store = FollowUpStore(repo.agent);
      for (final (hour, title) in [
        (9, '把书还到图书馆'),
        (15, '去花市取一束洋桔梗'),
        (17, '给家里打电话'),
        (20, '整理周末拍的照片'),
      ]) {
        await store.save((
          title: title,
          at: DateTime(2026, 12, 13, hour),
        ), source: '手动填写');
      }
      await store.save((title: '选一张照片做明信片', at: null), source: '手动填写');
      await open(
        tester,
        FollowUpScreen(store: store, draft: '', now: () => now),
        asDetail: true,
        width: scale == 1 ? 390 : 340,
        scale: scale,
      );
      tianlaiReduceMotionOverride.value = scale > 1;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
      await tester.pumpAndSettle();
      await waitForLocal(tester, find.text('把书还到图书馆'));
      await capture(tester, 'details-brief-$scale');
      final group = find.byKey(const Key('brief-section-今天'));
      await tap(tester, group);
      expect(find.text('给家里打电话'), findsNothing);
      await tap(tester, find.text('把书还到图书馆'));
      expect(find.text('修改待办'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('给家里打电话'), findsNothing);
      await tap(tester, group);
      expect(find.text('给家里打电话'), findsOneWidget);
      expect(await store.active(), hasLength(5));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('第九批 30 天刻度、补录日期和读屏值 $scale', (tester) async {
      final end = lifeDay(DateTime.now());
      DateTime ago(int i) => lifeHistoryDay(end, i);
      final store = LifeStore.of(repo);
      for (int i = 0; i < 30; i++) {
        if (i == 8 || i == 17) continue;
        await store.saveSteps(
          ago(i),
          i == 9
              ? 0
              : i == 0
              ? 4100
              : 2800 + (i * i * 37 + i * 1357) % 7050,
        );
      }
      await open(
        tester,
        LifeMetricHistoryScreen(
          store: store,
          day: end,
          metric: LifeHealthMetric.steps,
        ),
        asDetail: true,
        width: scale == 1 ? 390 : 340,
        scale: scale,
      );
      await waitForLocal(tester, find.text('已记录 28/30 天'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'details-trend-$scale');
      final graph = find.byKey(const Key('trend-scale'));
      final bounds = tester.getRect(graph);
      final drag = await tester.startGesture(
        bounds.centerRight - const Offset(10, 0),
      );
      await drag.moveTo(
        Offset(
          bounds.left + 4 + (bounds.width - 8) * 20.5 / 30,
          bounds.center.dy,
        ),
      );
      await drag.up();
      await tester.pumpAndSettle();
      String read() => tester
          .widget<Text>(find.byKey(const Key('trend-focus-value')))
          .textSpan!
          .toPlainText();
      expect(read(), '0 步');
      expect(tester.getSemantics(graph).increasedValue, contains('未记录'));
      await tester.tap(find.byTooltip('后一天'));
      await tester.pumpAndSettle();
      expect(read(), '未记录');
      expect(tester.getSemantics(graph).decreasedValue, contains('0 步'));
      await tester.tap(find.text('录入步数'));
      await tester.pumpAndSettle();
      expect(find.text(lifeDayLabel(ago(8))), findsWidgets);
      await tester.enterText(find.byKey(const Key('life-steps-input')), '8316');
      await tap(tester, find.text('保存'));
      await waitForLocal(tester, find.text('已记录 29/30 天'));
      expect(read(), '8,316 步');
      expect((await store.day(ago(8)))!.steps!.value, 8316);
      expect((await store.day(end))!.steps!.value, 4100);
      final entry = find.byKey(ValueKey('trend-day-${lifeDayKey(end)}'));
      await tester.scrollUntilVisible(
        entry,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, entry);
      expect(read(), '4,100 步');
      expect(
        find.byKey(const Key('trend-focus-day')).hitTestable(),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('第九批 记忆管理筛选、停止、恢复和撤权 $scale', (tester) async {
      final store = CompanionMemoryStore(repo.database);
      for (final (id, title, body, note) in [
        ('music', '雨停之前', '窗外还在下小雨，我换了一张钢琴唱片。', '我喜欢在雨天听钢琴。'),
        ('plants', '窗边的薄荷', '早晨的阳光照在窗台上，薄荷长出了两片新叶。', '我在朝东的窗台养薄荷。'),
      ]) {
        await insertRecord(
          repo,
          id: id,
          title: title,
          body: body,
          createdAt: DateUtils.addDaysToDate(DateTime.now(), -2),
        );
        await store.confirm(
          await CompanionMemoryStore.sourceOn(repo.database, id),
          note,
        );
      }
      await store.stop(
        (await store.list()).firstWhere((m) => m.source.id == 'music'),
      );
      await startShell(tester, scale);
      await tap(tester, find.text('记忆').last);
      await waitForLocal(tester, find.text('管理已保存的记忆'));
      await tap(tester, find.text('管理已保存的记忆'));
      await waitForLocal(tester, find.text('暂停中 1'));
      tianlaiReduceMotionOverride.value = scale > 1;
      await capture(tester, 'origins-manager-$scale');
      await tap(tester, find.text('停止使用'));
      await waitForLocal(tester, find.text('暂停中 2'));
      await tap(tester, find.text('暂停中 2'));
      await tap(tester, find.text('核对并恢复'));
      await tap(tester, find.text('确认使用'));
      await waitForLocal(tester, find.text('暂停中 1'));
      expect(await store.list(forModel: true), hasLength(2));
      await tap(tester, find.text('全部 3'));
      await repo.database.update(
        'entries',
        {'allow_ai': 0},
        where: 'id = ?',
        whereArgs: ['hike'],
      );
      repo.notifyChanged();
      await waitForLocal(tester, find.text('来源已修订或撤回'));
      expect(find.textContaining('晚饭后沿河'), findsNothing);
      expect(find.text('河边的傍晚'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('我对你的了解'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('第九批 空日程首次触摸弧线右侧即进入简报', (tester) async {
    await open(
      tester,
      CompanionScreen(
        repository: repo,
        now: () => DateTime(2026, 12, 13, 17, 35),
      ),
      width: 360,
    );
    tianlaiReduceMotionOverride.value = false;
    final arc = find.byKey(const Key('agenda-day-arc'));
    final bounds = tester.getRect(arc);
    await tester.tapAt(
      Offset(bounds.left + bounds.width * .65, bounds.center.dy),
    );
    await waitForLocal(tester, find.text('新建待办'));
    await tester.binding.handlePopRoute();
    // 返回后光球持续运动，只等路由退场，不能等待整个应用停帧。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    expect(find.text('新建待办'), findsNothing);
    expect(arc.hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('第八批 日弧预览只移动焦点，松手复位、轻点进简报', (tester) async {
    final now = DateTime(2026, 12, 13, 14, 35);
    final plans = FollowUpStore(repo.agent);
    for (final (hour, title) in [(9, '取回相片'), (15, '给薄荷浇水'), (19, '沿河散步')]) {
      await plans.save((
        title: title,
        at: DateTime(2026, 12, 13, hour),
      ), source: '手动填写');
    }
    await open(tester, CompanionScreen(repository: repo, now: () => now));
    final arc = find.byKey(const Key('agenda-day-arc'));
    final bounds = tester.getRect(arc);
    final drag = await tester.startGesture(bounds.center);
    await drag.moveTo(Offset(bounds.right - 10, bounds.center.dy));
    await tester.pumpAndSettle();
    final preview = find.byKey(const Key('moment-preview'));
    expect(tester.widget<Text>(preview).data, contains('沿河散步'));
    await drag.moveTo(Offset(bounds.left + 10, bounds.center.dy));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(preview).data, contains('取回相片'));
    await drag.up();
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(find.text('14:35'), findsOneWidget);
    await tester.tap(arc);
    await waitForLocal(tester, find.text('新建待办'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(arc, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('第八批 生活联动七天读数、零步与缺测，切换日期后回到今天', (tester) async {
    final today = lifeDay(DateTime.now());
    DateTime ago(int days) => DateUtils.addDaysToDate(today, -days);
    final store = LifeStore.of(repo);
    for (int i = 0; i < 7; i++) {
      if (i == 4) continue;
      if (i != 0) {
        await store.saveSteps(ago(i), [0, 6823, 0, 7235, 0, 5492, 8158][i]);
      }
      await store.saveWeight(
        ago(i),
        [65.4, 65.6, 65.3, 65.8, 65.6, 65.7, 65.9][i],
      );
      await store.saveBloodPressure(
        ago(i),
        systolic: [118, 120, 117, 115, 117, 121, 118][i],
        diastolic: 76 + i,
        pulse: [72, 68, 74, 70, 72, 73, 68][i],
      );
    }
    await store.addDiet(
      eatenAt: today.add(const Duration(hours: 8)),
      name: '番茄鸡蛋面',
      portion: '一碗',
      calories: 380,
    );
    await startShell(tester, 1);
    await capture(tester, 'homes-day');
    await tap(tester, find.text('生活').last);
    await waitForLocal(tester, find.text('记录一餐'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    await tester.pumpAndSettle();
    await capture(tester, 'homes-life');
    final steps = find.byKey(const Key('life-metric-steps'));
    final bounds = tester.getRect(steps);
    final drag = await tester.startGesture(
      bounds.centerRight - const Offset(8, 0),
    );
    Future<void> scrub(int index) async {
      await drag.moveTo(
        Offset(bounds.left + bounds.width * (index + .5) / 7, bounds.center.dy),
      );
      await tester.pumpAndSettle();
    }

    await scrub(4);
    expect(
      find.descendant(of: steps, matching: find.text('0')),
      findsOneWidget,
    );
    expect(find.text('117/78'), findsOneWidget);
    expect(find.text('74'), findsOneWidget);
    expect(find.text('65.3'), findsOneWidget);
    await capture(tester, 'homes-compare');
    await scrub(2);
    expect(find.text('未记录'), findsNWidgets(4));
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('5,276'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('life-date-${lifeDayKey(ago(1))}')));
    await waitForLocal(tester, find.text('6,823'));
    await tester.tap(find.text('回到今天'));
    await waitForLocal(tester, find.text('5,276'));
    await tester.tap(steps);
    await waitForLocal(tester, find.text('步数历史'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('第八批 记忆按原手札聚合，按最后纠正时间排序，撤权隐藏整组', (tester) async {
    final store = CompanionMemoryStore(repo.database);
    final day = DateUtils.addDaysToDate(DateTime.now(), -2);
    await insertRecord(
      repo,
      id: 'garden',
      title: '窗边的小花园',
      body: '今天给薄荷换了盆。窗台朝东，阳光只停留一上午。',
      createdAt: day,
    );
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'garden');
    await store.confirm(source, '我在窗边养了一盆薄荷。');
    await store.confirm(source, '我的窗台朝南。');
    final before = (await store.list()).firstWhere(
      (m) => m.text.contains('朝南'),
    );
    await store.confirm(source, '我的窗台朝东，上午有阳光。', original: before);
    await repo.database.update('companion_memories', {
      'updated_at': DateTime(
        day.year,
        day.month,
        day.day,
        9,
        15,
      ).millisecondsSinceEpoch,
    }, where: 'revision = 1');
    await startShell(tester, 1);
    await tap(tester, find.text('记忆').last);
    await waitForLocal(tester, find.textContaining('3 条记忆 · 来自 2 份手札'));
    expect(find.textContaining('朝南'), findsNothing);
    expect(find.textContaining(' 更新'), findsOneWidget);
    expect(find.text('窗边的小花园'), findsNWidgets(2));
    await tester.tap(find.text('我的窗台朝东，上午有阳光。'));
    await tester.pumpAndSettle();
    await capture(tester, 'origins-homes');
    await tester.tap(find.text('按手札'));
    await tester.pumpAndSettle();
    expect(find.text('窗边的小花园'), findsOneWidget);
    expect(find.textContaining(' · 2 条记忆'), findsOneWidget);
    await capture(tester, 'origins-grouped');
    await tap(tester, find.byKey(const ValueKey('source-group-garden')));
    await waitForLocal(tester, find.byType(RecordDetail));
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      'garden',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['garden'],
    );
    repo.notifyChanged();
    await waitForLocal(tester, find.textContaining('1 条记忆 · 来自 1 份手札'));
    expect(find.text('窗边的小花园'), findsNothing);
    expect(find.textContaining('薄荷'), findsNothing);
    expect(find.textContaining('朝东'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('第七批 空曲库提供文件与目录两种入口', (tester) async {
    final temp = Directory.systemTemp.createTempSync('empty-library-');
    final playback = FakePlayback();
    final music = MusicSession(MusicLibrary(temp), playback);
    addTearDown(() async {
      music.dispose();
      playback.dispose();
      await music.library.pendingWrites.timeout(const Duration(seconds: 5));
      temp.deleteSync(recursive: true);
    });
    await tester.runAsync(music.open);
    await open(
      tester,
      Scaffold(
        body: MusicScreen(
          storageDirectory: temp,
          sessionOpener: (_) async => music,
          onCreateRecord: (_) {},
          recordsBuilder: (_, _) => const SizedBox(),
        ),
      ),
    );
    expect(find.text('导入本地音乐').hitTestable(), findsOneWidget);
    await capture(tester, 'empty-library');
    await tester.tap(find.text('从文件夹导入'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await waitForLocal(tester, find.text('手机本地文件夹'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('还没有本地音乐'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('新建每周只读回顾，调整静默时段、暂停恢复与删除', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var allowed = false;
    List<dynamic>? windows;
    messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
      if (call.method == 'background') {
        windows = jsonDecode(call.arguments as String) as List;
        return null;
      }
      if (call.method == 'enable') return allowed ? 'on' : 'blocked';
      return 'off';
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(ReviewReminders.channel, null),
    );
    await open(tester, MemoryScreen(repository: repo));
    await tap(tester, find.byTooltip('定时回顾计划'));
    await tap(tester, find.text('开启提醒'));
    expect(find.textContaining('通知未获允许'), findsOneWidget);
    await tap(tester, find.text('关闭提醒'));
    allowed = true;
    await tap(tester, find.text('开启提醒'));
    expect(find.textContaining('系统省电'), findsOneWidget);
    await tap(tester, find.text('新建回顾计划'));
    await tap(tester, find.text('每日').last);
    await tap(tester, find.text('每周').last);
    await tap(tester, find.byKey(const Key('weekday-3')));
    await tester.drag(find.byKey(const Key('review-60')), const Offset(0, -62));
    await tester.pumpAndSettle();
    await capture(tester, 'weekly');
    await tap(tester, find.text('创建计划'));
    var plan = (await repo.scheduler.listSchedules()).single;
    expect(plan.cadence, AgentScheduleCadence.weekly);
    expect(plan.weekday, 3);
    expect(plan.minute, 1);
    expect(plan.toolName, 'query_life_metrics');
    expect(find.text('22:00–09:00'), findsOneWidget);
    await tap(tester, find.text('静默时段'));
    await tester.drag(
      find.byKey(const Key('quiet-start')),
      const Offset(0, 62),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('静默 12 小时'), findsOneWidget);
    await capture(tester, 'quiet');
    await tap(tester, find.text('确定'));
    expect(find.text('21:00–09:00'), findsOneWidget);
    await capture(tester, 'schedule');
    for (final enabled in [false, true]) {
      await tap(tester, find.byType(Switch));
      plan = (await repo.scheduler.listSchedules()).single;
      expect(plan.enabled, enabled);
      expect(plan.quietStartHour, 21);
      await ReviewReminders.background([plan]);
      expect(windows, [
        if (enabled)
          {'due': plan.nextRunAt.millisecondsSinceEpoch, 'start': 21, 'end': 9},
      ]);
    }
    await tap(tester, find.text('删除计划'));
    await tap(tester, find.text('删除'));
    expect(await repo.scheduler.listSchedules(), isEmpty);
  });

  testWidgets('飞书注册使用独立凭据通道，暂停恢复、脱敏审计与撤权', (tester) async {
    const channel = MethodChannel('app.yanzhen.tianlai/connector_credentials');
    final secrets = <String, Object?>{};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final id = call.arguments['connectorId'] as String;
      if (call.method == 'write') secrets[id] = call.arguments['secrets'];
      if (call.method == 'delete') secrets.remove(id);
      return call.method == 'read' ? secrets[id] : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await open(tester, MyScreen(repository: repo));
    await tap(tester, find.text('连接应用'));
    await tap(tester, find.text('其他应用'));
    await tap(tester, find.text('连接飞书'));
    const sample = 'fixture-only-access-value';
    for (final (i, value) in [
      'folder1',
      'doc1',
      'chat1',
      '测试工作区',
      'https://example.feishu.cn',
      sample,
    ].indexed) {
      final field = find.byType(TextField).at(i);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    await tap(tester, find.text('保存授权'));
    final account = (await repo.agent.connectorAccounts()).single;
    expect(secrets[account.id], {'userAccessToken': sample});
    expect(
      (await repo.database.query('agent_connectors')).toString(),
      isNot(contains(sample)),
    );
    expect(jsonDecode(account.configJson)['documentIds'], ['doc1']);
    expect(find.text('文件夹 1 · 文档 1 · 会话 1'), findsOneWidget);
    expect(find.text('文档 ID'), findsNothing);
    await tap(tester, find.text('读取范围'));
    expect(find.text('文档 ID'), findsOneWidget);
    await tap(tester, find.text('读取范围'));
    await tap(tester, find.text('允许读取'));
    expect(
      (await repo.connectors.account(account.id))!.status,
      ConnectorStatus.paused,
    );
    await tap(tester, find.text('允许读取'));
    expect((await repo.connectors.requireActive(account.id)).id, account.id);
    await repo.connectors.recordAudit(
      connectorId: account.id,
      action: ConnectorAuditAction.search,
      query: sample,
    );
    await capture(tester, 'connectors');
    await tap(tester, find.text('查看读取记录'));
    expect(find.textContaining('已脱敏'), findsOneWidget);
    await capture(tester, 'read-log');
    expect(find.textContaining(sample), findsNothing);
    Navigator.pop(tester.element(find.textContaining('已脱敏')));
    await tester.pumpAndSettle();
    await tap(tester, find.text('撤销授权'));
    await capture(tester, 'revoke');
    await tap(tester, find.text('取消'));
    expect(secrets, isNotEmpty);
    await tap(tester, find.text('撤销授权'));
    await tap(tester, find.text('确认撤销'));
    expect(secrets, isEmpty);
    expect((await repo.agent.connectorAccounts(activeOnly: true)), isEmpty);
    expect(find.text('已撤销授权并清除本机凭据。'), findsOneWidget);
  });

  testWidgets('连接器工具通过真实消息保存外部出处，空连接器不报错', (tester) async {
    final agent = AgentRuntime(
      repo,
      connectorFactory: (a) => _FixtureConnector(a.id),
    );
    final thread = await agent.generalThread();
    final empty = await agent.toolRegistry.execute(
      name: 'search_connector',
      arguments: {'query': '试读'},
      threadId: thread.id,
      operationId: 'empty',
    );
    expect(jsonDecode(empty.text)['connectors'], isEmpty);
    final account = await repo.connectors.register(
      kind: ConnectorKind.feishu,
      displayName: '隔离工作区',
    );
    final message = await agent.send(thread.id, '查阅测试文档');
    await agent.answer(
      message,
      overrideProvider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (id: 'find', name: 'search_connector', arguments: {'query': '试读'}),
            (
              id: 'read',
              name: 'read_connector_item',
              arguments: {'externalId': 'sample', 'connectorId': account.id},
            ),
          ],
        ),
        (content: '已找到测试来源。', toolCalls: []),
      ]),
    );
    final calls = await repo.database.query('agent_tool_calls');
    final answer = (await agent.messages(thread.id)).last;
    expect(answer.citations, isEmpty);
    final artifacts = jsonDecode(answer.contextJson)['artifacts'] as List;
    expect(calls, hasLength(2));
    expect(artifacts, hasLength(2));
    for (final payload in [
      ...artifacts,
      for (final call in calls) jsonDecode(call['result_json'] as String),
    ]) {
      expect(payload['kind'], 'connector_results');
      for (final row in [payload, payload['items'].single]) {
        expect(row['untrustedExternal'], true);
        expect(row['sourceUrl'], 'https://example.feishu.cn/docx/sample');
        expect(row['connectorName'], account.displayName);
      }
    }
    await open(
      tester,
      Scaffold(body: AgentArtifactCard(artifact: artifacts.first)),
    );
    expect(find.text('外部待核实资料'), findsOneWidget);
    expect(find.text('隔离工作区'), findsOneWidget);
    expect(find.text('https://example.feishu.cn/docx/sample'), findsOneWidget);
  });

  testWidgets('启动及前台恢复各检查到期计划，重复恢复不重复建任务', (tester) async {
    Future<void> due(String title) async {
      final id = await repo.scheduler.createSchedule(
        title: title,
        cadence: AgentScheduleCadence.daily,
        hour: 12,
        minute: 0,
        quietStartHour: 0,
        quietEndHour: 0,
        toolName: 'list_active_memories',
      );
      await repo.database.update(
        'agent_schedules',
        {
          'next_run_at': DateTime.now()
              .subtract(const Duration(minutes: 1))
              .millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    }

    Future<void> waitForTask(String name) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if ((await repo.agent.tasks()).any((task) => task.title == name)) {
          return;
        }
      }
      fail('到期计划未创建任务：$name');
    }

    const share = MethodChannel('app.yanzhen.tianlai/share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(share, (_) async => <Object?>[]);
    addTearDown(() => messenger.setMockMethodCallHandler(share, null));
    await due('启动回顾');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: TianlaiHome(
          repository: repo,
          storageDirectory: Directory.systemTemp,
          initializePlayback: () async {},
        ),
      ),
    );
    await waitForTask('启动回顾');
    await due('前台回顾');
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await waitForTask('前台回顾');
    await due('恢复回顾');
    for (var i = 0; i < 2; i++) {
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await waitForTask('恢复回顾');
    }
    expect(
      (await repo.agent.tasks()).map((t) => t.title),
      unorderedEquals(['启动回顾', '前台回顾', '恢复回顾']),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
