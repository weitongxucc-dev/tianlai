import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

RecordDraft attachmentDraft(
  String operation,
  String entry, {
  List<String> attachmentIds = const [],
  String? parent,
}) => RecordDraft(
  id: operation,
  scope: operation,
  kind: parent == null ? DraftKind.create : DraftKind.append,
  entryId: entry,
  targetId: parent,
  baseRevision: null,
  occurredAt: DateTime(2026, 11, 13),
  body: '附件闭环测试',
  attachmentIds: attachmentIds,
);

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-attachments-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test(
    'copied original and link survive draft reopen and commit atomically',
    () async {
      final source = File(path.join(temporary.path, 'outside.png'));
      final bytes = List<int>.filled(64, 7);
      await source.writeAsBytes(bytes);
      final originalDirectory = await repository.attachments.originalsDirectory
          .create(recursive: true);
      final copied = File(path.join(originalDirectory.path, 'image-id.png'));
      await source.copy(copied.path);
      final image = await repository.attachments.registerCopied(
        id: 'image-id',
        filePath: copied.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '合成图片.png',
        width: 1,
        height: 1,
        durationMs: 0,
      );
      final link = await repository.attachments.addLink(
        'https://example.test/story/1',
      );
      final draft = attachmentDraft(
        'create-with-attachments',
        'entry-with-attachments',
        attachmentIds: [image.id, link.id],
      );
      await repository.saveDraft(draft);
      await repository.close();
      repository = await RecordRepository.open(
        path.join(temporary.path, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      final recovered = (await repository.listDrafts()).single;
      expect(recovered.attachmentIds, [image.id, link.id]);
      expect(
        (await repository.attachments.get(image.id)).sha256,
        sha256.convert(bytes).toString(),
      );
      await source.delete();
      await repository.save(recovered);
      await repository.save(recovered);
      final saved = await repository.attachments.forEntry(
        'entry-with-attachments',
      );
      expect(saved.map((item) => item.id), [image.id, link.id]);
      expect(saved.last.sourceUri, 'https://example.test/story/1');
      expect(await repository.listDrafts(), isEmpty);
      expect(await File(image.path).exists(), isTrue);
    },
  );

  test('纯链接编辑可保存空正文，重试和重开保留既有与新增附件', () async {
    final first = await repository.attachments.addLink(
      'https://example.test/first',
    );
    final second = await repository.attachments.addLink(
      'https://example.test/second',
    );
    final create = RecordDraft(
      id: 'create-links',
      scope: 'links',
      kind: DraftKind.create,
      entryId: 'links',
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime(2026, 11, 29),
      attachmentIds: [first.id],
    );
    final entry = await repository.save(create);
    expect(entry.displayTitle, '链接');
    expect((await repository.list()).single.mediaDetail, first.sourceUri);
    RecordDraft edit(int revision, List<String> ids) => RecordDraft(
      id: 'edit-$revision',
      scope: 'links',
      kind: DraftKind.edit,
      entryId: entry.id,
      targetId: entry.id,
      baseRevision: revision,
      occurredAt: entry.occurredAt,
      attachmentIds: ids,
    );
    await repository.save(edit(1, []));
    final pending = edit(2, [second.id]);
    await repository.saveDraft(pending);
    await repository.close();
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    final recovered = (await repository.readDraft('links'))!;
    await repository.save(recovered);
    await repository.save(recovered);
    expect((await repository.attachments.forEntry(entry.id)).map((a) => a.id), [
      first.id,
      second.id,
    ]);
    expect((await repository.history(entry.id)).length, 3);
  });

  test('missing copied original keeps the draft and refuses success', () async {
    final originalDirectory = await repository.attachments.originalsDirectory
        .create(recursive: true);
    final copied = File(path.join(originalDirectory.path, 'missing.jpg'));
    await copied.writeAsBytes([1, 2, 3]);
    final image = await repository.attachments.registerCopied(
      id: 'missing-image',
      filePath: copied.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: 'missing.jpg',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    final draft = attachmentDraft(
      'missing-operation',
      'missing-entry',
      attachmentIds: [image.id],
    );
    await repository.saveDraft(draft);
    await copied.delete();
    await expectLater(repository.save(draft), throwsA(isA<RecordConflict>()));
    expect(await repository.readDraft(draft.scope), isNotNull);
    expect(await repository.list(), isEmpty);
    await copied.writeAsBytes([1, 2, 3]);
    final saved = await repository.save(draft);
    await copied.delete();
    expect((await repository.save(draft)).id, saved.id);
    expect(await repository.history(saved.id), hasLength(1));
  });

  test(
    'attachment target remains the parent when adding a card addition',
    () async {
      await repository.save(attachmentDraft('parent-op', 'parent-entry'));
      final link = await repository.attachments.addLink(
        'https://example.test/addition',
      );
      await repository.save(
        attachmentDraft(
          'addition-op',
          'addition-entry',
          parent: 'parent-entry',
          attachmentIds: [link.id],
        ),
      );
      final addition = (await repository.additions('parent-entry')).single;
      expect(addition.parentId, 'parent-entry');
      expect(
        (await repository.attachments.forEntry(addition.id)).single.sourceUri,
        'https://example.test/addition',
      );
    },
  );

  test(
    'multiple links and later attachment additions keep unique entry ordinals',
    () async {
      final first = await repository.attachments.addLink(
        'https://example.test/first',
      );
      final second = await repository.attachments.addLink(
        'https://example.test/second',
      );
      final initial = attachmentDraft(
        'ordinal-create',
        'ordinal-entry',
        attachmentIds: [first.id],
      );
      await repository.save(initial);
      await repository.save(
        RecordDraft(
          id: 'ordinal-edit',
          scope: 'ordinal-edit',
          kind: DraftKind.edit,
          entryId: 'ordinal-entry',
          targetId: 'ordinal-entry',
          baseRevision: 1,
          occurredAt: initial.occurredAt,
          body: initial.body,
          attachmentIds: [second.id],
        ),
      );
      expect(
        (await repository.attachments.forEntry(
          'ordinal-entry',
        )).map((item) => item.sourceUri),
        ['https://example.test/first', 'https://example.test/second'],
      );
    },
  );

  test('纯照片摘要显示照片类型，重启后保留原图关联与校验值', () async {
    final bytes = List<int>.generate(32, (index) => index + 1);
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final source = File(path.join(originals.path, 'photo-id.jpg'));
    await source.writeAsBytes(bytes);
    final photo = await repository.attachments.registerCopied(
      id: 'photo-id',
      filePath: source.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: '合成照片.jpg',
      width: 3,
      height: 2,
      durationMs: 0,
    );
    final record = await repository.save(
      RecordDraft(
        id: 'photo-operation',
        scope: 'photo-scope',
        kind: DraftKind.create,
        entryId: 'photo-entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 11, 29),
        attachmentIds: [photo.id],
      ),
    );
    expect(record.displayTitle, '照片');
    expect(record.mediaDetail, '合成照片.jpg');
    await repository.close();
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    final restored = (await repository.list()).single;
    expect(restored.primaryKind, 'image');
    expect(
      (await repository.attachments.forEntry(restored.id)).single.sha256,
      sha256.convert(bytes).toString(),
    );
  });
}
