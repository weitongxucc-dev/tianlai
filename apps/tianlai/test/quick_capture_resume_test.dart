import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_companion_controls.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:tianlai/recording/recording_screen.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import 'recording_draft_review_test.dart' show waitFor;
import 'recording_store_test.dart' show audioDraft, writeTestWav;

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repository;

  Future<RecordRepository> openRepository() => RecordRepository.open(
    path.join(directory.path, 'records.sqlite'),
    factory: databaseFactoryFfiNoIsolate,
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-quick-capture-');
    repository = await openRepository();
  });

  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await waitFor(tester, finder);
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openCapture(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openAgentCapture(context, repository),
              child: const Text('随手记'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('随手记'));
  }

  testWidgets('没有原音草稿时仍可选择照片、录原音或选择文件', (tester) async {
    await openCapture(tester);
    expect(find.text('选择照片'), findsOneWidget);
    expect(find.text('录原音'), findsOneWidget);
    expect(find.text('选择文件'), findsOneWidget);
    expect(find.text('继续原音草稿'), findsNothing);
  });

  testWidgets('随手记找回中断的原音，只保存到原手札', (tester) async {
    final nativeCalls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(AndroidRecordingDevice.channel, (
      call,
    ) async {
      nativeCalls.add(call.method);
      return {'state': 'idle'};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        AndroidRecordingDevice.channel,
        null,
      ),
    );

    await tester.runAsync(() async {
      final parent = await repository.save(
        RecordDraft(
          id: 'original-draft',
          scope: 'original',
          kind: DraftKind.create,
          entryId: 'original',
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 11, 11),
          title: '合成手札',
          body: '原手札正文。',
          allowAi: false,
        ),
      );
      await repository.recordings.create(
        'interrupted',
        audioDraft('interrupted', parent: parent),
      );
      await writeTestWav(
        repository.recordings.sessionPath('interrupted'),
        staleHeader: true,
      );
      await repository.recordings.create('unrelated', audioDraft('unrelated'));
      await writeTestWav(repository.recordings.sessionPath('unrelated'));
      await repository.close();
      repository = await openRepository();
    });

    await openCapture(tester);
    await waitFor(tester, find.text('2 份待处理的本机草稿'));
    expect(nativeCalls, isEmpty);
    await tap(tester, find.text('继续原音草稿'));
    await waitFor(tester, find.text('本机原音草稿'));
    expect(find.text('新记录原音'), findsOneWidget);
    await tap(tester, find.text('卡片语音补充'));
    final review = find.byType(RecordingDraftReview);
    await waitFor(tester, review);
    final selected = tester.widget<RecordingDraftReview>(review).draft;
    expect(selected.id, 'interrupted');
    expect(selected.status, 'interrupted');
    expect(selected.durationMs, 1000);
    expect(selected.record.targetId, 'original');
    expect(nativeCalls, ['status']);
    expect(
      await tester.runAsync(
        () => repository.recordings.forEntry('entry-interrupted'),
      ),
      isEmpty,
    );

    await tap(tester, find.text('只保存原音'));
    await waitFor(tester, find.text('随手记'));
    await tester.runAsync(() async {
      final saved = await repository.get('entry-interrupted');
      expect(saved.parentId, 'original');
      expect(
        (await repository.recordings.forEntry(saved.id)).single.id,
        selected.id,
      );
      expect((await repository.recordings.pending()).single.id, 'unrelated');
      expect(await repository.listDrafts(), isEmpty);
    });
    expect(nativeCalls, ['status']);
  });
}
