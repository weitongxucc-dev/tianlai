import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:tianlai/agent/agent_memory_governance.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_scheduler.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';
import 'package:tianlai/connectors/connector_registry.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai_music/tianlai_music.dart';

import 'record_music_navigation_test.dart' show writeSilentTrack;

/// 小米 8（Android 10）真机端到端验收（--flavor uitest 隔离包）：
/// 1. 4+1 导航（陪伴/生活/中央音乐/记忆/我的）与三空间无框视觉实拍；
/// 2. 深海全屏播放器羽毛菜单「写一句」→ 无框深海捕捉落盘；
/// 3. Personal Agent S1–S5 真机 SQLite v19 全栈验证与 Artifact 卡片实拍。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  var surfaceConverted = false;

  Future<void> settle(WidgetTester tester, {int frames = 6}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 160));
    }
  }

  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    int timeoutSeconds = 20,
  }) async {
    final deadline = DateTime.now().add(Duration(seconds: timeoutSeconds));
    while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(finder, findsWidgets);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (!surfaceConverted) {
      await binding.convertFlutterSurfaceToImage();
      surfaceConverted = true;
    }
    await settle(tester);
    await binding.takeScreenshot(name);
  }

  testWidgets('v3 三空间 4+1 外壳、深海捕捉与 Personal Agent S1-S5 真机全栈验收', (
    tester,
  ) async {
    final root = await (await getTemporaryDirectory()).createTemp(
      'v3-device-e2e-',
    );
    final support = await getApplicationSupportDirectory();
    final dbPath = path.join(
      support.path,
      '${path.basename(root.path)}.sqlite',
    );
    final repo = await RecordRepository.open(dbPath);
    addTearDown(() async {
      await repo.close();
      if (await File(dbPath).exists()) await File(dbPath).delete();
      if (await root.exists()) await root.delete(recursive: true);
    });

    // 1. 校验 Android 真机 SQLite schemaVersion == 19
    expect(await repo.database.getVersion(), RecordRepository.schemaVersion);
    expect(RecordRepository.schemaVersion, 19);

    // 2. 空库先启动首页，直接实机点击「写下今天」→ 进入成长片段编辑页，确认清透冰蓝无任何旧粉红残留
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: TianlaiHome(repository: repo, storageDirectory: root),
      ),
    );
    await settle(tester, frames: 8);
    final writeToday = find.byKey(const Key('companion-create-record'));
    await waitFor(tester, writeToday.hitTestable());
    await tester.tap(writeToday);
    await waitFor(tester, find.text('留下一个成长片段'));
    await settle(tester, frames: 6);
    await shot(tester, 'v3-mi8-09-write-today');
    await tester.binding.handlePopRoute();
    await settle(tester);

    // 3. 注入隔离演示数据（生活指标 + 音乐随感 + 长期记忆）并重载首页实拍新版液态光球两帧
    final today = lifeDay(DateTime.now());
    final life = LifeStore.of(repo);
    await life.saveBloodPressure(
      today,
      systolic: 118,
      diastolic: 76,
      pulse: 66,
    );
    await life.saveWeight(today, 64.2);
    await life.saveSteps(today, 7350);

    await repo.save(
      RecordDraft(
        id: 'e2e-music-note',
        scope: 'e2e-music-note',
        entryId: 'entry-music-1',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now().subtract(const Duration(days: 1)),
        title: '晚风里的旋律',
        body: '听着合成测试曲，窗外风很轻。',
        allowAi: true,
        forXiaotong: true,
        song: const SongSnapshot(
          id: 'song-e2e-1',
          title: '合成晚风',
          artist: '隔离测试',
          positionMs: 42000,
        ),
      ),
    );
    final memProposal = await repo.agent.proposeMemory(
      sourceId: 'entry-music-1',
      text: '晚上喜欢在窗边听轻音乐放松',
    );
    await repo.agent.confirmMemory(memProposal);

    await settle(tester, frames: 8);
    await shot(tester, 'v3-mi8-01-companion');
    // 前进约 1.2 秒再拍一帧验证光球实时流动与呼吸形变
    await settle(tester, frames: 8);
    await shot(tester, 'v3-mi8-01b-companion-orb-flow');

    // 切到「生活」页：核对 2×2 卡片客观数值，无医疗诊断文案
    await tester.tap(find.text('生活').last);
    await settle(tester, frames: 8);
    expect(find.textContaining('118/76'), findsWidgets);
    expect(find.textContaining('高血压'), findsNothing);
    expect(find.textContaining('诊断'), findsNothing);
    await shot(tester, 'v3-mi8-02-life');

    // 切到「记忆」页
    await tester.tap(find.text('记忆').last);
    await settle(tester, frames: 8);
    expect(find.textContaining('晚上喜欢在窗边听轻音乐放松'), findsWidgets);
    await shot(tester, 'v3-mi8-03-memory');

    // 切到「我的」中性工具空间
    await tester.tap(find.text('我的').last);
    await settle(tester, frames: 8);
    expect(find.text('全部手札记录'), findsOneWidget);
    expect(find.text('成长相册'), findsOneWidget);
    await shot(tester, 'v3-mi8-04-my');

    Future<void> openTool(String entry, Finder ready) async {
      final row = find.text(entry);
      await tester.scrollUntilVisible(
        row,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(row);
      await waitFor(tester, ready.hitTestable());
    }

    Future<void> backToMy() async {
      await tester.binding.handlePopRoute();
      await waitFor(tester, find.text('我的').hitTestable());
      await settle(tester);
    }

    await openTool('对话与语音', find.text('谁来处理'));
    await shot(tester, 'v3-mi8-10-ai-config');
    await backToMy();
    await openTool('熟悉的声音与音色', find.text('真实原音与 AI 朗读'));
    await shot(tester, 'v3-mi8-11-voices');
    await backToMy();
    await openTool('备份与找回记录', find.textContaining('文字记录与补充'));
    await shot(tester, 'v3-mi8-12-archive');
    await tester.tap(find.text('留给未来预览'));
    await waitFor(tester, find.text('晚风里的旋律').hitTestable());
    await shot(tester, 'v3-mi8-13-reader-preview');
    await tester.tap(find.text('退出预览'));
    await waitFor(tester, find.text('留给未来预览').hitTestable());
    await backToMy();

    // 切回「陪伴」后打开中央音乐入口并导入合成静音 WAV
    await tester.tap(find.text('陪伴').last);
    await settle(tester);
    await tester.tap(find.byTooltip('添加照片、原音或文件'));
    await waitFor(tester, find.text('录原音').hitTestable());
    await tester.tap(find.text('录原音'));
    final backFromRecording = find.byTooltip('返回并保留原音');
    await waitFor(tester, find.byKey(const Key('recording-state')));
    await settle(tester);
    await shot(tester, 'v3-mi8-14-recording');
    await tester.tap(backFromRecording);
    await waitFor(tester, find.byTooltip('添加照片、原音或文件').hitTestable());
    final musicBtn = find.byTooltip('音乐');
    await waitFor(tester, musicBtn.hitTestable());
    await tester.tap(musicBtn);
    await waitFor(tester, find.byType(MusicScreen));
    await settle(tester);

    // 从 TianlaiMusicAction 取得真实 MusicSession，导入合成曲目并按真实入口进入深海全屏播放器
    final musicAction = tester.widget<TianlaiMusicAction>(
      find.byType(TianlaiMusicAction, skipOffstage: false),
    );
    final session = musicAction.session!;
    await session.importFiles([await writeSilentTrack(root)]);
    await session.select(0, play: true);
    await settle(tester, frames: 8);
    await tester.binding.handlePopRoute();
    await settle(tester);

    final playingBtn = find.byTooltip(
      '正在播放：${session.current!.reference.title}',
    );
    await waitFor(tester, playingBtn.hitTestable());
    await tester.tap(playingBtn);
    await waitFor(tester, find.byType(MusicPlayerScreen));
    await session.toggle();
    await session.seek(const Duration(seconds: 22));
    await settle(tester, frames: 8);
    await shot(tester, 'v3-mi8-05-music-player');

    // 点羽毛菜单 -> 写一句 -> 无框深海书写面 -> 保存
    final feather = find.byTooltip('为这首歌记一笔');
    await waitFor(tester, feather.hitTestable());
    await tester.tap(feather);
    await waitFor(tester, find.text('写一句').hitTestable());
    await tester.tap(find.text('写一句'));
    await waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField).last, '小米8真机深海听歌手记');
    await settle(tester);
    await shot(tester, 'v3-mi8-06-deepsea-capture');

    await tester.tap(find.byKey(const Key('deepsea-capture-save')));
    await settle(tester, frames: 10);
    final songNotes = await repo.list(songId: session.current!.reference.id);
    expect(songNotes, hasLength(1));
    expect(songNotes.single.body, contains('小米8真机深海听歌手记'));
    expect(songNotes.single.song?.positionMs, closeTo(22000, 1000));
    debugPrint(
      'MI8_DEEPSEA_CAPTURE_OK songId=${session.current!.reference.id}',
    );

    // 4. 在真机上验证 Personal Agent S1-S2 工作台 Artifact 卡片与草稿确认/撤销流
    final agentRuntime = AgentRuntime(
      repo,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'dev-life',
              name: 'query_life_metrics',
              arguments: {'days': 7},
            ),
            (
              id: 'dev-music',
              name: 'search_music_notes',
              arguments: {'query': '晚风'},
            ),
            (
              id: 'dev-draft',
              name: 'draft_growth_fragment',
              arguments: {
                'title': '真机伴听随记',
                'body': '今天步数 7350 步，晚上听着轻音乐很安稳。',
                'forXiaotong': true,
              },
            ),
          ],
        ),
        (
          content: '我为你核对了近期身体记录和《合成晚风》随感，并起草了一条随记，等你确认后才保存。',
          toolCalls: const [],
        ),
        (content: '好的，这条草稿已经帮你放进草稿箱了。', toolCalls: const []),
      ]),
    );
    final thread = await agentRuntime.generalThread();
    final msgId = await agentRuntime.send(thread.id, '帮我总结今天状态并起草一条随记');
    await agentRuntime.answer(msgId);

    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('agent-workbench-app'),
        theme: buildTheme(),
        home: AgentWorkbenchScreen(runtime: agentRuntime),
      ),
    );
    await waitFor(tester, find.text('确认执行'));
    await settle(tester, frames: 8);
    expect(find.textContaining('真机伴听随记'), findsWidgets);
    await shot(tester, 'v3-mi8-07-agent-workbench');

    // 向上滚动核对顶部身体记录与音乐随感 Artifact 卡片
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.textContaining('118/76 mmHg'),
      -260,
      scrollable: scrollable,
    );
    await settle(tester);
    expect(find.textContaining('118/76 mmHg'), findsWidgets);
    await shot(tester, 'v3-mi8-08-agent-artifacts-top');

    // 滚回底部在真机点击「确认执行」→ 验证落草稿箱 → 点击「撤销」→ 验证删除
    await tester.scrollUntilVisible(
      find.text('确认执行'),
      260,
      scrollable: scrollable,
    );
    final beforeDrafts = (await repo.listDrafts()).length;
    final confirmBtn = find.text('确认执行');
    await waitFor(tester, confirmBtn.hitTestable());
    await tester.ensureVisible(confirmBtn.first);
    await tester.tap(confirmBtn.first);
    await settle(tester, frames: 10);
    expect(await repo.listDrafts(), hasLength(beforeDrafts + 1));

    await tester.scrollUntilVisible(
      find.text('撤销'),
      260,
      scrollable: scrollable,
    );
    final undoBtn = find.text('撤销');
    await waitFor(tester, undoBtn.hitTestable());
    await tester.ensureVisible(undoBtn.first);
    await tester.tap(undoBtn.first);
    await settle(tester, frames: 8);
    expect(await repo.listDrafts(), hasLength(beforeDrafts));
    debugPrint('MI8_AGENT_WORKBENCH_ARTIFACTS_AND_UNDO_OK');

    // 卸载页面避免后续数据库关闭时触发监听重载
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    // 5. 在真实 Android SQLite 上验证 S3（记忆治理+定时静默）、S4（连接器零密钥）、S5（离线同步安全）
    await repo.save(
      RecordDraft(
        id: 'e2e-mem-src-2',
        scope: 'e2e-mem-src-2',
        entryId: 'entry-mem-2',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now().subtract(const Duration(days: 1)),
        title: '听歌习惯更新',
        body: '其实晚上更喜欢安静看书。',
        allowAi: true,
      ),
    );
    final secondProposal = await repo.agent.proposeMemory(
      sourceId: 'entry-mem-2',
      text: '晚上不喜欢在窗边听轻音乐放松',
    );
    final conflicts = await repo.memoryGovernance.detectConflicts(
      proposalId: secondProposal,
      text: '晚上不喜欢在窗边听轻音乐放松',
      category: AgentMemoryCategory.preference,
      topicKey: 'evening_music',
    );
    expect(conflicts, isNotEmpty);

    final quietScheduler = AgentScheduler(
      repo.agent,
      now: () => DateTime(2026, 12, 8, 23, 15),
    );
    await quietScheduler.createSchedule(
      title: '每晚温和回顾',
      cadence: AgentScheduleCadence.daily,
      hour: 23,
      minute: 10,
      toolName: 'query_life_metrics',
      input: const {'days': 7},
    );
    final quietRuns = await quietScheduler.runDueSchedules(
      at: DateTime(2026, 12, 8, 23, 15),
    );
    expect(
      quietRuns.every(
        (run) => run.status == AgentScheduleRunStatus.deferredQuiet,
      ),
      isTrue,
    );

    final testCreds = InMemoryConnectorCredentialStore();
    final registry = ConnectorRegistry(repo.database, testCreds);
    final conn = await registry.register(
      kind: ConnectorKind.feishu,
      displayName: '测试飞书只读',
      secrets: const {'userAccessToken': 'secret-device-e2e-token'},
    );
    await registry.revoke(conn.id);
    expect(await testCreds.read(conn.id), isNull);
    final dbRows = await repo.database.query('agent_connectors');
    expect(dbRows.toString(), isNot(contains('secret-device-e2e-token')));

    // S5 云同步在未配置项目时离线零请求且不报错
    final syncResult = await CloudSync(repo).syncNow();
    expect(syncResult, isNull);
    debugPrint('MI8_S3_S4_S5_SQLITE_V19_CONFIRMED');
  });
}
