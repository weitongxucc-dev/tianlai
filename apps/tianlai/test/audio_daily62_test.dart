import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/voice/voice_screen.dart';

import 'recording_draft_review_test.dart' show seedDraft, waitFor;

void main() {
  sqfliteFfiInit();
  late Directory root;
  late RecordRepository repo;
  late File original;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('voice62-');
    Future<RecordRepository> open() => RecordRepository.open(
      '${root.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    repo = await open();
    final draft = await seedDraft(repo, id: 'local', allowAi: false);
    await repo.save(draft.record);
    original = File(draft.segments.single.path);
    await repo.close();
    repo = await open();
  });

  tearDown(() async {
    await repo.close();
    await root.delete(recursive: true);
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: VoiceScreen(repository: repo),
      ),
    );
    await waitFor(tester, find.byType(ExpansionTile));
  }

  testWidgets('只保存原音且未授权 AI 的录音重开后有名称、日期和时长', (tester) async {
    await show(tester);
    final tile = find.byType(ExpansionTile);
    expect(
      find.descendant(of: tile, matching: find.text('一段原音')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tile,
        matching: find.textContaining('2026年11月29日 20:00'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.textContaining('00:01')),
      findsOneWidget,
    );
  });

  testWidgets('原音缺失时保留记录，原件恢复后在同一处重试并回听', (tester) async {
    const channel = MethodChannel('app.yanzhen.tianlai/original_audio');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      final args = call.arguments as Map;
      if (call.method == 'load') expect(args['paths'], [original.path]);
      return {
        'id': args['id'],
        'state': switch (call.method) {
          'load' => 'ready',
          'play' => 'playing',
          'pause' => 'paused',
          _ => 'closed',
        },
        'playing': call.method == 'play',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final bytes = await tester.runAsync(original.readAsBytes);
    await tester.runAsync(() => original.delete());
    await show(tester);
    await tester.tap(find.byType(ExpansionTile));
    final retry = find.text('重试');
    await waitFor(tester, retry);
    await tester.pumpAndSettle();
    expect(find.byTooltip('回听原音'), findsNothing);
    expect(find.textContaining('原音文件'), findsOneWidget);
    expect(find.textContaining(root.path), findsNothing);
    expect(calls, isEmpty);
    await tester.runAsync(() => original.writeAsBytes(bytes!, flush: true));
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await waitFor(tester, find.byTooltip('回听原音'));
    expect(retry, findsNothing);
    await tester.ensureVisible(find.byTooltip('回听原音'));
    await tester.tap(find.byTooltip('回听原音'));
    await tester.pump();
    expect(calls, containsAllInOrder(['load', 'play']));
    await tester.tap(find.byTooltip('暂停原音'));
    await tester.pump();
    expect(calls, contains('pause'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
