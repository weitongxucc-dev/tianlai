import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_editor.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/records_screen.dart';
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
    temporary = await Directory.systemTemp.createTemp('tianlai-editor-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });
  testWidgets(
    'list and detail refresh after a committed record without asynchronous setState',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: RecordsScreen(repository: repository),
        ),
      );
      await tester.runAsync(repository.list);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('first-record')), findsOneWidget);
      await tester.runAsync(() async {
        await repository.save(
          RecordDraft(
            id: 'list-operation',
            scope: 'list-test',
            kind: DraftKind.create,
            entryId: 'list-entry',
            targetId: null,
            baseRevision: null,
            occurredAt: DateTime.now(),
            title: '列表刷新测试',
            body: '已提交的正文',
          ),
        );
        await repository.list();
      });
      await waitFor(tester, find.text('列表刷新测试'));
      await tester.pumpAndSettle();
      expect(find.text('列表刷新测试'), findsOneWidget);
      await tester.tap(find.text('列表刷新测试'));
      await tester.runAsync(() async {
        await repository.get('list-entry');
        await repository.additions('list-entry');
      });
      await waitFor(tester, find.byKey(const Key('append-record')));
      await tester.pumpAndSettle();
      expect(find.text('已提交的正文'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('编辑旧补充时保留已有链接，新链接在保存后仍归属于该补充', (tester) async {
    final date = DateTime(2026, 11, 29);
    final parent = await repository.save(
      RecordDraft(
        id: 'create-parent',
        scope: 'parent',
        kind: DraftKind.create,
        entryId: 'parent',
        targetId: null,
        baseRevision: null,
        occurredAt: date,
        body: '主记录',
      ),
    );
    final oldLink = await repository.attachments.addLink(
      'https://example.test/original',
    );
    final child = await repository.save(
      RecordDraft(
        id: 'create-child',
        scope: 'child',
        kind: DraftKind.append,
        entryId: 'child',
        targetId: parent.id,
        baseRevision: null,
        occurredAt: date,
        attachmentIds: [oldLink.id],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  openRecordEditor(context, repository, entry: child),
              child: const Text('编辑补充'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('编辑补充'));
    await waitFor(tester, find.text(oldLink.label));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-link-attachment')));
    await tester.pumpAndSettle();
    const newUrl = 'https://example.test/new';
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      newUrl,
    );
    await tester.tap(find.text('添加'));
    await waitFor(tester, find.text(newUrl));
    expect(find.text(oldLink.label), findsOneWidget);
    await tester.tap(find.byTooltip('保存记录'));
    await waitFor(tester, find.text('编辑补充'));
    await tester.pumpAndSettle();
    final links = await repository.attachments.forEntry(child.id);
    expect(links.map((link) => link.label), [oldLink.label, newUrl]);
    expect(await repository.attachments.forEntry(parent.id), isEmpty);
    expect((await repository.get(child.id)).revision, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('editor persists independent policy controls and Chinese text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openRecordEditor(context, repository),
              child: const Text('打开编辑器'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('打开编辑器'));
      await repository.readDraft('new:independent');
    });
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('record-body')), '真实落盘的测试文字');
    await tester.drag(find.byType(ListView).first, const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('future-policy')));
    await tester.runAsync(() async {
      await repository.readDraft('new:independent');
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('保存记录'));
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 50; attempt++) {
        if ((await repository.list()).isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    final entries = await tester.runAsync(repository.list);
    expect(entries, hasLength(1));
    expect(entries!.single.body, '真实落盘的测试文字');
    expect(entries.single.forXiaotong, isFalse);
    expect(entries.single.allowAi, isTrue);
    expect(await tester.runAsync(repository.listDrafts), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'recovered draft keeps captured song and unpublished policy visible',
    (tester) async {
      final content = RecordDraft(
        id: 'draft',
        scope: 'new:song-one',
        kind: DraftKind.create,
        entryId: 'entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 11, 11),
        body: '恢复中的文字',
        forXiaotong: true,
        allowAi: false,
        song: const SongSnapshot(
          id: 'song-one',
          title: '最初的歌曲',
          artist: '测试作者',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: RecordEditor(
            repository: repository,
            initial: content,
            recovered: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('已恢复草稿'), findsOneWidget);
      expect(find.text('恢复中的文字'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('最初的歌曲 · 测试作者'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('最初的歌曲 · 测试作者'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('ai-policy')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester.widget<SwitchListTile>(find.byKey(const Key('ai-policy'))).value,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('播放器内的歌曲记录面板在窄小空间里不溢出，也不叠 FAB', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        // 小米 15（520dpi，系统字号 0.9）上播放器页面给嵌入面板的实际尺寸。
        data: const MediaQueryData(
          size: Size(329, 332),
          textScaler: TextScaler.linear(0.9),
        ),
        child: MaterialApp(
          theme: buildTheme(),
          home: Center(
            child: SizedBox(
              width: 329,
              height: 332,
              child: RecordsScreen(
                repository: repository,
                song: const SongSnapshot(
                  id: 'song-embedded',
                  title: '嵌入测试歌曲',
                  artist: '测试作者',
                ),
                onShowAll: () {},
                embedded: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(repository.list);
    await tester.pumpAndSettle();
    // 播放器页顶部已有歌名与返回，内嵌面板不再叠 AppBar 和歌名。
    expect(find.text('歌曲记录'), findsNothing);
    expect(find.text('嵌入测试歌曲 · 测试作者'), findsNothing);
    expect(find.byKey(const Key('new-record')), findsNothing);
    expect(find.byKey(const Key('record-calendar')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('独立记录页保留新记录 FAB', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RecordsScreen(repository: repository),
      ),
    );
    await tester.runAsync(repository.list);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-record')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
