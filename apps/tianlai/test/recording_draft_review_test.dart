import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/recording/recording_screen.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

Future<void> writeReviewWav(String directory) async {
  final payload = 32000;
  final bytes = Uint8List(44 + payload);
  final header = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, utf8.encode('RIFF'));
  header.setUint32(4, payload + 36, Endian.little);
  bytes.setRange(8, 16, utf8.encode('WAVEfmt '));
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 16000, Endian.little);
  header.setUint32(28, 32000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, utf8.encode('data'));
  header.setUint32(40, payload, Endian.little);
  for (var offset = 44; offset < bytes.length; offset += 2) {
    header.setInt16(offset, 1200, Endian.little);
  }
  await Directory(directory).create(recursive: true);
  await File(
    path.join(directory, 'segment-000000.wav'),
  ).writeAsBytes(bytes, flush: true);
}

Future<RecordingDraft> seedDraft(
  RecordRepository repository, {
  required String id,
  SongSnapshot? song,
  String? original,
  String? pending,
  bool allowAi = true,
  String? transcriptionStatus,
  String? polishStatus,
  String? polishError,
}) async {
  final record = RecordDraft(
    id: 'audio-$id',
    scope: 'audio:$id',
    kind: DraftKind.create,
    entryId: 'entry-$id',
    targetId: null,
    baseRevision: null,
    occurredAt: DateTime(2026, 11, 29, 20),
    allowAi: allowAi,
    song: song,
    recordingIds: [id],
  );
  await repository.recordings.create(id, record);
  await writeReviewWav(repository.recordings.sessionPath(id));
  final draft = await repository.recordings.reconcile(id, processEnded: true);
  final json = <String, Object?>{
    ...record.toJson(),
    ...?(original == null ? null : {'originalText': original}),
    ...?(pending == null ? null : {'pendingPolish': pending}),
    ...?(transcriptionStatus == null
        ? null
        : {'transcriptionStatus': transcriptionStatus}),
    ...?(polishStatus == null ? null : {'polishStatus': polishStatus}),
    ...?(polishError == null ? null : {'polishError': polishError}),
  };
  await repository.database.update(
    'recording_drafts',
    {'record_json': jsonEncode(json)},
    where: 'id = ?',
    whereArgs: [id],
  );
  return repository.recordings.get(draft.id);
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 120; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-draft-review-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<void> openReview(WidgetTester tester, RecordingDraft draft) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RecordingDraftReview(repository: repository, draft: draft),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('录音草稿与润色对照'), findsOneWidget);
  }

  testWidgets('重开资料库后，待确认的录音可以直接保存原音并恢复歌曲时间点', (tester) async {
    await tester.runAsync(() async {
      await seedDraft(
        repository,
        id: 'anchor',
        song: const SongSnapshot(
          id: 'song-a',
          title: '海岸线',
          artist: '',
          positionMs: 86000,
        ),
      );
      await repository.close();
      repository = await RecordRepository.open(
        path.join(temporary.path, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
    });
    final recovered = (await tester.runAsync(
      () => repository.recordings.pending(),
    ))!.single;
    await openReview(tester, recovered);
    final action = find.text('只保存原音');
    await tester.ensureVisible(action);
    await tester.tap(action);
    for (var attempt = 0; attempt < 50; attempt++) {
      await tester.pump();
      final rows = await tester.runAsync(
        () => repository.list(songId: 'song-a'),
      );
      if (rows!.isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    final saved = (await tester.runAsync(
      () => repository.get('entry-anchor'),
    ))!;
    expect(saved.song!.positionMs, 86000);
    expect(saved.body, isEmpty);
    await tester.runAsync(() async {
      expect((await repository.save(recovered.record)).id, saved.id);
      expect(await repository.list(songId: 'song-a'), hasLength(1));
      expect(
        (await repository.recordings.forEntry(saved.id)).single.segments,
        isNotEmpty,
      );
    });
  });

  testWidgets('390dp 显示真实原音、原始转写和待确认润色，采用原文保存并保留音频', (tester) async {
    final draft = (await tester.runAsync(
      () => seedDraft(
        repository,
        id: 'review-original',
        original: '湖边走了一圈。',
        pending: '晚饭后沿湖散步。',
      ),
    ))!;
    await openReview(tester, draft);
    expect(
      find.byKey(const ValueKey('play-original-review-original')),
      findsOneWidget,
    );
    expect(find.text('湖边走了一圈。'), findsOneWidget);
    expect(find.text('晚饭后沿湖散步。'), findsOneWidget);
    expect(find.text('仅保存原文'), findsOneWidget);
    expect(find.text('采用润色并保存'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final saveOriginal = find.widgetWithText(TextButton, '仅保存原文');
    await tester.ensureVisible(saveOriginal);
    expect(tester.widget<TextButton>(saveOriginal).onPressed, isNotNull);
    await tester.tap(saveOriginal);
    for (var attempt = 0; attempt < 50; attempt++) {
      final rows = await tester.runAsync(
        () => repository.database.query('entries'),
      );
      if (rows?.isNotEmpty == true) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    final saved = (await tester.runAsync(
      () => repository.get('entry-review-original'),
    ))!;
    expect(saved.body, '湖边走了一圈。');
    expect(
      (await tester.runAsync(
        () => repository.recordings.forEntry(saved.id),
      ))!.single.segments,
      isNotEmpty,
    );
    expect(
      (await tester.runAsync(() => repository.recordings.pending()))!,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧草稿中的设备路径和内部报错不出现在原音核对页', (tester) async {
    final draft = (await tester.runAsync(() async {
      final seeded = await seedDraft(
        repository,
        id: 'review-error',
        original: '原文保留',
        polishStatus: 'failed',
        polishError: 'FormatException: /private/audio.wav',
      );
      await repository.recordings.setStatus(
        seeded.id,
        'interrupted',
        'PlatformException: /private/secret.wav',
      );
      return repository.recordings.get(seeded.id);
    }))!;
    await openReview(tester, draft);
    await waitFor(tester, find.text('这次没能完成润色，可以先保存原音。'));
    expect(find.textContaining('/private'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining('请回听确认内容是否完整'), findsOneWidget);
    expect(find.text('原文保留'), findsOneWidget);
  });

  testWidgets('采用润色并保存写入待确认版本，模型失败状态明确且不发起请求', (tester) async {
    final draft = (await tester.runAsync(
      () => seedDraft(
        repository,
        id: 'review-polish',
        original: '原始说法。',
        pending: '整理后的说法。',
        polishStatus: 'failed',
        polishError: '本机模型不可用',
      ),
    ))!;
    await openReview(tester, draft);
    expect(find.text('这次没能完成润色，可以先保存原音。'), findsOneWidget);
    expect(find.textContaining('本机模型不可用'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '采用润色并保存'));
    for (var attempt = 0; attempt < 50; attempt++) {
      final rows = await tester.runAsync(
        () => repository.database.query('entries'),
      );
      if (rows?.isNotEmpty == true) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    final saved = (await tester.runAsync(
      () => repository.get('entry-review-polish'),
    ))!;
    expect(saved.body, '整理后的说法。');
    expect(
      (await tester.runAsync(
        () => repository.recordings.forEntry('entry-review-polish'),
      ))!.single.segments,
      isNotEmpty,
    );
  });

  testWidgets('AI 权限撤回时隐藏旧文本，原音仍可回听且动作不可用', (tester) async {
    final draft = (await tester.runAsync(
      () => seedDraft(
        repository,
        id: 'review-revoked',
        original: '不应显示的原始转写。',
        pending: '不应显示的润色版本。',
        allowAi: false,
      ),
    ))!;
    await openReview(tester, draft);
    expect(find.textContaining('AI 参考权限已撤回'), findsOneWidget);
    expect(find.text('不应显示的原始转写。'), findsNothing);
    expect(find.text('不应显示的润色版本。'), findsNothing);
    expect(
      find.byKey(const ValueKey('play-original-review-revoked')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '仅保存原文'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '采用润色并保存'))
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
}
