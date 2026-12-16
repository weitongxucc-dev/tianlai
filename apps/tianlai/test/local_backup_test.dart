import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/album/album_stories.dart';
import 'package:tianlai/album/growth_book_export.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/conversation.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record_repository.dart';

RecordDraft recordDraft(
  String operation,
  String entry, {
  DraftKind kind = DraftKind.create,
  String? target,
  int? baseRevision,
  SongSnapshot? song,
  bool forXiaotong = true,
  bool allowAi = true,
  List<String> attachmentIds = const [],
  List<String> recordingIds = const [],
  String body = '备份闭环测试',
}) => RecordDraft(
  id: operation,
  scope: operation,
  kind: kind,
  entryId: entry,
  targetId: target,
  baseRevision: baseRevision,
  occurredAt: DateTime(2026, 11, 13),
  title: '备份记录',
  body: body,
  forXiaotong: forXiaotong,
  allowAi: allowAi,
  song: song,
  attachmentIds: attachmentIds,
  recordingIds: recordingIds,
);

Future<void> rewriteBackupSchema(
  File source,
  File target,
  int schemaVersion,
) async {
  final archive = ZipDecoder().decodeBytes(await source.readAsBytes());
  final dataEntry = archive.findFile('data.json')!;
  final data =
      jsonDecode(utf8.decode(dataEntry.content)) as Map<String, dynamic>;
  data['schemaVersion'] = schemaVersion;
  (data['tables'] as Map).removeWhere(
    (key, _) => key.toString().startsWith('life_'),
  );
  final dataBytes = utf8.encode(jsonEncode(data));

  final manifestEntry = archive.findFile('manifest.json')!;
  final manifest =
      jsonDecode(utf8.decode(manifestEntry.content)) as Map<String, dynamic>;
  manifest['schemaVersion'] = schemaVersion;
  manifest['dataSha256'] = sha256.convert(dataBytes).toString();
  final fileEntries = manifest['files'] as List<dynamic>;
  for (final entry in fileEntries) {
    if (entry is Map<String, dynamic> && entry['archivePath'] == 'data.json') {
      entry['bytes'] = dataBytes.length;
      entry['sha256'] = manifest['dataSha256'];
    }
  }
  final manifestBytes = utf8.encode(jsonEncode(manifest));

  final rewritten = Archive();
  for (final entry in archive) {
    final bytes = switch (entry.name) {
      'data.json' => dataBytes,
      'manifest.json' => manifestBytes,
      _ => entry.content,
    };
    rewritten.addFile(ArchiveFile.bytes(entry.name, bytes));
  }
  await target.writeAsBytes(ZipEncoder().encode(rewritten));
}

Future<void> rewriteBackupEntries(
  File source,
  File target, {
  Set<String> remove = const {},
  Map<String, List<int>> replace = const {},
}) async {
  final archive = ZipDecoder().decodeBytes(await source.readAsBytes());
  final rewritten = Archive();
  for (final entry in archive) {
    if (remove.contains(entry.name)) continue;
    rewritten.addFile(
      ArchiveFile.bytes(entry.name, replace[entry.name] ?? entry.content),
    );
  }
  await target.writeAsBytes(ZipEncoder().encode(rewritten));
}

Future<void> writeWav(File file) async {
  final header = ByteData(44);
  void ascii(int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      header.setUint8(offset + index, value.codeUnitAt(index));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 68, Endian.little);
  ascii(8, 'WAVEfmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 16000, Endian.little);
  header.setUint32(28, 32000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, 32, Endian.little);
  await file.writeAsBytes([
    ...header.buffer.asUint8List(),
    ...List<int>.filled(32, 0),
  ]);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-backup-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'source', 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test(
    'exports all record relations and restores idempotently into an isolated install',
    () async {
      const song = SongSnapshot(
        id: 'backup-song',
        positionMs: 86000,
        title: '备份歌曲',
        artist: '合成作者',
      );
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final imageFile = File(path.join(originals.path, 'image.png'))
        ..writeAsBytesSync([1, 2, 3, 4]);
      final videoFile = File(path.join(originals.path, 'video.mp4'))
        ..writeAsBytesSync([5, 6, 7, 8, 9]);
      final image = await repository.attachments.registerCopied(
        id: 'backup-image',
        filePath: imageFile.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '照片.png',
        width: 12,
        height: 8,
        durationMs: 0,
      );
      final video = await repository.attachments.registerCopied(
        id: 'backup-video',
        filePath: videoFile.path,
        kind: AttachmentKind.video,
        mime: 'video/mp4',
        displayName: '视频.mp4',
        width: 1920,
        height: 1080,
        durationMs: 1250,
      );
      final link = await repository.attachments.addLink(
        'https://example.test/backup',
      );

      final audio = recordDraft(
        'audio-operation',
        'backup-entry',
        song: song,
        forXiaotong: false,
        allowAi: false,
        recordingIds: ['backup-recording'],
      );
      await repository.recordings.create('backup-recording', audio);
      await writeWav(
        File(
          path.join(
            repository.recordings.sessionPath('backup-recording'),
            'segment-000000.wav',
          ),
        ),
      );
      await repository.recordings.setStatus('backup-recording', 'ready');
      await repository.recordings.reconcile('backup-recording');
      await repository.save(
        audio.copyWithAttachments([image.id, video.id, link.id]),
      );
      await repository.save(
        recordDraft(
          'backup-addition-operation',
          'backup-addition',
          kind: DraftKind.append,
          target: 'backup-entry',
          attachmentIds: [link.id],
          body: '卡片补充也要恢复',
        ),
      );
      await repository.save(
        recordDraft(
          'backup-edit-operation',
          'backup-entry',
          kind: DraftKind.edit,
          target: 'backup-entry',
          baseRevision: 1,
          song: const SongSnapshot(
            id: 'changed-song',
            title: '编辑时不能改绑',
            artist: '测试',
          ),
          forXiaotong: false,
          allowAi: false,
          body: '第二版正文',
        ),
      );

      final photo = await repository.album.addPhoto(
        mediaId: image.id,
        capturedAt: DateTime(2024, 5, 1),
      );
      await AlbumStories(repository.database).save(
        title: '照片故事',
        entryId: 'backup-entry',
        eventDate: DateTime(2024, 5, 1),
        pages: [(photoId: photo.id, caption: '测试配文')],
      );
      await repository.sync.bindOwner(
        'fixture-owner',
        projectUrl: 'https://example.test',
      );
      await repository.voices.setDefaultSelection('standard:test');
      final voiceFile = await repository.voices.previewFile('standard:test');
      await voiceFile.writeAsBytes([1, 2, 3]);
      final life = LifeStore(repository.database, repository.attachments);
      final day = DateTime(2026, 11, 13);
      await life.saveSteps(day, 8000);
      await life.saveSteps(day, 9200);
      await life.addDiet(
        eatenAt: day,
        name: '测试餐',
        portion: '一份',
        calories: 380,
      );
      final package = File(path.join(temporary.path, 'backup.zip'));
      final exported = await LocalBackupStore(
        repository,
      ).exportTo(package, includeVoices: true);
      final own = await LocalBackupStore(repository).reviewImport(package);
      expect(own.summary, contains('预计新增记录及补充 0 条，相册照片 0 张'));
      expect(own.summary, contains('不会重复添加'));
      expect(own.summary, isNot(contains('行相同资料')));
      expect(exported.bytes, greaterThan(0));
      expect(await package.exists(), isTrue);

      final restored = await RecordRepository.open(
        path.join(temporary.path, 'restored', 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      await restored.save(recordDraft('unique-local-op', 'local-record'));
      expect(
        await LocalBackupStore(restored).previewImport(package),
        contains('生活指标 1 天，饮食 1 条'),
      );
      final importResult = await LocalBackupStore(restored).importFrom(package);
      expect(importResult.skipped, isFalse);
      final repeated = await LocalBackupStore(restored).reviewImport(package);
      expect(repeated.alreadyRestored, isTrue);
      expect(repeated.summary, contains('手机里的内容没有变化'));
      for (final table in [
        'life_daily_metrics',
        'life_metric_revisions',
        'life_diet_entries',
        'life_diet_revisions',
      ]) {
        expect(
          await restored.database.query(table),
          await repository.database.query(table),
        );
      }
      expect(await restored.voices.defaultSelection(), 'standard:test');
      expect(
        await (await restored.voices.previewFile(
          'standard:test',
        )).readAsBytes(),
        [1, 2, 3],
      );
      final story = (await AlbumStories(restored.database).list()).single;
      final narration = await GrowthBookExport(
        restored,
      ).audio(story, temporary);
      final voiceZip = ZipDecoder().decodeBytes(await narration.readAsBytes());
      final audioMap = jsonDecode(
        utf8.decode(voiceZip.findFile('manifest.json')!.content),
      );
      final clip = audioMap['clips'].single;
      expect(clip['entryId'], 'backup-entry');
      expect(
        sha256.convert(voiceZip.findFile(clip['file'])!.content).toString(),
        clip['sha256'],
      );
      expect(story.entryId, 'backup-entry');
      expect(story.eventDate, DateTime(2024, 5, 1));
      expect(story.createdAt.isAfter(story.eventDate!), isTrue);
      expect(story.pages.single, (photoId: photo.id, caption: '测试配文'));
      expect(await restored.sync.boundOwner(), 'fixture-owner');
      final root = await restored.get('backup-entry');
      expect(root.body, '第二版正文');
      expect(root.song?.positionMs, 86000);
      expect(root.song!.toJson(), song.toJson());
      expect(root.forXiaotong, isFalse);
      expect(root.allowAi, isFalse);
      expect((await restored.additions(root.id)).single.parentId, root.id);
      expect((await restored.history(root.id)).map((item) => item.body), [
        '第二版正文',
        '备份闭环测试',
      ]);
      expect(
        (await restored.attachments.forEntry(root.id)).map((item) => item.id),
        [image.id, video.id, link.id],
      );
      expect(
        (await restored.recordings.forEntry(
          root.id,
        )).single.segments.single.bytes,
        76,
      );
      expect(
        await File(
          (await restored.recordings.forEntry(
            root.id,
          )).single.segments.single.path,
        ).exists(),
        isTrue,
      );
      final second = await LocalBackupStore(restored).importFrom(package);
      expect(second.skipped, isTrue);
      expect(await restored.list(), hasLength(2));
      expect((await restored.get('local-record')).body, '备份闭环测试');
      await restored.close();
    },
  );

  test(
    'reference and full music backups restore song identity, lyrics and ordered playlist',
    () async {
      final bytes = [1, 2, 3, 4];
      final id = sha256.convert(bytes).toString();
      final dir = Directory(
        path.join(repository.supportDirectory.path, 'tianlai_music'),
      );
      final source = File(path.join(dir.path, 'audio', '$id.wav'));
      await source.parent.create(recursive: true);
      await source.writeAsBytes(bytes);
      await File(path.join(dir.path, 'library.json')).writeAsString(
        jsonEncode({
          'version': 2,
          'songs': [
            {
              'id': id,
              'title': '测试曲目',
              'artist': '测试',
              'fileName': '$id.wav',
              'bytes': bytes.length,
              'durationMs': 1000,
              'lyrics': '歌词',
            },
          ],
          'queue': [id],
          'currentIndex': 0,
          'positionMs': 0,
          'repeat': false,
          'activePlaylistId': 'my-list',
          'playlists': [
            {
              'id': 'my-list',
              'name': '测试歌单',
              'songIds': [id],
            },
          ],
        }),
      );
      for (final full in [false, true]) {
        final package = File(path.join(temporary.path, 'music-$full.zip'));
        await LocalBackupStore(
          repository,
        ).exportTo(package, includeSongs: full);
        final restore = await RecordRepository.open(
          path.join(temporary.path, 'music-$full', 'db'),
          factory: databaseFactoryFfiNoIsolate,
        );
        try {
          final store = LocalBackupStore(restore);
          expect(await store.previewImport(package), contains('曲库 1 首'));
          await store.importFrom(package);
          final folder = path.join(
            restore.supportDirectory.path,
            'tianlai_music',
          );
          final json =
              jsonDecode(
                    await File(
                      path.join(folder, 'library.json'),
                    ).readAsString(),
                  )
                  as Map;
          expect(json['songs'][0]['lyrics'], '歌词');
          expect(
            json['playlists'].firstWhere(
              (list) => list['id'] == 'my-list',
            )['songIds'],
            [id],
          );
          expect(json['songs'][0]['preserveReference'] == true, !full);
          final copy = File(path.join(folder, 'audio', '$id.wav'));
          expect(await copy.exists(), full);
          if (full) expect(await copy.readAsBytes(), bytes);
        } finally {
          await restore.close();
        }
      }
    },
  );

  test('原件被同长度文件替换或丢失时不交付无法恢复的副本，找回后可重试', () async {
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final source = File(path.join(originals.path, 'lake.png'));
    const bytes = [1, 2, 3, 4];
    await source.writeAsBytes(bytes);
    final photo = await repository.attachments.registerCopied(
      id: 'lake-photo',
      filePath: source.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '湖面.png',
      width: 2,
      height: 2,
      durationMs: 0,
    );
    await repository.save(
      recordDraft('lake-operation', 'lake-entry', attachmentIds: [photo.id]),
    );
    final backup = LocalBackupStore(repository);
    final target = File(path.join(temporary.path, 'lake.zip'));
    await source.writeAsBytes([4, 3, 2, 1]);
    for (final missing in [false, true]) {
      if (missing) await source.delete();
      await expectLater(
        backup.exportTo(target),
        throwsA(isA<RecordConflict>()),
      );
      expect(await target.exists(), isFalse);
    }
    await source.writeAsBytes(bytes);
    await backup.exportTo(target);
    final other = await RecordRepository.open(
      path.join(temporary.path, 'other', 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    try {
      final restored = await LocalBackupStore(other).importFrom(target);
      expect(restored.skipped, isFalse);
      final row = (await other.database.query('media_originals')).single;
      expect(await File(row['path'] as String).readAsBytes(), bytes);
      expect(
        (await other.database.query('entry_media')).single['media_id'],
        photo.id,
      );
    } finally {
      await other.close();
    }
  });

  test('正在录音或暂停时不把未完成的声音当作完整副本交付', () async {
    final target = File(path.join(temporary.path, 'active.zip'));
    await repository.recordings.create(
      'active-recording',
      recordDraft(
        'voice-operation',
        'voice-entry',
        recordingIds: ['active-recording'],
      ),
    );
    for (final status in ['starting', 'recording', 'paused']) {
      await repository.recordings.setStatus('active-recording', status);
      await expectLater(
        LocalBackupStore(repository).exportTo(target),
        throwsA(
          isA<RecordConflict>().having((e) => e.message, '提示', contains('录音')),
        ),
      );
      expect(await target.exists(), isFalse);
    }
  });

  test('corrupted data is rejected before any restore mutation', () async {
    await repository.save(
      recordDraft('corrupt-operation', 'corrupt-entry', body: '完整记录'),
    );
    final package = File(path.join(temporary.path, 'corrupt-source.zip'));
    await LocalBackupStore(repository).exportTo(package);
    final corrupted = File(path.join(temporary.path, 'corrupt-data.zip'));
    final archive = ZipDecoder().decodeBytes(await package.readAsBytes());
    final data = archive.findFile('data.json')!.content;
    await rewriteBackupEntries(
      package,
      corrupted,
      replace: {
        'data.json': [...data, 32],
      },
    );
    final restored = await RecordRepository.open(
      path.join(temporary.path, 'corrupt-restored', 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    try {
      await expectLater(
        LocalBackupStore(restored).previewImport(corrupted),
        throwsA(isA<RecordConflict>()),
      );
      expect(await restored.list(), isEmpty);
    } finally {
      await restored.close();
    }
  });

  test(
    'missing media is rejected before records or originals are merged',
    () async {
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final source = File(path.join(originals.path, 'missing-on-transfer.png'));
      await source.writeAsBytes([8, 9, 10, 11]);
      final photo = await repository.attachments.registerCopied(
        id: 'missing-transfer-photo',
        filePath: source.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '迁移照片.png',
        width: 2,
        height: 2,
        durationMs: 0,
      );
      await repository.save(
        recordDraft(
          'missing-media-operation',
          'missing-media-entry',
          body: '',
          attachmentIds: [photo.id],
        ),
      );
      final package = File(
        path.join(temporary.path, 'missing-media-source.zip'),
      );
      await LocalBackupStore(repository).exportTo(package);
      final archive = ZipDecoder().decodeBytes(await package.readAsBytes());
      final manifest =
          jsonDecode(utf8.decode(archive.findFile('manifest.json')!.content))
              as Map<String, dynamic>;
      final files = manifest['files'] as List<dynamic>;
      final mediaArchivePath =
          (files.firstWhere(
                    (entry) =>
                        entry is Map<String, dynamic> &&
                        (entry['archivePath'] as String).contains(
                          'media-originals/',
                        ),
                  )
                  as Map<String, dynamic>)['archivePath']
              as String;
      final missing = File(path.join(temporary.path, 'missing-media.zip'));
      await rewriteBackupEntries(package, missing, remove: {mediaArchivePath});
      final restored = await RecordRepository.open(
        path.join(temporary.path, 'missing-media-restored', 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      try {
        await expectLater(
          LocalBackupStore(restored).previewImport(missing),
          throwsA(isA<RecordConflict>()),
        );
        expect(await restored.list(), isEmpty);
        await expectLater(
          restored.attachments.get(photo.id),
          throwsA(isA<RecordConflict>()),
        );
      } finally {
        await restored.close();
      }
    },
  );

  test(
    'selected memories and conversation turns restore with their source',
    () async {
      final entry = await repository.save(
        recordDraft(
          'memory-source-operation',
          'memory-source',
          body: '测试记录包含可授权的来源文字',
        ),
      );
      final memories = CompanionMemoryStore(repository.database);
      final source = await CompanionMemoryStore.sourceOn(
        repository.database,
        entry.id,
      );
      await memories.confirm(source, '用户确认保留的合成记忆');
      final conversation = Conversation(repository);
      final turnId = await conversation.enqueue(entry.id, '来源文字');
      await conversation.replyLocally(turnId);
      final thread = await repository.agent.generalThread();
      final userMessageId = await repository.agent.send(thread.id, '来源文字');
      final assistantMessageId = await repository.agent.answerLocally(
        userMessageId,
      );
      final proposalId = await repository.agent.proposeMemory(
        sourceId: entry.id,
        threadId: thread.id,
        messageId: assistantMessageId,
        text: 'Agent 提议的来源记忆',
      );

      final package = File(path.join(temporary.path, 'memory-backup.zip'));
      await LocalBackupStore(
        repository,
      ).exportTo(package, includeHistory: true, includeMemories: true);
      final restored = await RecordRepository.open(
        path.join(temporary.path, 'memory-restored', 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      try {
        final preview = await LocalBackupStore(restored).previewImport(package);
        expect(preview, contains('记录及补充 1 条'));
        await LocalBackupStore(restored).importFrom(package);
        final restoredMemories = await CompanionMemoryStore(
          restored.database,
        ).list();
        expect(restoredMemories.map((memory) => memory.text), ['用户确认保留的合成记忆']);
        final turns = await Conversation(restored).history(entry.id);
        expect(turns, hasLength(1));
        expect(turns.single['question'], '来源文字');
        expect(turns.single['provider'], '本机记录检索');
        final restoredThread = await restored.agent.generalThread();
        expect(restoredThread.id, thread.id);
        final restoredMessages = await restored.agent.messages(
          restoredThread.id,
        );
        expect(
          restoredMessages.map((message) => message.id),
          containsAll([userMessageId, assistantMessageId]),
        );
        final restoredProposals = await restored.agent.memoryProposals();
        expect(restoredProposals.map((proposal) => proposal.id), [proposalId]);
        expect(restoredProposals.single.text, 'Agent 提议的来源记忆');
      } finally {
        await restored.close();
      }
    },
  );

  test(
    'separates backup format from database schema and marks uncovered data',
    () async {
      final package = File(path.join(temporary.path, 'versioned-backup.zip'));
      await repository.saveProfile(
        PersonalProfile(address: '本机专属称呼', readerName: '仅本机读者'),
      );
      await LocalBackupStore(repository).exportTo(package);

      final archive = ZipDecoder().decodeBytes(await package.readAsBytes());
      final manifest =
          jsonDecode(utf8.decode(archive.findFile('manifest.json')!.content))
              as Map<String, dynamic>;
      final data =
          jsonDecode(utf8.decode(archive.findFile('data.json')!.content))
              as Map<String, dynamic>;
      expect(manifest['formatVersion'], 1);
      expect(data['formatVersion'], 1);
      expect(data['tables'], isNot(contains('local_personal_profile')));
      expect(data['tables'], isNot(contains('local_profile_changes')));
      expect(jsonEncode(data), isNot(contains('本机专属称呼')));
      expect(jsonEncode(data), isNot(contains('仅本机读者')));
      expect(manifest['schemaVersion'], await repository.database.getVersion());
      expect(data['schemaVersion'], manifest['schemaVersion']);
      expect(manifest['schemaVersion'], isNot(8));
      expect(manifest['uncoveredScopes'], [
        'music_audio',
        'agent_threads',
        'agent_messages',
        'agent_tasks',
        'agent_schedules',
        'companion_turns',
        'voice_profiles',
        'voice_files',
        'companion_memories',
        'agent_memory_proposals',
      ]);

      final legacyPackage = File(
        path.join(temporary.path, 'legacy-backup.zip'),
      );
      for (final schema in [19, 20, 21, 22]) {
        await rewriteBackupSchema(package, legacyPackage, schema);
        expect(
          await LocalBackupStore(repository).previewImport(legacyPackage),
          isNotEmpty,
        );
      }
      await rewriteBackupSchema(package, legacyPackage, 8);
      final restored = await RecordRepository.open(
        path.join(temporary.path, 'legacy-restored', 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      try {
        final result = await LocalBackupStore(
          restored,
        ).importFrom(legacyPackage);
        expect(result.skipped, isFalse);
      } finally {
        await restored.close();
      }
    },
  );
}

extension on RecordDraft {
  RecordDraft copyWithAttachments(List<String> ids) => RecordDraft(
    id: id,
    scope: scope,
    kind: kind,
    entryId: entryId,
    targetId: targetId,
    baseRevision: baseRevision,
    occurredAt: occurredAt,
    title: title,
    body: body,
    forXiaotong: forXiaotong,
    allowAi: allowAi,
    song: song,
    recordingIds: recordingIds,
    attachmentIds: ids,
  );
}
