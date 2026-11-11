import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/records_screen.dart';
import 'package:tianlai/ui/app_theme.dart';

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  expect(finder, findsWidgets);
}

Future<void> waitForEditorClosed(WidgetTester tester) async {
  final editor = find.byKey(const Key('record-body'));
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (editor.evaluate().isEmpty) return;
  }
  expect(editor, findsNothing);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets(
    'native SQLite record, addition, revision, independent policies and reopen',
    (tester) async {
      final directory = await getApplicationSupportDirectory();
      final databasePath = path.join(
        directory.path,
        'foundation-acceptance-${DateTime.now().microsecondsSinceEpoch}.sqlite',
      );
      var repository = await RecordRepository.open(databasePath);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: RecordsScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('first-record')));
      await waitFor(tester, find.byKey(const Key('record-body')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('record-title')), '模拟器记录验收');
      await tester.enterText(
        find.byKey(const Key('record-body')),
        '这是隔离测试文字，验证真实 Android SQLite 落盘。',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('future-policy')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('future-policy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('保存记录'));
      await waitForEditorClosed(tester);
      await waitFor(tester, find.byKey(const Key('append-record')));
      await tester.pumpAndSettle();
      expect(find.text('模拟器记录验收'), findsOneWidget);
      expect(find.text('私密 · 仅自己'), findsOneWidget);
      await tester.tap(find.byKey(const Key('append-record')));
      await waitFor(tester, find.byKey(const Key('record-body')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('record-body')),
        '后来补充：父子关系必须保持。',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('保存记录'));
      await waitForEditorClosed(tester);
      await waitFor(tester, find.text('后来补充：父子关系必须保持。'));
      await tester.pumpAndSettle();
      expect(find.text('后来补充：父子关系必须保持。'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byTooltip('编辑主记录'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('编辑主记录'));
      await waitFor(tester, find.byKey(const Key('record-body')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('record-body')),
        '这是第二版，原始版本仍然保留。',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('ai-policy')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('ai-policy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('保存记录'));
      await waitForEditorClosed(tester);
      await waitFor(tester, find.text('这是第二版，原始版本仍然保留。'));
      await tester.pumpAndSettle();
      final root = (await repository.list()).single;
      final addition = (await repository.additions(root.id)).single;
      expect(root.revision, 2);
      expect(root.forXiaotong, isFalse);
      expect(root.allowAi, isFalse);
      expect(addition.parentId, root.id);
      expect(
        (await repository.history(root.id)).last.body,
        '这是隔离测试文字，验证真实 Android SQLite 落盘。',
      );
      const song = SongSnapshot(
        id: 'native-synthetic-track',
        title: '隔离音频快照',
        artist: '测试',
      );
      final captured = RecordDraft(
        id: 'native-snapshot-operation',
        scope: 'native-snapshot',
        kind: DraftKind.create,
        entryId: 'native-song-record',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: '歌曲关联测试',
        song: song,
      );
      await repository.save(captured);
      await repository.save(captured);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await repository.close();
      repository = await RecordRepository.open(databasePath);
      expect(await repository.list(), hasLength(2));
      expect((await repository.get(root.id)).body, '这是第二版，原始版本仍然保留。');
      expect((await repository.additions(root.id)).single.parentId, root.id);
      expect(
        (await repository.get('native-song-record')).song!.toJson(),
        song.toJson(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: RecordsScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('模拟器记录验收'));
      await tester.pumpAndSettle();
      await binding.convertFlutterSurfaceToImage();
      await tester.pumpAndSettle();
      await binding.takeScreenshot('android-record-detail');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await repository.close();
      await File(databasePath).delete();
    },
  );
}
