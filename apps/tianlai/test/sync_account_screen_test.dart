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
    session: (ownerId: 'test-owner', email: 'demo@example.test'),
    owner: 'test-owner',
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
      expect(find.text('登录并同步'), findsNothing);
      expect(find.textContaining('条待上传'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('本机暂无媒体原件'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('本机暂无媒体原件'), findsOneWidget);
    },
  );

  testWidgets('manual sync, read-only conflict and explicit selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cloud = _PreviewCloud(repo);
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
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('午餐照片'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await tester.tap(find.text('午餐照片'));
    await tester.pumpAndSettle();
    expect(cloud.edits, [('photo', true)]);
    expect(find.text('已勾选待备份 1 份'), findsOneWidget);
    await tester.tap(find.text('午餐照片'));
    await tester.pumpAndSettle();
    expect(cloud.edits.last, ('photo', false));
  });
}
