import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/share/share_inbox.dart';

class FakeShareInboxSource implements ShareInboxSource {
  final List<Object?> pending = [];
  final List<String> acknowledged = [];

  @override
  Future<List<Object?>> takePending() async => List<Object?>.from(pending);

  @override
  Future<void> acknowledge(String batchId) async {
    acknowledged.add(batchId);
    pending.removeWhere((item) => item is Map && item['id'] == batchId);
  }

  @override
  void listen(FutureOr<void> Function() onShare) {}

  @override
  void stopListening() {}
}

Map<String, Object?> batch({
  String id = 'share-1',
  String text = '',
  List<Map<String, Object?>> media = const [],
  List<String> errors = const [],
  int? receivedAt,
}) => {
  'id': id,
  'action': 'android.intent.action.SEND',
  'mimeType': 'text/plain',
  'text': text,
  'subject': null,
  'media': media,
  'errors': errors,
  'receivedAt': ?receivedAt,
};

Map<String, Object?> media({
  required String id,
  required String filePath,
  required String kind,
  required String mime,
  String displayName = '分享附件',
  int width = 0,
  int height = 0,
  int durationMs = 0,
}) => {
  'id': id,
  'path': filePath,
  'kind': kind,
  'mime': mime,
  'displayName': displayName,
  'bytes': 1,
  'sha256': '',
  'width': width,
  'height': height,
  'durationMs': durationMs,
};

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-share-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test('uses the share time for the draft when processed later', () async {
    final sharedAt = DateTime(2026, 11, 15, 23, 50);
    final source = FakeShareInboxSource()
      ..pending.add(
        batch(text: '跨天分享', receivedAt: sharedAt.millisecondsSinceEpoch),
      );
    final drafts = <RecordDraft>[];
    final controller = ShareInboxController(
      repository: repository,
      source: source,
      onDraft: drafts.add,
      onFailure: (message) => fail(message),
    );
    addTearDown(controller.dispose);
    await controller.processPending();

    expect(drafts.single.occurredAt, sharedAt);
  });

  test('text and URL become one raw local create draft', () async {
    const raw = 'https://example.test/note?a=1\n原始换行与链接都保留';
    final source = FakeShareInboxSource()..pending.add(batch(text: raw));
    final drafts = <RecordDraft>[];
    final failures = <String>[];
    final controller = ShareInboxController(
      repository: repository,
      source: source,
      onDraft: drafts.add,
      onFailure: failures.add,
    );
    addTearDown(controller.dispose);

    await controller.processPending();

    expect(failures, isEmpty);
    expect(drafts, hasLength(1));
    final stored = (await repository.listDrafts()).single;
    expect(stored.id, drafts.single.id);
    expect(stored.kind, DraftKind.create);
    expect(stored.scope, 'share:share-1');
    expect(stored.body, raw);
    expect(stored.attachmentIds, isEmpty);
    expect(stored.forXiaotong, isTrue);
    expect(stored.allowAi, isTrue);
    expect(source.acknowledged, ['share-1']);
  });

  test(
    'shared image, audio and application files become attachment draft',
    () async {
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      Future<String> write(String name, List<int> bytes) async {
        final file = File(path.join(originals.path, name));
        await file.writeAsBytes(bytes);
        return file.path;
      }

      final imagePath = await write('shared-image.png', List<int>.filled(8, 1));
      final audioPath = await write('shared-audio.mp3', List<int>.filled(9, 2));
      final filePath = await write('shared-doc.pdf', List<int>.filled(10, 3));
      final source = FakeShareInboxSource()
        ..pending.add(
          batch(
            id: 'share-media',
            text: '分享照片时写的一句话',
            media: [
              media(
                id: 'media-image',
                filePath: imagePath,
                kind: 'image',
                mime: 'image/png',
                displayName: '照片.png',
                width: 2,
                height: 3,
              ),
              media(
                id: 'media-audio',
                filePath: audioPath,
                kind: 'audio',
                mime: 'audio/mpeg',
                displayName: '录音.mp3',
                durationMs: 1200,
              ),
              media(
                id: 'media-file',
                filePath: filePath,
                kind: 'file',
                mime: 'application/pdf',
                displayName: '文档.pdf',
              ),
            ],
          ),
        );
      final drafts = <RecordDraft>[];
      final failures = <String>[];
      final controller = ShareInboxController(
        repository: repository,
        source: source,
        onDraft: drafts.add,
        onFailure: failures.add,
      );
      addTearDown(controller.dispose);

      await controller.processPending();

      expect(failures, isEmpty);
      final draft = (await repository.listDrafts()).single;
      expect(draft.body, '分享照片时写的一句话');
      expect(draft.attachmentIds, ['media-image', 'media-audio', 'media-file']);
      expect(
        (await repository.attachments.get('media-image')).kind,
        AttachmentKind.image,
      );
      expect(
        (await repository.attachments.get('media-audio')).kind,
        AttachmentKind.audio,
      );
      expect(
        (await repository.attachments.get('media-file')).kind,
        AttachmentKind.file,
      );
      expect(await File(imagePath).exists(), isTrue);
      expect(await File(audioPath).exists(), isTrue);
      expect(await File(filePath).exists(), isTrue);
      expect(source.acknowledged, ['share-media']);
    },
  );

  test(
    'the same share batch only creates one draft and reuses attachments',
    () async {
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final file = File(path.join(originals.path, 'retry.png'));
      await file.writeAsBytes(List<int>.filled(6, 4));
      final payload = batch(
        id: 'share-retry',
        text: '同一批分享',
        media: [
          media(
            id: 'media-retry',
            filePath: file.path,
            kind: 'image',
            mime: 'image/png',
            displayName: 'retry.png',
            width: 1,
            height: 1,
          ),
        ],
      );
      final source = FakeShareInboxSource()..pending.add(payload);
      final drafts = <RecordDraft>[];
      final failures = <String>[];
      final controller = ShareInboxController(
        repository: repository,
        source: source,
        onDraft: drafts.add,
        onFailure: failures.add,
      );
      addTearDown(controller.dispose);

      await controller.processPending();
      source.pending.add(payload);
      await controller.processPending();

      expect(failures, isEmpty);
      expect(drafts, hasLength(1));
      expect(await repository.listDrafts(), hasLength(1));
      expect(source.acknowledged, ['share-retry', 'share-retry']);
      final rows = await repository.database.rawQuery(
        'SELECT COUNT(*) AS count FROM media_originals WHERE id = ?',
        ['media-retry'],
      );
      expect(rows.single['count'], 1);
    },
  );

  test(
    'unsupported shared media reports failure without creating a draft',
    () async {
      final source = FakeShareInboxSource()
        ..pending.add(
          batch(
            id: 'share-bad',
            media: [
              {
                'id': 'bad',
                'path': '',
                'kind': 'link',
                'mime': 'text/uri-list',
              },
            ],
          ),
        );
      final drafts = <RecordDraft>[];
      final failures = <String>[];
      final controller = ShareInboxController(
        repository: repository,
        source: source,
        onDraft: drafts.add,
        onFailure: failures.add,
      );
      addTearDown(controller.dispose);

      await controller.processPending();

      expect(drafts, isEmpty);
      expect(await repository.listDrafts(), isEmpty);
      expect(failures, hasLength(1));
      expect(failures.single, contains('可重新从来源 App 分享一次'));
      expect(source.acknowledged, ['share-bad']);
    },
  );

  test('malformed platform payload is reported and does not crash', () async {
    final source = FakeShareInboxSource()
      ..pending.add({'id': 'broken', 'media': 'not-a-list'});
    final drafts = <RecordDraft>[];
    final failures = <String>[];
    final controller = ShareInboxController(
      repository: repository,
      source: source,
      onDraft: drafts.add,
      onFailure: failures.add,
    );
    addTearDown(controller.dispose);

    await controller.processPending();

    expect(drafts, isEmpty);
    expect(failures.single, contains('分享内容无法识别'));
    expect(await repository.listDrafts(), isEmpty);
  });

  test('attachment mime rules accept shared audio and application files', () {
    expect(
      AttachmentStore.isSupportedMime('audio/mpeg', AttachmentKind.audio),
      isTrue,
    );
    expect(
      AttachmentStore.isSupportedMime('application/pdf', AttachmentKind.file),
      isTrue,
    );
    expect(
      AttachmentStore.isSupportedMime('text/html', AttachmentKind.file),
      isFalse,
    );
    expect(
      AttachmentStore.isSupportedMime('audio/mpeg', AttachmentKind.video),
      isFalse,
    );
  });
}
