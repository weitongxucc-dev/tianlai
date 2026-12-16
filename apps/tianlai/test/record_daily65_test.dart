import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/life/life_timeline.dart';
import 'package:tianlai/records/journal_paper.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_editor.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_screen_test.dart'
    show pumpUi, useTallViewport, waitFor, waitUntilGone;

void main() {
  sqfliteFfiInit();

  testWidgets('生活手札带原图跨两次重开，改期后只在新日期显示并可打开原件', (tester) async {
    final now = DateTime.now();
    final today = lifeDay(now);
    final previous = DateTime(today.year, today.month, today.day - 1);
    final dir = Directory.systemTemp.createTempSync('record-daily65-');
    Future<RecordRepository> open() => RecordRepository.open(
        path.join(dir.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    var repo = (await tester.runAsync(open))!;
    addTearDown(() async {
      await repo.close();
      imageCache.clear();
      imageCache.clearLiveImages();
      await dir.delete(recursive: true);
    });
    const attachmentName = '合成窗格.png';
    const attachmentId = 'synthetic-window';
    const title = '窗边观察';
    const firstBody = '记下窗格上的倒影。';
    const revisedBody = '补记窗格上的倒影与光线。';
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final photo = (await tester.runAsync(() async {
      final originals = await repo.attachments.originalsDirectory.create(
        recursive: true,
      );
        return File(path.join(originals.path, 'window.png')).writeAsBytes(png);
    }))!;
    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = <String>[];
    var picked = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open') {
        opened.add(call.arguments['path'] as String);
        return true;
      }
      expect(call.method, 'pick');
      picked++;
      return {
        'id': attachmentId,
        'kind': 'image',
        'mime': 'image/png',
        'displayName': attachmentName,
        'path': photo.path,
        'bytes': png.length,
        'sha256': 'synthetic',
        'width': 1,
        'height': 1,
        'durationMs': 0,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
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
      await tester.tap(finder);
      await pumpUi(tester);
    }

    Future<void> reopen() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpUi(tester);
      await tester.runAsync(() async {
        await repo.close();
        repo = await open();
      });
      await showLife();
    }

    final editor = find.byType(RecordEditor);
    final body = find.byKey(const Key('record-body'));
    final leave = find.byTooltip('返回并保留草稿');
    final save = find.byTooltip('保存记录');
    await showLife();
    await tap(find.text('写手札'));
    await waitFor(tester, editor);
    await tester.enterText(find.byKey(const Key('record-title')), title);
    await tester.enterText(body, firstBody);
    await tap(find.byKey(const Key('add-image-attachment')));
    await waitFor(tester, find.text(attachmentName));
    await tap(leave);
    await waitUntilGone(tester, editor);
    final originalDraft = (await tester.runAsync(
      () async => (await repo.listDrafts()).single,
    ))!;
    expect(originalDraft.attachmentIds, [attachmentId]);
    expect(originalDraft.body, firstBody);

    await reopen();
    await tap(find.text('写手札'));
    await waitFor(tester, find.text(attachmentName));
    expect(tester.widget<TextField>(body).controller!.text, firstBody);
    await tap(save);
    await waitUntilGone(tester, editor);
    await tap(find.text(title));
    await waitFor(tester, find.byType(RecordDetail));
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      originalDraft.entryId,
    );

    await tap(find.byTooltip('编辑'));
    await tester.enterText(body, revisedBody);
    await tap(
      find.descendant(of: editor, matching: find.byType(JournalDateline)),
    );
    final picker = find.byType(DatePickerDialog);
    await waitFor(tester, picker);
    final strings = MaterialLocalizations.of(tester.element(picker));
    await tap(find.byTooltip(strings.inputDateModeButtonLabel));
    await tester.enterText(
      find.descendant(of: picker, matching: find.byType(TextField)),
      strings.formatCompactDate(previous),
    );
    await tap(find.text(strings.okButtonLabel));
    await waitUntilGone(tester, picker);
    await tap(leave);
    await waitUntilGone(tester, editor);

    await reopen();
    await tap(find.text(title));
    await tap(find.byTooltip('编辑'));
    expect(tester.widget<TextField>(body).controller!.text, revisedBody);
    await waitFor(tester, find.text(attachmentName));
    final editorDate = find.descendant(
      of: editor,
      matching: find.byType(JournalDateline),
    );
    expect(lifeDay(tester.widget<JournalDateline>(editorDate).date), previous);
    await tap(save);
    await waitUntilGone(tester, editor);
    Navigator.of(tester.element(find.byType(RecordDetail))).pop();
    await waitUntilGone(tester, find.text(title));
    await tap(find.byKey(ValueKey('life-date-${lifeDayKey(previous)}')));
    await waitFor(tester, find.text(title));
    expect(find.text(title), findsOneWidget);
    await tap(find.text(title));
    await waitFor(tester, find.text(attachmentName));
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      originalDraft.entryId,
    );
    await tap(find.text(attachmentName));
    expect(opened, [photo.path]);
    expect(picked, 1);
    await tester.runAsync(() async {
      expect(await loadLifeTimelineRecords(repo, today), isEmpty);
      final entry = (await loadLifeTimelineRecords(
        repo,
        previous,
      )).single.entry;
      expect(
        (entry.id, entry.body, entry.revision),
        (originalDraft.entryId, revisedBody, 2),
      );
      expect(
        (await repo.attachments.forEntry(entry.id)).single.id,
        attachmentId,
      );
      expect(await photo.readAsBytes(), png);
      expect(await repo.listDrafts(), isEmpty);
      final before = originalDraft.occurredAt;
      expect(
        entry.occurredAt,
        DateTime(
          previous.year,
          previous.month,
          previous.day,
          before.hour,
          before.minute,
          before.second,
          before.millisecond,
        ),
      );
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
  });
}
