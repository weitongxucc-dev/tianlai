import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  setUp(() async {
    repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    await repo.save(
      RecordDraft(
        id: 'seed',
        scope: 'new:seed',
        kind: DraftKind.create,
        entryId: 'art',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 10),
        body: '画展手记',
      ),
    );
  });
  tearDown(() => repo.close());

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  final field = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextField),
  );
  const url = 'https://example.invalid/exhibition';
  Future<void> edit(WidgetTester tester, {double scale = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: RecordDetail(repository: repo, entryId: 'art'),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('编辑'));
    await tester.enterText(find.byKey(const Key('record-body')), '画展手记，周六');
    await tester.pumpAndSettle();
    if (find.byTooltip('添加链接').evaluate().isEmpty) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -260));
      await tester.pumpAndSettle();
    }
    await tap(tester, find.byTooltip('添加链接'));
  }

  testWidgets('窄屏两倍字号带键盘，错误链接可原地改正，取消不带回网址', (tester) async {
    await edit(tester, scale: 2);
    await tester.enterText(field, 'example.invalid/exhibition');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getBottomRight(find.text('添加')).dy, lessThanOrEqualTo(340));
    await tap(tester, find.text('添加'));
    expect(field, findsOneWidget);
    expect(find.text('example.invalid/exhibition'), findsOneWidget);
    expect(find.textContaining('检查链接'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.enterText(field, url);
    await tap(tester, find.text('取消'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('画展手记，周六'), findsOneWidget);
    expect((await repo.listDrafts()).single.attachmentIds, isEmpty);
    expect(await repo.database.query('media_originals'), isEmpty);
    await tap(tester, find.byTooltip('添加链接'));
    expect(find.text(url), findsNothing);
    await tap(tester, find.text('取消'));
  });

  testWidgets('添加链接写入失败保留输入，重试连点只写入一次，保存回到原手札', (tester) async {
    await edit(tester);
    await repo.database.execute(
      '''CREATE TEMP TRIGGER fail_link BEFORE INSERT ON media_originals
      BEGIN SELECT RAISE(ABORT, 'synthetic_link_failure'); END''',
    );
    await tester.enterText(field, url);
    await tap(tester, find.text('添加'));
    expect(field, findsOneWidget);
    expect(find.text(url), findsOneWidget);
    expect(find.textContaining('没能添加链接'), findsOneWidget);
    expect(find.textContaining('synthetic_link_failure'), findsNothing);
    expect((await repo.listDrafts()).single.attachmentIds, isEmpty);
    await repo.database.execute('DROP TRIGGER fail_link');
    // 让两次点按都发生在第一次写入完成前，不依赖本机运行速度。
    final locked = Completer<void>();
    final release = Completer<void>();
    final pending = repo.database.transaction((_) async {
      locked.complete();
      await release.future;
    });
    await locked.future;
    try {
      await tester.tap(find.text('添加'));
      await tester.tap(find.text('添加'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('正在添加…'), findsOneWidget);
    } finally {
      release.complete();
      await pending;
    }
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(await repo.database.query('media_originals'), hasLength(1));
    expect((await repo.listDrafts()).single.attachmentIds, hasLength(1));
    await tap(tester, find.byTooltip('保存记录'));
    expect(find.byType(RecordDetail), findsOneWidget);
    expect((await repo.get('art')).body, '画展手记，周六');
    expect((await repo.attachments.forEntry('art')).single.label, url);
    expect(await repo.listDrafts(), isEmpty);
  });
}
