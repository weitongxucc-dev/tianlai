import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late RecordRepository repo;
  final pending = <Map<String, Object>>[];
  const channel = MethodChannel('app.yanzhen.tianlai/share');
  Future<RecordRepository> open() => RecordRepository.open(
    '${dir.path}/personal.sqlite',
    factory: databaseFactoryFfiNoIsolate,
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('home65-');
    repo = await open();
    pending.clear();
  });
  tearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      if (finder.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
    }
    expect(finder, findsWidgets);
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await waitFor(tester, target);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
  }

  Future<void> home(WidgetTester tester, {bool shared = true}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final messenger = tester.binding.defaultBinaryMessenger;
    if (shared) {
      pending.add({
        'id': 'fresh',
        'text': '旧版展签',
        'reviewText': true,
        'action': 'android.intent.action.SEND',
        'mimeType': 'text/plain',
      });
    }
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'takePending') return [...pending];
      expect(call.method, 'ack');
      pending.removeWhere((item) => item['id'] == call.arguments['id']);
      return true;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    final observer = ReminderRoutes();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        navigatorObservers: [observer],
        home: TianlaiHome(
          repository: repo,
          storageDirectory: dir,
          routes: observer,
          initializePlayback: () async {},
        ),
      ),
    );
    await waitFor(tester, find.text(shared ? '系统分享' : '每日简报'));
  }

  Future<RecordDraft> receive(WidgetTester tester) async {
    await home(tester);
    await tap(tester, find.text('保存为手札草稿'));
    await waitFor(tester, find.text('继续编辑'));
    expect(pending, isEmpty);
    return (await tester.runAsync(repo.listDrafts))!.single;
  }

  testWidgets('分享提示仍在时换到别处修改，继续编辑须带回最新版本，保存后重开只有一篇', (tester) async {
    final draft = await receive(tester);
    await tester.runAsync(
      () => repo.saveDraft(
        draft.withContent(
          title: '展签修订',
          body: '以周六为准',
          forXiaotong: false,
          allowAi: false,
          occurredAt: draft.occurredAt,
        ),
      ),
    );
    await tap(tester, find.text('继续编辑'));
    final body = find.byKey(const Key('record-body'));
    await waitFor(tester, body);
    expect(find.text('以周六为准'), findsOneWidget);
    expect(find.text('旧版展签'), findsNothing);
    await tester.enterText(body, '以周六为准，带上相机');
    await tap(tester, find.text('保存').last);
    for (
      var i = 0;
      i < 100 && (await tester.runAsync(repo.list))!.isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await repo.close();
      repo = await open();
    });
    await home(tester, shared: false);
    await tap(tester, find.text('我的').last);
    await tap(tester, find.text('全部手札记录'));
    await tap(tester, find.text('展签修订'));
    await waitFor(tester, find.textContaining('带上相机'));
    final saved = (await tester.runAsync(repo.list))!.single;
    expect(saved.id, draft.entryId);
    expect(saved.allowAi, isFalse);
    expect(saved.forXiaotong, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分享草稿已丢弃，旧提示不会重新打开或写回私密正文', (tester) async {
    final draft = await receive(tester);
    await tester.runAsync(() => repo.discardDraft(draft.id));
    await tap(tester, find.text('继续编辑'));
    await waitFor(tester, find.textContaining('这份草稿已不在草稿箱'));
    expect(find.byKey(const Key('record-body')), findsNothing);
    expect(find.text('旧版展签'), findsNothing);
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
    expect(await tester.runAsync(repo.list), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('追加到对话后在宽屏和手机布局间切换，未发送的文字仍可编辑', (tester) async {
    await home(tester);
    await tap(tester, find.text('追加到对话草稿'));
    const excerpt = '【系统分享摘录】旧版展签';
    await waitFor(tester, find.text(excerpt));
    for (final width in [820.0, 390.0]) {
      tester.view.physicalSize = Size(width, 844);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(excerpt), findsOneWidget);
    }
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
