import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/recording/recording_controller.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  testWidgets('初次打开失败不暴露系统信息，连续重试只启动一次，不登录也能写手札并重开找回', (tester) async {
    final dir = Directory.systemTemp.createTempSync('startup63-');
    addTearDown(() => dir.delete(recursive: true));
    final messenger = tester.binding.defaultBinaryMessenger;
    const support = MethodChannel('plugins.flutter.io/path_provider');
    const share = MethodChannel('app.yanzhen.tianlai/share');
    var checks = 0;
    messenger.setMockMethodCallHandler(support, (call) async => dir.path);
    messenger.setMockMethodCallHandler(share, (call) async => []);
    messenger.setMockMethodCallHandler(AndroidRecordingDevice.channel, (
      call,
    ) async {
      expect(call.method, 'status');
      if (++checks == 1) {
        throw PlatformException(code: 'native_error', message: dir.path);
      }
      return {'state': 'idle'};
    });
    addTearDown(() {
      for (final channel in [support, share, AndroidRecordingDevice.channel]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 160; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        if (finder.evaluate().isNotEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(finder, findsWidgets);
    }

    Future<void> tap(Finder finder) async {
      await waitFor(finder);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    Future<void> records() async {
      await waitFor(find.text('每日简报'));
      await tap(find.text('我的').last);
      await tap(find.text('全部手札记录'));
    }

    Future<void> close() async {
      final repo = tester
          .widget<TianlaiHome>(find.byType(TianlaiHome, skipOffstage: false))
          .repository;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(repo.close);
    }

    var syncAttempts = 0;
    await tester.pumpWidget(
      TianlaiBootstrap(
        launchSync: (_) async {
          syncAttempts++;
          throw PlatformException(code: 'private_error', message: dir.path);
        },
      ),
    );
    final retry = find.text('重新读取');
    await waitFor(retry);
    expect(checks, 1);
    expect(find.textContaining('native_error'), findsNothing);
    expect(find.textContaining(dir.path), findsNothing);
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(find.text('暂时无法读取'), findsNothing);
    await waitFor(find.textContaining('同步暂时中断'));
    expect(find.textContaining('private_error'), findsNothing);
    expect(find.textContaining(dir.path), findsNothing);
    await records();
    expect(syncAttempts, 1);
    expect(checks, 2);
    await tap(find.byKey(const Key('new-record')));
    final body = find.byKey(const Key('record-body'));
    await waitFor(body);
    await tester.enterText(find.byKey(const Key('record-title')), '第一次散步');
    await tester.enterText(body, '绕湖一圈，看见三只白鹭。');
    await waitFor(find.textContaining('草稿已保存'));
    await tap(find.text('保存').last);
    await waitFor(find.text('第一次散步'));
    await close();

    await tester.pumpWidget(const TianlaiBootstrap());
    await records();
    await tap(find.text('第一次散步'));
    await waitFor(find.textContaining('绕湖一圈'));
    final repo = tester
        .widget<TianlaiHome>(find.byType(TianlaiHome, skipOffstage: false))
        .repository;
    expect(await tester.runAsync(repo.list), hasLength(1));
    await close();
  });
}
