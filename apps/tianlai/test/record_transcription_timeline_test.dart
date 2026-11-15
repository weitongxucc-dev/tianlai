import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump();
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
    temporary = await Directory.systemTemp.createTemp('tianlai-timeline-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<void> seed({String title = '转写时间轴'}) async {
    await repository.save(
      RecordDraft(
        id: 'timeline-operation-$title',
        scope: 'timeline-test',
        kind: DraftKind.create,
        entryId: 'entry-$title',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        title: title,
        body: '今天试着说一段。',
      ),
    );
  }

  Future<void> openDetail(WidgetTester tester, String entryId) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RecordDetail(repository: repository, entryId: entryId),
      ),
    );
    await waitFor(tester, find.text('原音与转写'));
    await tester.pumpAndSettle();
  }

  testWidgets('无原音时时间轴把原音标成当前阶段并给出下一步', (tester) async {
    await seed();
    await openDetail(tester, 'entry-转写时间轴');

    for (final stage in ['原音', '转写原文', '我的修正', '待确认润色', '已确认润色版']) {
      expect(find.text(stage), findsOneWidget, reason: stage);
    }
    expect(find.text('还没有原音'), findsOneWidget);
    expect(find.text('先按住录音留下原音，或直接在记录正文里写。'), findsOneWidget);
    // 没有原音时不给转写按钮，避免点了也失败。
    expect(find.text('转写原音'), findsNothing);
    expect(find.text('先有转写原文，再逐句修正。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('有转写与待确认润色时逐句分行并高亮当前阶段', (tester) async {
    await seed(title: '逐句时间轴');
    await tester.runAsync(
      () => repository.ai.saveText(
        'entry-逐句时间轴',
        original: '第一句原话。第二句原话！',
        corrected: '第一句改过的话。',
        pending: '润色后的第一句。',
      ),
    );
    await openDetail(tester, 'entry-逐句时间轴');

    // 逐句分行，方便按句阅读和修正。
    expect(find.text('第一句原话。'), findsOneWidget);
    expect(find.text('第二句原话！'), findsOneWidget);
    expect(find.text('润色后的第一句。'), findsOneWidget);
    // 当前阶段是待确认润色。
    expect(find.text('等你确认'), findsOneWidget);
    expect(find.text('确认写入润色版'), findsOneWidget);
    expect(find.text('已入库'), findsNothing);
    expect(find.text('还没有确认'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
