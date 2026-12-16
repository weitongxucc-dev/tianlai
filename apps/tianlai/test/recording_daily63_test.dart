import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:tianlai/recording/recording_screen.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'recording_controller_test.dart' show TestDevice, TestPause;
import 'recording_draft_review_test.dart'
    show seedDraft, waitFor, writeReviewWav;

void main() {
  sqfliteFfiInit();
  late Directory temp;
  late RecordRepository repo;

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${temp.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('recording-daily63-');
    await open();
  });

  tearDown(() async {
    await repo.close();
    await temp.delete(recursive: true);
  });

  testWidgets('录音不匹配时不展示或覆盖另一份手札，转写失败的原音仍在', (tester) async {
    final first = (await tester.runAsync(
      () => seedDraft(repo, id: 'first', transcriptionStatus: 'failed'),
    ))!;
    final second = (await tester.runAsync(
      () => seedDraft(repo, id: 'second'),
    ))!;
    final mismatch = RecordDraft.fromJson({
      ...first.record.toJson(),
      'recordingIds': [second.id],
      'body': '另一份录音的笔记',
    });
    await tester.runAsync(() => repo.saveDraft(mismatch));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openRecording(context, repo, recovered: first),
              child: const Text('打开原音草稿'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开原音草稿'));
    await waitFor(tester, find.textContaining('录音和手札草稿不匹配'));
    expect(find.text(mismatch.body), findsNothing);
    expect(find.text('只保存原音'), findsNothing);
    await tester.runAsync(() async {
      expect(await repo.list(), isEmpty);
      expect((await repo.listDrafts()).single.body, mismatch.body);
      expect(await repo.recordings.pending(), hasLength(2));
    });
  });

  testWidgets('中断录音补写后，从原音草稿重开仍能确认文字、附件和权限，原音缺失可重试', (tester) async {
    const body = '桥下的水声，回来时又听了一次。';
    const link = 'https://example.test/bridge';
    final device = TestDevice();
    final controller = RecordingController(
      store: repo.recordings,
      device: device,
      pauseMusic: () async => TestPause(),
    );
    addTearDown(controller.dispose);
    await tester.runAsync(() async {
      await controller.initialize();
      await controller.start();
      final id = controller.draft!.id;
      await writeReviewWav(repo.recordings.sessionPath(id));
      await controller.change('interrupt');
      final audio = controller.draft!;
      expect(audio.status, 'interrupted');
      final attachment = await repo.attachments.addLink(link);
      final draft = audio.record
          .withContent(
            title: '桥边',
            body: body,
            forXiaotong: false,
            allowAi: false,
            occurredAt: DateTime(2026, 6, 5),
          )
          .withAttachments([attachment.id]);
      await repo.saveDraft(draft);
      await repo.close();
      await open();
      await repo.recordings.recover();
    });
    final recovered = (await tester.runAsync(repo.recordings.pending))!.single;
    final original = File(recovered.segments.single.path);
    final bytes = (await tester.runAsync(original.readAsBytes))!;
    await tester.binding.setSurfaceSize(const Size(430, 1250));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  openRecording(context, repo, recovered: recovered),
              child: const Text('打开原音草稿'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开原音草稿'));
    await waitFor(tester, find.text(body));
    await waitFor(tester, find.text(link));
    await tester.pumpAndSettle();
    expect(find.text('只保存原音'), findsNothing);
    expect(await tester.runAsync(repo.list), isEmpty);

    final hidden = await tester.runAsync(
      () => original.rename('${original.path}.away'),
    );
    await tester.tap(find.byTooltip('保存记录'));
    await waitFor(tester, find.textContaining('原音文件缺失'));
    expect(await tester.runAsync(repo.list), isEmpty);
    expect((await tester.runAsync(repo.listDrafts))!.single.body, body);
    await tester.runAsync(() => hidden!.rename(original.path));
    await tester.tap(find.byTooltip('保存记录'));
    await waitFor(tester, find.text('打开原音草稿'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await repo.close();
      await open();
      final saved = (await repo.list()).single;
      expect(saved.id, recovered.record.entryId);
      expect((saved.title, saved.body), ('桥边', body));
      expect(saved.occurredAt, DateTime(2026, 6, 5));
      expect((saved.forXiaotong, saved.allowAi), (false, false));
      expect((await repo.attachments.forEntry(saved.id)).single.label, link);
      final audio = (await repo.recordings.forEntry(saved.id)).single;
      expect(audio.id, recovered.id);
      expect(await File(audio.segments.single.path).readAsBytes(), bytes);
      expect(await repo.recordings.pending(), isEmpty);
      expect(await repo.listDrafts(), isEmpty);
      expect(device.actions, ['start', 'interrupt']);
    });
  });
}
