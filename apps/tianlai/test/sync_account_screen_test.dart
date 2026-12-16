import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/media_cloud_sync.dart';
import 'package:tianlai/sync/supabase_auth.dart';
import 'package:tianlai/sync/sync_account_screen.dart';
import 'package:tianlai/sync/sync_queue.dart';
import 'package:tianlai/ui/app_theme.dart';

// Start the platform/SQLite read outside the widget test's simulated clock.
class _LocalCloud extends CloudSync {
  _LocalCloud(super.repository, this.initial);
  final CloudSyncSummary initial;
  @override
  Future<CloudSyncSummary> summary() async => initial;
}

class _PreviewCloud extends CloudSync {
  _PreviewCloud(super.repository);
  String? owner = 'test-owner';
  String accountEmail = 'demo@example.test';
  bool signedIn = true;
  @override
  Future<SupabaseAuthSession> signUp(String email, String password) async {
    signedIn = true;
    return SupabaseAuthSession(
      ownerId: 'test-owner',
      email: email,
      accessToken: 'fixture',
      refreshToken: 'fixture',
      expiresAt: DateTime(2030),
    );
  }

  @override
  Future<void> logout() async {
    signedIn = false;
  }

  bool legacy = false;
  int confirmations = 0;
  @override
  Future<void> confirmArchiveOwner(String expectedOwner) async {
    expect(expectedOwner, 'test-owner');
    confirmations++;
    legacy = false;
    owner = expectedOwner;
  }

  bool selected = false;
  int passes = 0;
  final edits = <(String, bool)>[];

  @override
  SupabaseProject get project => const SupabaseProject(
    projectUrl: 'https://example.test',
    publishableKey: 'fixture',
  );

  @override
  Future<CloudSyncSummary> summary() async => CloudSyncSummary(
    session: signedIn ? (ownerId: 'test-owner', email: accountEmail) : null,
    owner: owner,
    needsProjectConfirmation: legacy,
    pending: 0,
    queue: [],
    lastRun: null,
    conflicts: [
      {
        'entity_type': 'life_metric',
        'entity_id': '2026-12-08:steps',
        'remote_revision': 2,
      },
    ],
    originals: [
      BackupOriginal(
        'photo',
        '午餐照片',
        '',
        '',
        selected ? SyncMediaState.pending : null,
      ),
    ],
  );

  @override
  Future<void> selectMedia(String id, bool value) async {
    edits.add((id, value));
    selected = value;
  }

  @override
  Future<SyncQueueResult?> syncNow({bool online = true}) async {
    passes++;
    return const SyncQueueResult(sent: 0, failed: 0);
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temp;
  late RecordRepository repo;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tl-sync-screen-');
    repo = await RecordRepository.open(
      '${temp.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await repo.close();
    await temp.delete(recursive: true);
  });

  testWidgets(
    'unconfigured project keeps local queue visible and sync disabled',
    (tester) async {
      final summary = (await tester.runAsync(CloudSync(repo).summary))!;
      await tester.pumpWidget(
        MaterialApp(
          home: SyncAccountScreen(
            repository: repo,
            cloud: _LocalCloud(repo, summary),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TianlaiSpaceScaffold>(find.byType(TianlaiSpaceScaffold))
            .space,
        TianlaiVisualSpace.tool,
      );
      expect(find.textContaining('这个版本暂不支持云端同步'), findsOneWidget);
      expect(find.text('立即同步'), findsNothing);
      expect(find.text('重试'), findsNothing);
      expect(find.text('登录账号'), findsNothing);
      expect(find.textContaining('条待上传'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('目前只同步文字'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('目前只同步文字'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
    },
  );

  testWidgets('缺少可核对的邮箱时不显示内部编号，也不绑定资料', (tester) async {
    final cloud = _PreviewCloud(repo)
      ..owner = null
      ..accountEmail = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SyncAccountScreen(repository: repo, cloud: cloud),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('核对账号并开启同步'));
    await tester.pumpAndSettle();
    expect(find.textContaining('暂时无法核对账号邮箱'), findsOneWidget);
    expect(find.textContaining('test-owner'), findsNothing);
    expect(find.text('确认并同步'), findsNothing);
    expect(cloud.confirmations, 0);
    expect(cloud.passes, 0);
  });

  testWidgets('首次同步取消后不上传，确认目标账号后也仅允许文字同步', (tester) async {
    final cloud = _PreviewCloud(repo)..owner = null;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SyncAccountScreen(repository: repo, cloud: cloud),
      ),
    );
    await tester.pumpAndSettle();
    final start = find.text('核对账号并开启同步');
    expect(find.text('立即同步'), findsNothing);
    await tester.scrollUntilVisible(
      find.textContaining('目前只同步文字'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.scrollUntilVisible(
      start,
      -120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('demo@example.test'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(cloud.confirmations, 0);
    expect(cloud.passes, 0);
    await tester.tap(start);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认并同步'));
    await tester.pumpAndSettle();
    expect(cloud.confirmations, 1);
    expect(cloud.passes, 1);
    expect(cloud.edits, isEmpty);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('立即同步'), findsOneWidget);
    expect(start, findsNothing);
  });

  testWidgets('旧版已绑定账号还需核对服务，确认前不允许上传', (tester) async {
    final cloud = _PreviewCloud(repo)..legacy = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SyncAccountScreen(repository: repo, cloud: cloud),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('立即同步'), findsNothing);
    expect(find.text('注册'), findsNothing);
    await tester.tap(find.text('核对账号并开启同步'));
    await tester.pumpAndSettle();
    expect(find.textContaining('https://example.test'), findsOneWidget);
    expect(cloud.passes, 0);
    await tester.tap(find.text('确认并同步'));
    await tester.pumpAndSettle();
    expect(cloud.passes, 1);
    expect(find.text('立即同步'), findsOneWidget);
  });

  testWidgets('首次注册确认后退出只可登录原账号，表单不保留上次输入', (tester) async {
    final cloud = _PreviewCloud(repo)
      ..owner = null
      ..signedIn = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SyncAccountScreen(repository: repo, cloud: cloud),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> press(String label) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button.hitTestable());
      await tester.pumpAndSettle();
    }

    await press('注册');
    await tester.enterText(find.byType(TextField).first, 'demo@example.test');
    await tester.enterText(find.byType(TextField).last, 'fixture-password');
    await press('创建账号');
    expect(cloud.passes, 0);
    await press('确认并同步');
    expect(cloud.passes, 1);
    await tester.scrollUntilVisible(
      find.text('退出登录'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await press('退出登录');
    await press('退出');
    await tester.scrollUntilVisible(
      find.text('请使用原账号登录'),
      -140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('创建账号'), findsNothing);
    expect(find.text('注册'), findsNothing);
    expect(find.text('登录账号'), findsOneWidget);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller!.text, isEmpty);
    }
  });

  testWidgets('手动同步与只读冲突核对均不展示旧版勾选的原件', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cloud = _PreviewCloud(repo)..selected = true;
    final boundary = GlobalKey();
    final capture = Platform.environment['TL026_SCREENSHOT'];
    if (capture != null) {
      await tester.runAsync(() async {
        await (FontLoader('MiSans')..addFont(
              File(
                'assets/fonts/MiSansVF.ttf',
              ).readAsBytes().then(ByteData.sublistView),
            ))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          theme: buildTheme(),
          debugShowCheckedModeBanner: false,
          home: SyncAccountScreen(repository: repo, cloud: cloud),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(cloud.edits, isEmpty);
    if (capture != null) {
      await tester.runAsync(() async {
        final repaint =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await repaint.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await File(capture).writeAsBytes(data.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }
    await tester.tap(find.text('立即同步'));
    await tester.pumpAndSettle();
    expect(cloud.passes, 1);
    await tester.tap(find.text('日常指标 · 版本冲突'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请在两台设备上核对内容'), findsOneWidget);
    expect(find.textContaining('2026-12-08:steps'), findsNothing);
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('目前只同步文字'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('午餐照片'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.textContaining('已勾选待备份'), findsNothing);
    expect(cloud.edits, isEmpty);
    expect(cloud.selected, isTrue);
  });
}
