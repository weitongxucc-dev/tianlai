import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/sync_account_screen.dart';
import 'package:tianlai/sync/sync_queue.dart';
import 'package:tianlai/ui/app_theme.dart';

class _RetryCloud extends CloudSync {
  _RetryCloud(super.repository, this.item);
  final SyncOperation item;
  SyncQueueResult result = const SyncQueueResult(sent: 0, failed: 0);
  int pending = 1;

  @override
  SupabaseProject get project => const SupabaseProject(
    projectUrl: 'https://example.test',
    publishableKey: 'fixture',
  );

  @override
  Future<CloudSyncSummary> summary() async => CloudSyncSummary(
    session: (ownerId: 'owner', email: 'demo@example.test'),
    owner: 'owner',
    pending: pending,
    queue: pending == 0 ? [] : [item],
    conflicts: [],
    originals: [],
    lastRun: null,
  );

  @override
  Future<SyncQueueResult?> retryOperation(
    String operationId, {
    bool online = true,
  }) async {
    expect(operationId, item.operationId);
    return result;
  }

  @override
  Future<SyncQueueResult?> retryAll({bool online = true}) async => result;
}

void main() {
  sqfliteFfiInit();
  late _RetryCloud cloud;
  late RecordRepository repo;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('sync-retry64-');
    addTearDown(() => dir.delete(recursive: true));
    repo = await RecordRepository.open(
      '${dir.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    await repo.sync.register(
      operationId: 'target',
      entityId: 'note',
      entityType: 'entry',
      kind: 'create',
      payload: '{"title":"合成笔记"}',
      localRevision: 1,
    );
    await repo.sync.markFailure('target', const SocketException('offline'));
    cloud = _RetryCloud(repo, (await repo.sync.get('target'))!);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SyncAccountScreen(repository: repo, cloud: cloud),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('单条重试必须收到这条记录的确认，零发送和其他回执都不能提示成功', (tester) async {
    await open(tester);
    for (final result in [
      const SyncQueueResult(sent: 0, failed: 0),
      const SyncQueueResult(sent: 1, failed: 0, confirmedIds: {'other'}),
    ]) {
      cloud.result = result;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('这条已上传。'), findsNothing);
      expect(find.textContaining('本次未上传这条记录'), findsOneWidget);
    }
    cloud.pending = 0;
    cloud.result = const SyncQueueResult(
      sent: 1,
      failed: 0,
      confirmedIds: {'target'},
    );
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('这条已上传。'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('批量零发送和中断不报全部完成，提示剩余条数', (tester) async {
    await open(tester);
    await tester.tap(find.text('重试失败项'));
    await tester.pumpAndSettle();
    expect(find.textContaining('本次没有上传记录'), findsOneWidget);
    expect(find.textContaining('全部上传'), findsNothing);
    cloud.result = SyncQueueResult(
      sent: 10,
      failed: 0,
      interrupted: true,
      confirmedIds: {for (var i = 0; i < 10; i++) 'other-$i'},
    );
    await tester.tap(find.text('重试失败项'));
    await tester.pumpAndSettle();
    expect(find.text('同步已中断。本次已上传 10 条。还有 1 条待上传。'), findsOneWidget);
    expect(find.textContaining('全部上传'), findsNothing);
  });
}
