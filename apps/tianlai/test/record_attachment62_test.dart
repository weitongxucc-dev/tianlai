import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_editor.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.yanzhen.tianlai/attachments');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  const link = 'https://example.test/pond';
  late Directory temp;
  late RecordRepository repo;
  late File photo;
  late String oldId;

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${temp.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('record-attachment62-');
    addTearDown(() async {
      try {
        await temp.delete(recursive: true);
      } on PathAccessException {
        // Windows 释放照片预览的文件句柄可能略晚于页面关闭。
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await temp.delete(recursive: true);
      }
    });
    await open();
    addTearDown(() => repo.close());
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      imageCache.clear();
      imageCache.clearLiveImages();
    });
    final dir = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    photo = await File('${dir.path}/leaf.png').writeAsBytes(png);
    oldId = (await repo.attachments.addLink(link)).id;
    for (final child in [false, true]) {
      final id = child ? 'note' : 'root';
      await repo.save(
        RecordDraft(
          id: 'seed-$id',
          scope: 'seed-$id',
          kind: child ? DraftKind.append : DraftKind.create,
          entryId: id,
          targetId: child ? 'root' : null,
          baseRevision: null,
          occurredAt: DateTime(2026, 6, child ? 2 : 1),
          body: child ? '新叶' : '池塘',
          attachmentIds: [if (child) oldId],
        ),
      );
    }
  });

  Future<void> waitFor(WidgetTester tester, Finder target) async {
    for (var i = 0; i < 80 && target.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 35));
    }
    expect(target, findsOneWidget);
    await tester.pumpAndSettle();
  }

  Future<void> edit(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(540, 1650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RecordDetail(repository: repo, entryId: 'root'),
      ),
    );
    await waitFor(tester, find.text(link));
    await tester.tap(find.byTooltip('编辑补充'));
    await waitFor(tester, find.byType(RecordEditor));
    await waitFor(tester, find.text(link));
  }

  testWidgets('编辑补充时取消选图不改内容，保存后立即能打开新原图，重开关联不变', (tester) async {
    var picks = 0;
    String? opened;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open') {
        opened = call.arguments['path'] as String;
        return true;
      }
      expect(call.method, 'pick');
      if (++picks == 1) return null;
      return {
        'id': 'leaf',
        'kind': 'image',
        'mime': 'image/png',
        'displayName': '嫩叶.png',
        'path': photo.path,
        'bytes': png.length,
        'sha256': 'synthetic',
        'width': 1,
        'height': 1,
        'durationMs': 0,
      };
    });
    await edit(tester);
    final add = find.byKey(const Key('add-image-attachment'));
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text(link), findsOneWidget);
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
    await tester.tap(add);
    await waitFor(tester, find.text('嫩叶.png'));
    await tester.tap(find.byTooltip('保存记录'));
    await waitFor(tester, find.byTooltip('编辑补充'));
    await tester.runAsync(() async {
      final saved = await repo.attachments.forEntry('note');
      expect(saved.map((m) => m.id), [oldId, 'leaf']);
      expect(await repo.attachments.forEntry('root'), isEmpty);
    });
    await waitFor(tester, find.text('嫩叶.png'));
    await waitFor(
      tester,
      find.descendant(
        of: find.byType(EntryAttachments),
        matching: find.byWidgetPredicate(
          (widget) => widget is RawImage && widget.image != null,
        ),
      ),
    );
    await tester.tap(find.text('嫩叶.png'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      final album = await repo.album.addPhoto(
        mediaId: 'leaf',
        capturedAt: DateTime(2026, 6, 2),
      );
      await repo.close();
      await open();
      final linked = (await repo.album.linkedEntries(album.id)).single;
      expect(
        (linked.id, linked.parentId, linked.revision),
        ('note', 'root', 2),
      );
      final saved = await repo.attachments.forEntry(linked.id);
      expect(saved.map((m) => m.id), [oldId, 'leaf']);
      expect(opened, saved.last.path);
      expect(await File(opened!).readAsBytes(), png);
      expect((await repo.get('root')).revision, 1);
      expect(await repo.listDrafts(), isEmpty);
    });
  });

  testWidgets('附件写入失败时不显示内部报错，保留编辑内容，重试只保存一版', (tester) async {
    await edit(tester);
    await tester.enterText(find.byKey(const Key('record-body')), '补充了第二个链接');
    await tester.tap(find.byKey(const Key('add-link-attachment')));
    await tester.pumpAndSettle();
    const added = 'https://example.test/leaf';
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      added,
    );
    await tester.tap(find.text('添加'));
    await waitFor(tester, find.text(added));
    await tester.runAsync(
      () => repo.database.execute(
        """CREATE TEMP TRIGGER interrupt_link BEFORE INSERT ON entry_media
         BEGIN SELECT RAISE(ABORT, 'synthetic_write_failure'); END""",
      ),
    );
    await tester.tap(find.byTooltip('保存记录'));
    await waitFor(tester, find.byType(SnackBar));
    expect(find.textContaining('内容还在编辑页'), findsOneWidget);
    expect(find.textContaining('synthetic_write_failure'), findsNothing);
    expect(find.textContaining('entry_media'), findsNothing);
    expect(find.text('补充了第二个链接'), findsOneWidget);
    await tester.runAsync(() async {
      final draft = (await repo.readDraft('edit:note'))!;
      expect(draft.attachmentIds, hasLength(1));
      expect(draft.body, '补充了第二个链接');
      expect(
        (await repo.attachments.forIds(draft.attachmentIds)).single.label,
        added,
      );
      expect((await repo.get('note')).revision, 1);
      expect((await repo.attachments.forEntry('note')).single.id, oldId);
      await repo.database.execute('DROP TRIGGER interrupt_link');
    });
    await tester.tap(find.byTooltip('保存记录'));
    await waitFor(tester, find.byTooltip('编辑补充'));
    await waitFor(tester, find.text(added));
    expect(find.text('已保存在本机'), findsOneWidget);
    expect(find.textContaining('内容还在编辑页'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await repo.close();
      await open();
      final note = (await repo.additions('root')).single;
      expect((note.id, note.body, note.revision), ('note', '补充了第二个链接', 2));
      expect((await repo.attachments.forEntry(note.id)).map((m) => m.label), [
        link,
        added,
      ]);
      expect(await repo.attachments.forEntry('root'), isEmpty);
      expect(await repo.listDrafts(), isEmpty);
    });
  });
}
