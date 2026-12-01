import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/local_sync.dart';

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-sync-');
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
    'same operation is idempotent and changed payload is rejected',
    () async {
      final first = await repository.sync.register(
        operationId: 'sync-create-1',
        entityType: 'entry',
        entityId: 'entry-1',
        kind: 'create',
        payload: '{"body":"first"}',
        localRevision: 1,
      );
      final retry = await repository.sync.register(
        operationId: 'sync-create-1',
        entityType: 'entry',
        entityId: 'entry-1',
        kind: 'create',
        payload: '{"body":"first"}',
        localRevision: 1,
      );
      expect(retry.operationId, first.operationId);
      await expectLater(
        repository.sync.register(
          operationId: 'sync-create-1',
          entityType: 'entry',
          entityId: 'entry-1',
          kind: 'create',
          payload: '{"body":"first"}',
          localRevision: 2,
        ),
        throwsA(isA<SyncOperationConflict>()),
      );
      expect(
        () => repository.sync.register(
          operationId: 'sync-create-1',
          entityType: 'entry',
          entityId: 'entry-1',
          kind: 'create',
          payload: '{"body":"changed"}',
          localRevision: 1,
        ),
        throwsA(isA<SyncOperationConflict>()),
      );
    },
  );

  test(
    'record save registers one operation and independent media status',
    () async {
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final source = File(path.join(originals.path, 'sync.png'))
        ..writeAsBytesSync([1, 2, 3]);
      final media = await repository.attachments.registerCopied(
        id: 'sync-image',
        filePath: source.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '同步照片.png',
        width: 2,
        height: 2,
        durationMs: 0,
      );
      await repository.save(
        RecordDraft(
          id: 'sync-record-operation',
          scope: 'sync-record',
          kind: DraftKind.create,
          entryId: 'sync-entry',
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 11, 15),
          body: '同步契约记录',
          attachmentIds: [media.id],
        ),
      );

      final operation = await repository.sync.get('sync-record-operation');
      final mediaState = await repository.sync.media(media.id);
      expect(operation?.status, SyncOperationStatus.pending);
      expect(operation?.localRevision, 1);
      expect(mediaState?.operationId, 'media-upload:${media.id}');
      expect(mediaState?.state, SyncMediaState.ready);
      expect(mediaState?.bytes, 3);
      expect(await repository.sync.pending(), hasLength(2));
    },
  );

  test(
    'tombstones and conflicts remain visible for later reconciliation',
    () async {
      final deleted = await repository.sync.markDeleted(
        operationId: 'sync-delete-1',
        entityType: 'entry',
        entityId: 'entry-deleted',
        payload: '{"id":"entry-deleted"}',
        baseRevision: 4,
      );
      expect(deleted.tombstone, isTrue);
      expect(deleted.kind, 'delete');

      final conflict = await repository.sync.recordConflict(
        operationId: deleted.operationId,
        entityType: deleted.entityType,
        entityId: deleted.entityId,
        localRevision: 4,
        remoteRevision: 5,
        localPayload: '{"deleted":true}',
        remotePayload: '{"body":"remote"}',
      );
      expect(conflict.status, 'open');
      expect((await repository.sync.conflicts()).single.remoteRevision, 5);
      expect(
        (await repository.sync.get(deleted.operationId))?.status,
        SyncOperationStatus.conflict,
      );
    },
  );
}
