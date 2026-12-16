import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/life_entry_screen.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/life/life_trend.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_screen_test.dart'
    show pumpUi, useTallViewport, waitFor, waitUntilGone;

void main() {
  sqfliteFfiInit();

  testWidgets('跨午夜保存仍归原日，返回生活立即切日，历史补录和取消可重开核对', (tester) async {
    final firstDay = DateTime(2026, 12, 31);
    final secondDay = DateTime(2027, 1, 1);
    var now = DateTime(2026, 12, 31, 23, 59, 50);
    final directory = Directory.systemTemp.createTempSync('life-daily66-');
    Future<RecordRepository> open() => RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    var repo = (await tester.runAsync(open))!;
    addTearDown(() async {
      await repo.close();
      await directory.delete(recursive: true);
    });
    useTallViewport(tester);

    Future<void> showLife() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: LifeScreen(
            repository: repo,
            sources: LifeSources.notConnected,
            now: () => now,
          ),
        ),
      );
      await waitFor(tester, find.text('时间轴'));
    }

    Future<void> tap(Finder finder) async {
      await waitFor(tester, finder);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await pumpUi(tester);
    }

    Future<void> enterWeight(String value) async {
      await tap(find.byTooltip('指标录入'));
      await waitFor(tester, find.byType(LifeEntryScreen));
      await tap(find.byKey(const Key('precise-input')));
      await tester.enterText(find.byKey(const Key('life-entry-weight')), value);
      await tap(find.text('完成'));
    }

    final dietName = find.byKey(const Key('life-diet-name'));
    final saveSheet = find.widgetWithText(FilledButton, '保存');
    final saveEntry = find.widgetWithText(TextButton, '保存');
    final entryScreen = find.byType(LifeEntryScreen);
    await showLife();
    await tap(find.text('记录一餐').first);
    await tester.enterText(dietName, '燕麦粥');
    await tap(saveSheet);
    await tap(find.text('燕麦粥'));
    await tester.enterText(dietName, '无糖燕麦粥');
    await tap(saveSheet);
    await waitFor(tester, find.text('无糖燕麦粥'));

    await enterWeight('68.2');
    now = DateTime(2027, 1, 1, 0, 0, 1);
    await tap(saveEntry);
    await waitUntilGone(tester, entryScreen);
    final store = LifeStore.of(repo);
    await tester.runAsync(() async {
      expect((await store.day(firstDay))?.weight?.value, 68.2);
      expect((await store.day(secondDay))?.weight, isNull);
    });
    // The minute timer has not ticked and no app lifecycle event was sent.
    expect(find.textContaining('2027年1月1日'), findsOneWidget);
    expect(find.text('无糖燕麦粥'), findsNothing);

    await enterWeight('70.1');
    await tap(saveEntry);
    await waitUntilGone(tester, entryScreen);
    await tap(find.byKey(const Key('life-metric-steps')));
    final history = find.byType(LifeMetricHistoryScreen);
    await waitFor(tester, history);
    await tap(find.byTooltip('前一天'));
    await tap(find.text('录入步数'));
    final stepsField = find.byKey(const Key('life-steps-input'));
    await tester.enterText(stepsField, '5600');
    await tap(saveSheet);
    await waitUntilGone(tester, stepsField);
    await waitFor(tester, find.textContaining('5,600'));
    await tap(find.text('录入步数'));
    await tap(find.text('清除步数'));
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.textContaining('2026年12月31日')),
      findsOneWidget,
    );
    await tap(find.descendant(of: dialog, matching: find.text('取消')));
    expect(stepsField, findsOneWidget);
    await tap(find.text('取消'));
    await waitUntilGone(tester, stepsField);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
    await tester.runAsync(() async {
      await repo.close();
      repo = await open();
      final reopened = LifeStore.of(repo);
      final first = (await reopened.day(firstDay))!;
      final second = (await reopened.day(secondDay))!;
      expect((first.weight?.value, first.steps?.value), (68.2, 5600));
      expect((second.weight?.value, second.steps), (70.1, null));
      final meal = (await reopened.dietFor(firstDay)).single;
      expect(meal.name, '无糖燕麦粥');
      expect(await reopened.dietFor(secondDay), isEmpty);
      expect(
        await reopened.revisions(day: firstDay, metric: LifeMetricKind.steps),
        hasLength(1),
      );
    });
    await showLife();
    expect(find.textContaining('2027年1月1日'), findsOneWidget);
    expect(find.text('无糖燕麦粥'), findsNothing);
    await tap(find.byKey(ValueKey('life-date-${lifeDayKey(firstDay)}')));
    await waitFor(tester, find.text('无糖燕麦粥'));
    expect(find.text('无糖燕麦粥'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
  });

  testWidgets('饮食更换照片取消时保留旧关联，保存后重开显示新原件', (tester) async {
    final day = DateTime(2026, 12, 15, 12);
    final directory = Directory.systemTemp.createTempSync('life-photo66-');
    Future<RecordRepository> open() => RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    var repo = (await tester.runAsync(open))!;
    addTearDown(() async {
      await repo.close();
      imageCache.clear();
      imageCache.clearLiveImages();
      await directory.delete(recursive: true);
    });
    useTallViewport(tester);
    final oldPng = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final newPng = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgCF0FAAFYAQDfZmccAAAAAElFTkSuQmCC',
    );
    const mealName = '午餐燕麦';
    const oldId = 'meal-old-photo';
    const newId = 'meal-new-photo';
    final (entry, oldPhoto, newPhoto) = (await tester.runAsync(() async {
      final originals = await repo.attachments.originalsDirectory.create(
        recursive: true,
      );
      final oldPhoto = await File(
        path.join(originals.path, 'old.png'),
      ).writeAsBytes(oldPng);
      final newPhoto = await File(
        path.join(originals.path, 'new.png'),
      ).writeAsBytes(newPng);
      await repo.attachments.registerCopied(
        id: oldId,
        filePath: oldPhoto.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: 'old.png',
        width: 1,
        height: 1,
        durationMs: 0,
      );
      final entry = await LifeStore.of(
        repo,
      ).addDiet(eatenAt: day, name: mealName, mediaId: oldId);
      return (entry, oldPhoto, newPhoto);
    }))!;

    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    final messenger = tester.binding.defaultBinaryMessenger;
    var picks = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'capture');
      picks++;
      return {
        'id': newId,
        'kind': 'image',
        'mime': 'image/png',
        'path': newPhoto.path,
        'displayName': 'new.png',
        'bytes': newPng.length,
        'sha256': sha256.convert(newPng).toString(),
        'width': 1,
        'height': 1,
        'durationMs': 0,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Finder photo(File file) => find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final image = widget.image;
      final source = image is ResizeImage ? image.imageProvider : image;
      return source is FileImage && source.file.path == file.path;
    });

    Future<void> showLife() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: LifeScreen(
            repository: repo,
            sources: LifeSources.notConnected,
            now: () => day,
          ),
        ),
      );
      await waitFor(tester, find.text(mealName));
    }

    Future<void> tap(Finder finder) async {
      await waitFor(tester, finder);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await pumpUi(tester);
    }

    final sheet = find.text('修改饮食记录');
    Future<void> chooseNewPhoto() async {
      await tap(find.text(mealName));
      await tap(find.text('更换照片'));
      await waitFor(tester, photo(newPhoto));
      await waitUntilGone(tester, find.text('正在打开相机…'));
    }

    await showLife();
    expect(photo(oldPhoto), findsOneWidget);
    await chooseNewPhoto();
    await tap(find.text('取消'));
    await waitUntilGone(tester, sheet);
    expect(photo(oldPhoto), findsOneWidget);
    expect(photo(newPhoto), findsNothing);
    await tester.runAsync(() async {
      final store = LifeStore.of(repo);
      expect((await store.dietFor(day)).single.media?.id, oldId);
      expect(await store.dietRevisions(day: day), isEmpty);
    });

    await chooseNewPhoto();
    await tap(find.widgetWithText(FilledButton, '保存'));
    await waitUntilGone(tester, sheet);
    await waitFor(tester, photo(newPhoto));
    await tester.runAsync(() async {
      final store = LifeStore.of(repo);
      final current = (await store.dietFor(day)).single;
      expect(current.id, entry.id);
      expect(current.media?.id, newId);
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
    await tester.runAsync(() async {
      await repo.close();
      repo = await open();
      final reopened = (await LifeStore.of(repo).dietFor(day)).single;
      expect((reopened.id, reopened.media?.id), (entry.id, newId));
      expect(await File(reopened.media!.path).readAsBytes(), newPng);
      expect(await oldPhoto.readAsBytes(), oldPng);
    });
    await showLife();
    expect(photo(newPhoto), findsOneWidget);
    expect(photo(oldPhoto), findsNothing);
    expect(picks, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
  });
}
