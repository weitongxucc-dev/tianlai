import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:tianlai_music/tianlai_music.dart';
import 'music_archive.dart';

import '../agent/agent_contract.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import '../sync/archive_identity.dart';
import '../sync/local_sync.dart';

class BackupExportResult {
  const BackupExportResult({
    required this.file,
    required this.backupId,
    required this.bytes,
    required this.sha256,
  });

  final File file;
  final String backupId;
  final int bytes;
  final String sha256;
}

class BackupImportResult {
  const BackupImportResult({required this.backupId, required this.skipped});

  final String backupId;
  final bool skipped;
}

class LocalBackupStore {
  LocalBackupStore(this.repository);

  static const _backupFormatVersion = 1;
  // 这些 schema 是旧版备份已经发布的数据库版本，必须继续允许导入。
  static const _legacyDatabaseSchemaVersions = {
    4,
    5,
    6,
    7,
    8,
    12,
    18,
    19,
    20,
    21,
    22,
  };
  // 当前备份实现尚未覆盖这些独立的数据范围，写入清单供恢复前检查。

  static const _lifeTables = [
    'life_daily_metrics',
    'life_metric_revisions',
    'life_diet_entries',
    'life_diet_revisions',
  ];
  static const _tables = [
    'entries',
    'revisions',
    'operations',
    'drafts',
    'media_originals',
    'recording_drafts',
    'recording_segments',
    'entry_media',
    'album_age_config',
    'album_photos',
    'ai_texts',
    'ai_jobs',
    'growth_fragments',
    'sync_operations',
    'sync_media_states',
    'sync_conflicts',
    'sync_inbox',
    ..._lifeTables,
    'album_stories',
    'album_story_pages',
    'companion_memories',
    'companion_turns',
    'agent_threads',
    'agent_messages',
    'agent_citations',
    'agent_memory_proposals',
    'agent_memory_metadata',
    'agent_memory_conflicts',
    'agent_tasks',
    'agent_task_steps',
    'agent_schedules',
    'agent_schedule_runs',
    'agent_connectors',
    'agent_connector_audits',
    'agent_tool_calls',
    'agent_tool_confirmations',
    'agent_run_audits',
    'voice_profiles',
    'voice_settings',
  ];

  final RecordRepository repository;

  Directory get supportDirectory => repository.supportDirectory;

  Future<BackupExportResult> exportTo(
    File target, {
    bool includeHistory = false,
    bool includeMemories = false,
    bool includeVoices = false,
    bool includeSongs = false,
  }) => withMusicArchiveAccess(
    supportDirectory,
    () => _export(
      target,
      includeHistory: includeHistory,
      includeMemories: includeMemories,
      includeVoices: includeVoices,
      includeSongs: includeSongs,
    ),
  );

  Future<BackupExportResult> _export(
    File target, {
    required bool includeHistory,
    required bool includeMemories,
    required bool includeVoices,
    required bool includeSongs,
  }) async {
    final backupId = const Uuid().v4();
    final temporary = Directory(
      paths.join(supportDirectory.path, '.backup-export-$backupId'),
    );
    await temporary.create(recursive: true);
    try {
      final tables = await _readTables();
      if (tables['recording_drafts']!.any(
        (row) =>
            const {'starting', 'recording', 'paused'}.contains(row['status']),
      )) {
        throw const RecordConflict('请先结束正在进行的录音，再保存副本。');
      }
      final normalized = _portableTables(tables);
      final omittedMedia = _selectOriginals(normalized);
      if (!includeVoices) {
        normalized.remove('voice_settings');
        normalized.remove('voice_profiles');
      }
      // A proposal can point to both a source message and a memory.
      // Keep its links intact only when both sets have been selected.
      if (!includeHistory) {
        normalized.remove('companion_turns');
        normalized.removeWhere(
          (name, _) =>
              name.startsWith('agent_') && name != 'agent_memory_metadata',
        );
      }
      final excluded = {
        if (!includeHistory) ...[
          'agent_thread',
          'agent_message',
          'agent_task',
          'agent_schedule',
          'agent_connector',
        ],
        if (!includeMemories) 'agent_memory',
      };
      bool omitSync(Map<String, dynamic> row) =>
          excluded.contains(row['entity_type']) ||
          (row['entity_type'] == 'media' &&
              omittedMedia.contains(row['entity_id']));
      for (final table in ['sync_operations', 'sync_conflicts']) {
        normalized[table]!.removeWhere(omitSync);
      }
      normalized['sync_media_states']!.removeWhere(
        (row) => omittedMedia.contains(row['media_id']),
      );
      normalized['sync_inbox']!.removeWhere((row) {
        final envelope = jsonDecode(row['envelope'] as String);
        return omitSync(envelope);
      });
      if (!includeMemories) {
        normalized.remove('companion_memories');
        normalized.remove('agent_memory_proposals');
        normalized.remove('agent_memory_metadata');
        normalized.remove('agent_memory_conflicts');
        for (final table in _taskTables) {
          for (final row
              in normalized[table] ?? const <Map<String, Object?>>[]) {
            row['result_json'] = _withoutMemoryResults(row['result_json']);
          }
        }
      }
      final music = await collectMusic(
        supportDirectory,
        includeSongs: includeSongs,
      );
      final databaseSchemaVersion = await repository.database.getVersion();
      final dataFile = File(paths.join(temporary.path, 'data.json'));
      final dataBytes = utf8.encode(
        jsonEncode({
          'formatVersion': _backupFormatVersion,
          'schemaVersion': databaseSchemaVersion,
          'tables': normalized,
          if (music.index != null) 'music': music.index,
        }),
      );
      await dataFile.writeAsBytes(dataBytes, flush: true);

      final files = [
        ...await _supportFiles(
          normalized['media_originals']!,
          includeVoices: includeVoices,
        ),
        for (final item in music.files)
          _BackupFile(
            path: item.file.path,
            archivePath: item.name,
            bytes: item.bytes,
            digest: item.digest,
          ),
      ];
      // The file manifest must agree with the same original metadata the
      // receiving installation checks. Reuse the digests from the file scan.
      final byPath = {for (final file in files) file.archivePath: file};
      for (final row in normalized['media_originals']!) {
        if (row['kind'] == 'link') continue;
        final file = byPath[row['path']];
        if (file == null) throw _missingOriginal;
        if (file.bytes != row['bytes'] || file.digest != row['sha256']) {
          throw const RecordConflict('有原件的内容变了。请找回原来的文件后再保存副本。');
        }
      }
      final fileEntries = <Map<String, Object?>>[
        {
          'archivePath': 'data.json',
          'bytes': dataBytes.length,
          'sha256': sha256.convert(dataBytes).toString(),
        },
        for (final file in files)
          {
            'archivePath': 'files/${file.archivePath}',
            'bytes': file.bytes,
            'sha256': file.digest,
          },
      ];
      final binding = await LocalSyncStore.readBinding(repository.database);
      final manifest = {
        'formatVersion': _backupFormatVersion,
        'schemaVersion': databaseSchemaVersion,
        'backupId': backupId,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'dataSha256': sha256.convert(dataBytes).toString(),
        'files': fileEntries,
        'uncoveredScopes': [
          if (!includeSongs) 'music_audio',
          if (!includeHistory) ...[
            'agent_threads',
            'agent_messages',
            'agent_tasks',
            'agent_schedules',
            'companion_turns',
          ],
          if (!includeVoices) ...['voice_profiles', 'voice_files'],
          if (!includeMemories) 'companion_memories',
          if (!includeMemories || !includeHistory) 'agent_memory_proposals',
        ],
        'syncOwner': binding.owner,
        'syncProject': binding.project,
        'rowCounts': {
          for (final entry in normalized.entries)
            entry.key: (entry.value as List<Object?>).length,
        },
      };
      final manifestFile = File(paths.join(temporary.path, 'manifest.json'));
      await manifestFile.writeAsString(jsonEncode(manifest), flush: true);

      await target.parent.create(recursive: true);
      final archive = File(paths.join(temporary.path, 'backup.zip'));
      final encoder = ZipFileEncoder();
      encoder.open(archive.path);
      try {
        await encoder.addFile(manifestFile, 'manifest.json');
        await encoder.addFile(dataFile, 'data.json');
        for (final file in files) {
          await encoder.addFile(File(file.path), 'files/${file.archivePath}');
        }
      } finally {
        await encoder.close();
      }
      await target.create(exclusive: true);
      try {
        await archive.copy(target.path);
      } catch (_) {
        await target.delete();
        rethrow;
      }
      final bytes = await target.length();
      final digest = (await sha256.bind(target.openRead()).first).toString();
      return BackupExportResult(
        file: target,
        backupId: backupId,
        bytes: bytes,
        sha256: digest,
      );
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
  }

  Future<BackupImportResult> importFrom(File archiveFile) =>
      withMusicArchiveAccess(
        supportDirectory,
        () => _import(archiveFile),
        restore: true,
      );

  Future<BackupImportResult> _import(File archiveFile) async {
    if (!await archiveFile.exists()) {
      throw const RecordConflict('导出包不存在。');
    }
    final importId = const Uuid().v4();
    final staging = Directory(
      paths.join(supportDirectory.path, '.backup-import-$importId'),
    );
    await staging.create(recursive: true);
    try {
      final snapshot = await _inspect(archiveFile, staging);
      final backupId = snapshot.id;
      final active = await repository.database.query(
        'recording_drafts',
        where: 'status IN (?, ?, ?)',
        whereArgs: ['starting', 'recording', 'paused'],
      );
      if (active.isNotEmpty) {
        throw const RecordConflict('当前仍有录音进行中，请先结束录音再恢复。');
      }

      final addedFiles = <File>[];
      final index = File(
        paths.join(supportDirectory.path, 'tianlai_music', 'library.json'),
      );
      final previousIndex = File(
        paths.join(staging.path, 'previous-library.json'),
      );
      var replacedIndex = false;
      try {
        await repository.database.transaction((transaction) async {
          if (snapshot.imported) {
            await _mergeFiles(
              staging,
              only: await _repairTargets(
                transaction,
                snapshot.tables['media_originals']!,
              ),
              addedFiles: addedFiles,
            );
            return;
          }
          if (snapshot.syncOwner != null) {
            await LocalSyncStore.bindOn(
              transaction,
              snapshot.syncOwner!,
              snapshot.syncProject,
            );
          }
          final missing = await _missingRows(transaction, snapshot.tables);
          await _insertData(transaction, missing);
          await _mergeFiles(staging, addedFiles: addedFiles);
          if (snapshot.music != null) {
            final next = await combineMusic(index, snapshot.music!);
            final pending = File(paths.join(staging.path, 'next-library.json'));
            await pending.writeAsString(jsonEncode(next.toJson()), flush: true);
            await index.parent.create(recursive: true);
            if (await index.exists()) await index.rename(previousIndex.path);
            await pending.rename(index.path);
            replacedIndex = true;
          }
          await transaction.insert('backup_imports', {
            'backup_id': backupId,
            'manifest_sha256': snapshot.digest,
            'imported_at': DateTime.now().millisecondsSinceEpoch,
          });
        });
      } catch (_) {
        if (replacedIndex && await index.exists()) await index.delete();
        if (await previousIndex.exists()) {
          await previousIndex.rename(index.path);
        }
        for (final file in addedFiles.reversed) {
          if (await file.exists()) await file.delete();
        }
        rethrow;
      }
      if (snapshot.imported && addedFiles.isEmpty) {
        return BackupImportResult(backupId: backupId, skipped: true);
      }
      repository.notifyChanged();
      return BackupImportResult(backupId: backupId, skipped: false);
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  Future<
    ({
      String id,
      String digest,
      bool imported,
      bool hasLife,
      String? syncOwner,
      String? syncProject,
      LibrarySnapshot? music,
      Map<String, List<Map<String, Object?>>> tables,
    })
  >
  _inspect(File archiveFile, Directory staging) async {
    await _extract(archiveFile, staging);
    final manifest = await _readJsonFile(
      File(paths.join(staging.path, 'manifest.json')),
    );
    final data = await _readJsonFile(
      File(paths.join(staging.path, 'data.json')),
    );
    final syncOwner = manifest['syncOwner'] as String?;
    final syncProject = manifest['syncProject'] as String?;
    final binding = await LocalSyncStore.readBinding(repository.database);
    if ((syncProject != null &&
            (syncOwner == null || !isSyncProjectId(syncProject))) ||
        (binding.project != null &&
            syncOwner != null &&
            binding.project != syncProject)) {
      throw const RecordConflict('无法确认备份来自同一云端服务，请先在独立的本机资料库中核对。');
    }
    final bound = binding.owner;
    if (bound != null && syncOwner != null && bound != syncOwner) {
      throw const RecordConflict('备份来自其他同步账号，无法恢复到当前资料库。');
    }
    final backupId = _requiredId(manifest['backupId']);
    final manifestBytes = await File(
      paths.join(staging.path, 'manifest.json'),
    ).readAsBytes();
    final manifestDigest = sha256.convert(manifestBytes).toString();
    final databaseSchemaVersion = await repository.database.getVersion();
    _validateManifest(manifest, data, databaseSchemaVersion);
    await _validateFiles(staging, manifest);
    final portableTables = _normalizedImportTables(data);
    await _validateMediaFiles(staging, portableTables['media_originals']!);
    if (portableTables['sync_inbox']!.any(
      (row) => row['owner_id'] != syncOwner || syncOwner == null,
    )) {
      throw const RecordConflict('备份内的同步操作属于其他账号。');
    }

    final existing = await repository.database.query(
      'backup_imports',
      where: 'backup_id = ?',
      whereArgs: [backupId],
    );
    if (existing.isNotEmpty) {
      if (existing.single['manifest_sha256'] != manifestDigest) {
        throw const RecordConflict('导出包标识重复但内容不同，已拒绝恢复。');
      }
    }

    final music = data['music'] == null
        ? null
        : LibrarySnapshot.fromJson(data['music'] as Map<String, dynamic>);
    if (music != null) {
      final referencesOnly =
          (manifest['uncoveredScopes'] as List?)?.contains('music_audio') ==
          true;
      for (final song in music.songs) {
        final audio = File(
          paths.join(
            staging.path,
            'files',
            'tianlai_music',
            'audio',
            song.fileName,
          ),
        );
        if (!referencesOnly &&
            (!await audio.exists() ||
                await audio.length() != song.bytes ||
                (await sha256.bind(audio.openRead()).first).toString() !=
                    song.reference.id)) {
          throw const RecordConflict('备份中的原曲缺失或内容不一致。');
        }
        if (referencesOnly && !song.preserveReference) {
          throw const RecordConflict('歌曲引用缺少保留标记。');
        }
      }
    }
    final source = data['tables'] as Map;
    if (data['schemaVersion'] == 13 &&
        (source['album_stories'] is! List ||
            source['album_story_pages'] is! List ||
            source['life_diet_entries'] is! List)) {
      throw const RecordConflict('导出包缺少故事或生活资料。');
    }
    final hasLife = source.containsKey(_lifeTables.first);
    if (_lifeTables.any(
      (name) =>
          source.containsKey(name) != hasLife ||
          (hasLife && source[name] is! List),
    )) {
      throw const RecordConflict('导出包的生活资料不完整。');
    }
    return (
      id: backupId,
      digest: manifestDigest,
      imported: existing.isNotEmpty,
      hasLife: hasLife,
      syncOwner: syncOwner,
      syncProject: syncProject,
      music: music,
      tables: _absoluteImportTables(portableTables),
    );
  }

  Future<String> previewImport(File file) async =>
      (await reviewImport(file)).summary;

  Future<({bool alreadyRestored, String summary})> reviewImport(
    File file,
  ) async {
    final staging = await Directory(
      paths.join(supportDirectory.path, '.backup-check-${const Uuid().v4()}'),
    ).create(recursive: true);
    try {
      final snapshot = await _inspect(file, staging);
      if (snapshot.imported) {
        final targets = await repository.database.transaction(
          (txn) => _repairTargets(txn, snapshot.tables['media_originals']!),
        );
        final missing = await _mergeFiles(staging, only: targets);
        if (missing > 0) {
          return (
            alreadyRestored: false,
            summary: '这份备份已恢复过。可以补回 $missing 份缺失的原件，手机上的记录和任务不会改变。',
          );
        }
        return (alreadyRestored: true, summary: '这份备份已经恢复过了，手机里的内容没有变化。');
      }
      final tables = snapshot.tables;
      late final int newRecords, newPhotos, newStories;
      try {
        await repository.database.transaction((txn) async {
          final missing = await _missingRows(txn, tables);
          newRecords = missing['entries']!.length;
          newPhotos = missing['album_photos']!.length;
          newStories = missing['album_stories']!.length;
          await _insertData(txn, missing);
          throw const _PreviewComplete();
        });
      } on _PreviewComplete {
        /* The preview transaction always rolls back. */
      }
      if (snapshot.music != null) {
        await combineMusic(
          File(
            paths.join(supportDirectory.path, 'tianlai_music', 'library.json'),
          ),
          snapshot.music!,
        );
      }
      await _mergeFiles(staging);
      final life = snapshot.hasLife
          ? '生活指标 ${tables['life_daily_metrics']!.length} 天，饮食 ${tables['life_diet_entries']!.length} 条。'
          : '此包未收录生活资料。';
      final alreadyHere = [
        if (tables['entries']!.length > newRecords)
          '记录及补充 ${tables['entries']!.length - newRecords} 条',
        if (tables['album_photos']!.length > newPhotos)
          '相册照片 ${tables['album_photos']!.length - newPhotos} 张',
        if (tables['album_stories']!.length > newStories)
          '成长故事 ${tables['album_stories']!.length - newStories} 个',
      ];
      final summary = [
        '预计新增记录及补充 $newRecords 条，相册照片 $newPhotos 张，成长故事 $newStories 个。',
        if (alreadyHere.isNotEmpty) '手机上已有${alreadyHere.join('、')}，不会重复添加。',
        '备份里的生活和音乐\n$life 曲库 ${snapshot.music?.songs.length ?? 0} 首。',
        '对话消息 ${tables['agent_messages']!.length + tables['companion_turns']!.length} 条，待办和任务 ${tables['agent_tasks']!.length} 项，陪伴记忆 ${tables['companion_memories']!.length} 条。',
        '这台手机上的原有记录会保留。',
      ];
      return (alreadyRestored: false, summary: summary.join('\n\n'));
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<Map<String, List<Map<String, Object?>>>> _readTables() async {
    final result = <String, List<Map<String, Object?>>>{};
    await repository.database.transaction((transaction) async {
      for (final table in _tables) {
        result[table] = await transaction.query(table, orderBy: 'rowid');
      }
    });
    return result;
  }

  // The final step's receipt is also stored on the task. Keep the completion
  // marker so review can read the currently available sources without replay.
  static const _taskTables = {'agent_tasks', 'agent_task_steps'};

  static Object? _withoutMemoryResults(Object? raw) {
    if (raw is! String) return raw;
    final receipt = jsonDecode(raw);
    if (receipt case {'tool': 'list_active_memories', 'memories': List _}) {
      receipt.remove('memories');
      receipt.remove('possibleMatches');
      return jsonEncode(receipt);
    }
    return raw;
  }

  Map<String, List<Map<String, Object?>>> _portableTables(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final result = <String, List<Map<String, Object?>>>{};
    for (final table in _tables) {
      result[table] = [
        for (final source in tables[table]!) Map<String, Object?>.from(source),
      ];
    }
    return result;
  }

  // Work only on a snapshot. A cancelled recording can still have
  // files, registered segments and an autosaved editor draft on this device.
  Set<String> _retainReferencedOriginals(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final omitted = <String>{};
    final entryMedia = tables['entry_media']!;
    final recordings = entryMedia
        .map((row) => row['recording_id'])
        .whereType<String>()
        .toSet();
    final segments = tables['recording_segments']!;
    final withSegments = segments.map((row) => row['draft_id']).toSet();
    final omittedDrafts = <String, RecordDraft>{};
    tables['recording_drafts']!.removeWhere((row) {
      final id = row['id'] as String;
      if (recordings.contains(id)) return false;
      if (row['committed_entry_id'] == null &&
          const {'ready', 'interrupted'}.contains(row['status']) &&
          withSegments.contains(id)) {
        recordings.add(id);
        return false;
      }
      omitted.add('recording:$id');
      final initial = RecordDraft.fromJson(
        jsonDecode(row['record_json'] as String) as Map<String, dynamic>,
      );
      omittedDrafts[initial.id] = initial;
      return true;
    });
    segments.removeWhere((row) => !recordings.contains(row['draft_id']));
    final media = <String>{
      for (final table in [
        'entry_media',
        'recording_segments',
        'album_photos',
        'life_diet_entries',
      ])
        ...tables[table]!.map((row) => row['media_id']).whereType<String>(),
    };
    // 录音和随后编辑的手札共用草稿编号。仅排除没有独立内容的录音副本。
    tables['drafts']!.removeWhere((row) {
      final initial = omittedDrafts[row['id']];
      if (initial == null) return false;
      final edited = RecordDraft.fromJson(
        jsonDecode(row['payload'] as String) as Map<String, dynamic>,
      );
      final hasEdits =
          (edited.title.trim().isNotEmpty && edited.title != initial.title) ||
          (edited.body.trim().isNotEmpty && edited.body != initial.body) ||
          edited.attachmentIds.any(
            (id) => !initial.attachmentIds.contains(id),
          ) ||
          edited.recordingIds.any(recordings.contains);
      return !hasEdits;
    });
    for (final (table, field) in [
      ('drafts', 'payload'),
      ('recording_drafts', 'record_json'),
    ]) {
      for (final row in tables[table]!) {
        final draft = jsonDecode(row[field] as String) as Map<String, dynamic>;
        media.addAll(
          (draft['attachmentIds'] as List? ?? const []).cast<String>(),
        );
        final ids = draft['recordingIds'] as List?;
        if (ids != null && !ids.every(recordings.contains)) {
          ids.retainWhere(recordings.contains);
          row[field] = jsonEncode(draft);
        }
      }
    }
    tables['media_originals']!.removeWhere((row) {
      if (media.contains(row['id'])) return false;
      omitted.add(row['id'] as String);
      return true;
    });
    if (!tables['media_originals']!
        .map((row) => row['id'])
        .toSet()
        .containsAll(media)) {
      throw _missingOriginal;
    }
    return omitted;
  }

  Set<String> _selectOriginals(Map<String, List<Map<String, Object?>>> tables) {
    final omitted = _retainReferencedOriginals(tables);
    for (final row in tables['media_originals']!) {
      if (row['kind'] == 'link') continue;
      try {
        row['path'] = _relativeSupportPath(row['path'] as String);
      } on FileSystemException {
        if (File(row['path'] as String).existsSync()) rethrow;
        throw _missingOriginal;
      }
    }
    return omitted;
  }

  static const _missingOriginal = RecordConflict(
    '有原件找不到了。请找回缺少的照片、录音或视频，再保存副本。',
  );

  Future<List<_BackupFile>> _supportFiles(
    List<Map<String, Object?>> originals, {
    required bool includeVoices,
  }) async {
    final files = <_BackupFile>[];
    Future<void> add(File file, String relative) async {
      final bytes = await file.length();
      final digest = (await sha256.bind(file.openRead()).first).toString();
      files.add(
        _BackupFile(
          path: file.path,
          archivePath: relative,
          bytes: bytes,
          digest: digest,
        ),
      );
    }

    for (final row in originals) {
      if (row['kind'] == 'link') continue;
      final relative = row['path'] as String;
      final file = File(
        paths.joinAll([supportDirectory.path, ...paths.posix.split(relative)]),
      );
      await add(file, relative);
    }
    final root = Directory(paths.join(supportDirectory.path, 'voice'));
    if (includeVoices && await root.exists()) {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final relative = _relativeSupportPath(
          entity.path,
          includeVoices: includeVoices,
        );
        if (_voiceAudio(relative)) await add(entity, relative);
      }
    }
    files.sort(
      (first, second) => first.archivePath.compareTo(second.archivePath),
    );
    return files;
  }

  String _relativeSupportPath(String filePath, {bool includeVoices = false}) {
    final root = Directory(supportDirectory.path).resolveSymbolicLinksSync();
    final canonical = File(filePath).resolveSymbolicLinksSync();
    final relative = paths.relative(canonical, from: root);
    if (paths.isAbsolute(relative) ||
        relative == '..' ||
        relative.startsWith('../')) {
      throw const RecordConflict('发现不在应用目录内的原件，已停止导出。');
    }
    final normalized = paths.posix.joinAll(paths.split(relative));
    if (!normalized.startsWith('recordings/') &&
        !normalized.startsWith('media-originals/') &&
        !(includeVoices && normalized.startsWith('voice/'))) {
      throw const RecordConflict('发现不受支持的原件路径，已停止导出。');
    }
    return normalized;
  }

  Future<void> _extract(File archiveFile, Directory staging) async {
    final input = InputFileStream(archiveFile.path);
    try {
      final archive = ZipDecoder().decodeStream(input, verify: true);
      final names = <String>{};
      for (final entry in archive) {
        if (!entry.isFile || entry.isSymbolicLink) {
          throw const RecordConflict('导出包包含不支持的目录或链接。');
        }
        final name = _safeArchivePath(entry.name);
        if (!names.add(name)) {
          throw const RecordConflict('导出包包含重复文件。');
        }
        if (name != 'manifest.json' &&
            name != 'data.json' &&
            !(name.startsWith('files/recordings/') ||
                name.startsWith('files/media-originals/') ||
                (name.startsWith('files/') &&
                    (_voiceAudio(name.substring(6)) ||
                        isMusicAsset(name.substring(6)))))) {
          throw const RecordConflict('导出包包含未声明的文件。');
        }
        final outputPath = paths.join(staging.path, name);
        final output = OutputFileStream(outputPath);
        entry.writeContent(output);
        output.closeSync();
      }
    } finally {
      input.closeSync();
    }
  }

  String _safeArchivePath(String value) {
    final normalized = value.replaceAll('\\', '/');
    if (normalized.isEmpty ||
        normalized.startsWith('/') ||
        normalized.split('/').contains('..') ||
        normalized != paths.posix.normalize(normalized)) {
      throw const RecordConflict('导出包路径不安全。');
    }
    return normalized;
  }

  Future<Map<String, dynamic>> _readJsonFile(File file) async {
    if (!await file.exists()) throw const RecordConflict('导出包缺少必要文件。');
    try {
      final value = jsonDecode(await file.readAsString());
      if (value is! Map<String, dynamic>) {
        throw const FormatException('根对象不是 JSON 对象');
      }
      return value;
    } on FormatException {
      throw const RecordConflict('无法读懂这份备份，请重新选择完整的副本。');
    }
  }

  void _validateManifest(
    Map<String, dynamic> manifest,
    Map<String, dynamic> data,
    int databaseSchemaVersion,
  ) {
    final manifestSchema = manifest['schemaVersion'];
    final dataSchema = data['schemaVersion'];
    final supportedDatabaseSchemas = {
      ..._legacyDatabaseSchemaVersions,
      databaseSchemaVersion,
    };
    if (manifest['formatVersion'] != _backupFormatVersion ||
        data['formatVersion'] != _backupFormatVersion ||
        !supportedDatabaseSchemas.contains(manifestSchema) ||
        !supportedDatabaseSchemas.contains(dataSchema) ||
        manifestSchema != dataSchema) {
      throw const RecordConflict('导出包版本与当前应用不兼容。');
    }
    if (manifest['dataSha256'] is! String || manifest['files'] is! List) {
      throw const RecordConflict('导出包清单不完整。');
    }
    if (data['tables'] is! Map) {
      throw const RecordConflict('备份中缺少记录，请重新选择完整的副本。');
    }
    final tables = data['tables'] as Map;
    for (final table in _tables.take(8)) {
      if (tables[table] is! List) {
        throw const RecordConflict('备份里的记录不完整，无法恢复。');
      }
    }
  }

  Future<void> _validateFiles(
    Directory staging,
    Map<String, dynamic> manifest,
  ) async {
    final dataFile = File(paths.join(staging.path, 'data.json'));
    final dataDigest = (await sha256.bind(dataFile.openRead()).first)
        .toString();
    if (dataDigest != manifest['dataSha256']) {
      throw const RecordConflict('导出包数据校验失败。');
    }
    final declared = <String, Map<String, dynamic>>{};
    for (final item in (manifest['files'] as List)) {
      if (item is! Map || item['archivePath'] is! String) {
        throw const RecordConflict('导出包文件清单无效。');
      }
      final archivePath = _safeArchivePath(item['archivePath'] as String);
      if (declared.containsKey(archivePath)) {
        throw const RecordConflict('导出包文件清单重复。');
      }
      declared[archivePath] = Map<String, dynamic>.from(item);
    }
    await for (final item in staging.list(
      recursive: true,
      followLinks: false,
    )) {
      if (item is! File) continue;
      final name = paths.posix.joinAll(
        paths.split(paths.relative(item.path, from: staging.path)),
      );
      if (name != 'manifest.json' && !declared.containsKey(name)) {
        throw const RecordConflict('导出包包含未列入清单的文件。');
      }
    }
    for (final entry in declared.entries) {
      final file = File(paths.join(staging.path, entry.key));
      if (!await file.exists()) throw const RecordConflict('导出包文件缺失。');
      final bytes = await file.length();
      final digest = (await sha256.bind(file.openRead()).first).toString();
      if (bytes != entry.value['bytes'] || digest != entry.value['sha256']) {
        throw const RecordConflict('导出包原件校验失败。');
      }
    }
  }

  Map<String, List<Map<String, Object?>>> _normalizedImportTables(
    Map<String, dynamic> data,
  ) {
    final source = data['tables'] as Map;
    final result = <String, List<Map<String, Object?>>>{};
    for (final table in _tables) {
      final rows = source[table] is List ? source[table] as List : const [];
      result[table] = [
        for (final row in rows) Map<String, Object?>.from(row as Map),
      ];
    }
    return result;
  }

  Map<String, List<Map<String, Object?>>> _absoluteImportTables(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    for (final row in tables['media_originals']!) {
      if (row['kind'] == 'link') continue;
      final relative = _safeSupportRelative(row['path'] as String);
      row['path'] = paths.joinAll([
        supportDirectory.path,
        ...paths.posix.split(relative),
      ]);
    }
    return tables;
  }

  bool _voiceAudio(String name) => RegExp(
    r'^voice/[a-zA-Z0-9_-]+/(preview\.mp3|sample-[0-9]+\.(mp3|wav|m4a|aac|flac))$',
  ).hasMatch(name);

  String _safeSupportRelative(String value) {
    final normalized = value.replaceAll('\\', '/');
    if (normalized != paths.posix.normalize(normalized) ||
        normalized.startsWith('/') ||
        normalized.split('/').contains('..') ||
        (!normalized.startsWith('recordings/') &&
            !normalized.startsWith('media-originals/'))) {
      throw const RecordConflict('导出包原件路径不安全。');
    }
    return normalized;
  }

  Future<void> _validateMediaFiles(
    Directory staging,
    List<Map<String, Object?>> rows,
  ) async {
    for (final row in rows) {
      if (row['kind'] == 'link') {
        final uri = Uri.tryParse(row['source_uri'] as String? ?? '');
        if (uri == null || !['http', 'https'].contains(uri.scheme)) {
          throw const RecordConflict('导出包包含无效链接。');
        }
        continue;
      }
      final relative = _safeSupportRelative(row['path'] as String);
      final file = File(paths.join(staging.path, 'files', relative));
      if (!await file.exists() ||
          await file.length() != row['bytes'] ||
          (await sha256.bind(file.openRead()).first).toString() !=
              row['sha256']) {
        throw const RecordConflict('备份中的照片、音频或视频不完整，无法恢复。');
      }
    }
  }

  Future<Map<String, List<Map<String, Object?>>>> _missingRows(
    DatabaseExecutor txn,
    Map<String, List<Map<String, Object?>>> tables,
  ) async {
    final missing = <String, List<Map<String, Object?>>>{};
    for (final table in _tables) {
      final rows = tables[table]!;
      final additions = <Map<String, Object?>>[];
      missing[table] = additions;
      if (rows.isEmpty) continue;
      final schema = await txn.rawQuery('PRAGMA table_info($table)');
      final keys = [
        for (final column in schema)
          if ((column['pk'] as int) > 0) column['name'] as String,
      ];
      final columns = schema.map((column) => column['name']).toSet();
      for (final row in rows) {
        if (keys.isEmpty ||
            !row.keys.every(columns.contains) ||
            keys.any((key) => row[key] == null)) {
          throw const RecordConflict('无法核对备份里的记录，请换一份副本。');
        }
        final matches = await txn.query(
          table,
          where: keys.map((k) => '$k = ?').join(' AND '),
          whereArgs: [for (final k in keys) row[k]],
        );
        if (matches.isEmpty) {
          additions.add(row);
        } else {
          for (final field in row.entries) {
            final local = matches.single[field.key];
            if (local == field.value) continue;
            // Either backup may have been restored first. Accept only the
            // exact reduced form of the other receipt, never two different
            // full results. Keep the local receipt and review live sources.
            if (field.key == 'result_json' &&
                _taskTables.contains(table) &&
                (_withoutMemoryResults(local) == field.value ||
                    _withoutMemoryResults(field.value) == local)) {
              continue;
            }
            throw const RecordConflict('有一份资料在手机和备份中内容不同。已停止恢复，手机上的内容没有改变。');
          }
        }
      }
    }
    return missing;
  }

  Future<void> _insertData(
    DatabaseExecutor transaction,
    Map<String, List<Map<String, Object?>>> tables,
  ) async {
    for (final row in tables['media_originals']!) {
      await transaction.insert('media_originals', row);
    }
    for (final row in tables['album_age_config']!) {
      await transaction.insert('album_age_config', row);
    }
    for (final row in tables['album_photos']!) {
      await transaction.insert('album_photos', row);
    }
    for (final name in _lifeTables) {
      for (final row in tables[name]!) {
        await transaction.insert(name, row);
      }
    }
    final entries = [...tables['entries']!];
    final inserted = <String>{
      for (final row in await transaction.query('entries', columns: ['id']))
        row['id'] as String,
    };
    while (entries.isNotEmpty) {
      final ready = entries.where((row) {
        final parent = row['parent_id'] as String?;
        return parent == null || inserted.contains(parent);
      }).toList();
      if (ready.isEmpty) throw const RecordConflict('无法找到补充内容对应的原手札。');
      for (final row in ready) {
        await transaction.insert('entries', row);
        inserted.add(row['id'] as String);
        entries.remove(row);
      }
    }
    for (final table in ['album_stories', 'album_story_pages', 'sync_inbox']) {
      for (final row in tables[table]!) {
        await transaction.insert(table, row);
      }
    }
    for (final name in ['voice_profiles', 'voice_settings']) {
      for (final row in tables[name]!) {
        await transaction.insert(name, row);
      }
    }
    for (final row in tables['companion_turns']!) {
      await transaction.insert('companion_turns', row);
    }
    for (final row in tables['companion_memories']!) {
      await transaction.insert('companion_memories', row);
    }
    // An imported run has no worker in this app. Release only its unfinished
    // claim, preserving older successful receipts and any runs already here.
    final interruptedTasks = {
      for (final row in tables['agent_tasks']!)
        if (row['status'] == AgentTaskStatus.running.storageName) row['id'],
    };
    // Only offer a manual retry before any tool action. The streaming reply
    // must be stopped too so retry reuses its unique reply_to slot.
    final interruptedRequests = {
      for (final row in tables['agent_messages']!)
        if (row['role'] == AgentMessageRole.user.name &&
            row['status'] == AgentMessageStatus.processing.name)
          row['id'],
    };
    if (interruptedRequests.isNotEmpty) {
      for (final table in ['agent_tool_calls', 'agent_tool_confirmations']) {
        for (final row in tables[table]!) {
          interruptedRequests.remove(row['message_id']);
        }
      }
    }
    for (final table in [
      'agent_threads',
      'agent_messages',
      'agent_citations',
      'agent_tasks',
      'agent_task_steps',
    ]) {
      for (final row in tables[table]!) {
        final status = switch (table) {
          'agent_messages'
              when row['status'] == AgentMessageStatus.processing.name &&
                  interruptedRequests.contains(row['reply_to'] ?? row['id']) =>
            AgentMessageStatus.cancelled.name,
          'agent_tasks' when interruptedTasks.contains(row['id']) =>
            AgentTaskStatus.pending.storageName,
          'agent_task_steps'
              when interruptedTasks.contains(row['task_id']) &&
                  row['status'] == AgentTaskStepStatus.running.name =>
            AgentTaskStepStatus.pending.name,
          _ => null,
        };
        await transaction.insert(
          table,
          status == null ? row : {...row, 'status': status},
        );
      }
    }
    for (final row in tables['agent_memory_proposals']!) {
      await transaction.insert('agent_memory_proposals', row);
    }
    for (final row in tables['agent_memory_metadata']!) {
      await transaction.insert('agent_memory_metadata', row);
    }
    for (final row in tables['agent_memory_conflicts']!) {
      await transaction.insert('agent_memory_conflicts', row);
    }
    for (final table in [
      'agent_schedules',
      'agent_schedule_runs',
      'agent_connectors',
      'agent_connector_audits',
      'agent_tool_calls',
      'agent_tool_confirmations',
      'agent_run_audits',
    ]) {
      for (final row in tables[table]!) {
        if (table == 'agent_run_audits' &&
            row['status'] == 'processing' &&
            interruptedRequests.contains(row['message_id'])) {
          await transaction.insert(table, {
            ...row,
            'status': 'cancelled',
            'cancel_reason': '已从备份恢复，原请求已中断。',
          });
        } else {
          await transaction.insert(table, row);
        }
      }
    }
    for (final row in tables['ai_texts']!) {
      await transaction.insert('ai_texts', row);
    }
    for (final row in tables['ai_jobs']!) {
      await transaction.insert('ai_jobs', row);
    }
    for (final row in tables['growth_fragments']!) {
      await transaction.insert('growth_fragments', row);
    }
    for (final row in tables['sync_operations']!) {
      await transaction.insert('sync_operations', row);
    }
    for (final row in tables['sync_media_states']!) {
      await transaction.insert('sync_media_states', row);
    }
    for (final row in tables['sync_conflicts']!) {
      await transaction.insert('sync_conflicts', row);
    }
    for (final row in tables['revisions']!) {
      await transaction.insert('revisions', row);
    }
    for (final row in tables['operations']!) {
      await transaction.insert('operations', row);
    }
    for (final row in tables['drafts']!) {
      await transaction.insert('drafts', row);
    }
    for (final row in tables['recording_drafts']!) {
      await transaction.insert('recording_drafts', row);
    }
    for (final row in tables['recording_segments']!) {
      await transaction.insert('recording_segments', row);
    }
    for (final row in tables['entry_media']!) {
      await transaction.insert('entry_media', row);
    }
  }

  // Never replay an old backup's rows or revive discarded media. A file can
  // be repaired only while its original registration is still in use.
  Future<Set<String>> _repairTargets(
    DatabaseExecutor txn,
    List<Map<String, Object?>> originals,
  ) async {
    if (originals.isEmpty) return {};
    final current = <String, List<Map<String, Object?>>>{};
    for (final table in const [
      'entry_media',
      'recording_segments',
      'recording_drafts',
      'drafts',
      'album_photos',
      'life_diet_entries',
      'media_originals',
    ]) {
      current[table] = [for (final row in await txn.query(table)) Map.of(row)];
    }
    _retainReferencedOriginals(current);
    final local = {
      for (final row in current['media_originals']!) row['id']: row,
    };
    return {
      for (final row in originals)
        if (row['kind'] != 'link' &&
            const [
              'kind',
              'path',
              'sha256',
              'bytes',
            ].every((key) => local[row['id']]?[key] == row[key]))
          paths.normalize(row['path'] as String),
    };
  }

  Future<int> _mergeFiles(
    Directory staging, {
    List<File>? addedFiles,
    Set<String>? only,
  }) async {
    final root = Directory(paths.join(staging.path, 'files'));
    if (only?.isEmpty == true || !await root.exists()) return 0;
    var missing = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = paths.posix.joinAll(
        paths.split(paths.relative(entity.path, from: root.path)),
      );
      final relative = _voiceAudio(name) || isMusicAsset(name)
          ? name
          : _safeSupportRelative(name);
      final target = File(paths.join(supportDirectory.path, relative));
      if (only != null && !only.contains(paths.normalize(target.path))) {
        continue;
      }
      if (await target.exists()) {
        if (await target.length() != await entity.length() ||
            (await sha256.bind(entity.openRead()).first).toString() !=
                (await sha256.bind(target.openRead()).first).toString()) {
          throw const RecordConflict('本机与备份的同名原件内容不同，已停止恢复。');
        }
      } else {
        missing++;
        if (addedFiles == null) continue;
        await target.parent.create(recursive: true);
        await target.create(exclusive: true);
        addedFiles.add(target);
        await entity.copy(target.path);
      }
    }
    return missing;
  }

  String _requiredId(Object? value) {
    if (value is String && RegExp(r'^[a-zA-Z0-9-]{8,80}$').hasMatch(value)) {
      return value;
    }
    throw const RecordConflict('无法识别这份备份，请换一份副本。');
  }
}

class _BackupFile {
  const _BackupFile({
    required this.path,
    required this.archivePath,
    required this.bytes,
    required this.digest,
  });

  final String path;
  final String archivePath;
  final int bytes;
  final String digest;
}

class _PreviewComplete implements Exception {
  const _PreviewComplete();
}
