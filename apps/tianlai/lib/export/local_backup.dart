import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';
import '../records/record_repository.dart';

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

  static const _formatVersion = 1;
  static const _schemaVersion = 8;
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
    'sync_operations',
    'sync_media_states',
    'sync_conflicts',
  ];

  final RecordRepository repository;

  Directory get supportDirectory => repository.supportDirectory;

  Future<BackupExportResult> exportTo(File target) async {
    final backupId = const Uuid().v4();
    final temporary = Directory(
      paths.join(supportDirectory.path, '.backup-export-$backupId'),
    );
    await temporary.create(recursive: true);
    try {
      final tables = await _readTables();
      final normalized = _portableTables(tables);
      final dataFile = File(paths.join(temporary.path, 'data.json'));
      final dataBytes = utf8.encode(
        jsonEncode({
          'formatVersion': _formatVersion,
          'schemaVersion': _schemaVersion,
          'tables': normalized,
        }),
      );
      await dataFile.writeAsBytes(dataBytes, flush: true);

      final files = await _supportFiles();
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
      final manifest = {
        'formatVersion': _formatVersion,
        'schemaVersion': _schemaVersion,
        'backupId': backupId,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'dataSha256': sha256.convert(dataBytes).toString(),
        'files': fileEntries,
        'rowCounts': {
          for (final entry in normalized.entries)
            entry.key: (entry.value as List<Object?>).length,
        },
      };
      final manifestFile = File(paths.join(temporary.path, 'manifest.json'));
      await manifestFile.writeAsString(jsonEncode(manifest), flush: true);

      await target.parent.create(recursive: true);
      if (await target.exists()) await target.delete();
      final encoder = ZipFileEncoder();
      encoder.open(target.path);
      await encoder.addFile(manifestFile, 'manifest.json');
      await encoder.addFile(dataFile, 'data.json');
      for (final file in files) {
        await encoder.addFile(File(file.path), 'files/${file.archivePath}');
      }
      await encoder.close();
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

  Future<BackupImportResult> importFrom(File archiveFile) async {
    if (!await archiveFile.exists()) {
      throw const RecordConflict('导出包不存在。');
    }
    final importId = const Uuid().v4();
    final staging = Directory(
      paths.join(supportDirectory.path, '.backup-import-$importId'),
    );
    await staging.create(recursive: true);
    try {
      await _extract(archiveFile, staging);
      final manifest = await _readJsonFile(
        File(paths.join(staging.path, 'manifest.json')),
      );
      final data = await _readJsonFile(
        File(paths.join(staging.path, 'data.json')),
      );
      final backupId = _requiredId(manifest['backupId'], 'backupId');
      final manifestBytes = await File(
        paths.join(staging.path, 'manifest.json'),
      ).readAsBytes();
      final manifestDigest = sha256.convert(manifestBytes).toString();
      _validateManifest(manifest, data);
      await _validateFiles(staging, manifest);
      final portableTables = _normalizedImportTables(data);
      await _validateMediaFiles(staging, portableTables['media_originals']!);
      final tables = _absoluteImportTables(portableTables);

      final existing = await repository.database.query(
        'backup_imports',
        where: 'backup_id = ?',
        whereArgs: [backupId],
      );
      if (existing.isNotEmpty) {
        if (existing.single['manifest_sha256'] != manifestDigest) {
          throw const RecordConflict('导出包标识重复但内容不同，已拒绝恢复。');
        }
        return BackupImportResult(backupId: backupId, skipped: true);
      }

      final active = await repository.database.query(
        'recording_drafts',
        where: 'status IN (?, ?, ?)',
        whereArgs: ['starting', 'recording', 'paused'],
      );
      if (active.isNotEmpty) {
        throw const RecordConflict('当前仍有录音进行中，请先结束录音再恢复。');
      }

      final moved = await _swapFiles(staging, backupId);
      try {
        await repository.database.transaction((transaction) async {
          await _clearData(transaction);
          await _insertData(transaction, tables);
          await transaction.insert('backup_imports', {
            'backup_id': backupId,
            'manifest_sha256': manifestDigest,
            'imported_at': DateTime.now().millisecondsSinceEpoch,
          });
        });
      } catch (_) {
        await _rollbackFiles(moved);
        rethrow;
      }
      await _removeOldFiles(moved);
      repository.notifyChanged();
      return BackupImportResult(backupId: backupId, skipped: false);
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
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

  Map<String, List<Map<String, Object?>>> _portableTables(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final result = <String, List<Map<String, Object?>>>{};
    for (final table in _tables) {
      result[table] = [
        for (final source in tables[table]!) Map<String, Object?>.from(source),
      ];
    }
    for (final row in result['media_originals']!) {
      if (row['kind'] == 'link') continue;
      row['path'] = _relativeSupportPath(row['path'] as String);
    }
    return result;
  }

  Future<List<_BackupFile>> _supportFiles() async {
    final files = <_BackupFile>[];
    for (final rootName in ['recordings', 'media-originals']) {
      final root = Directory(paths.join(supportDirectory.path, rootName));
      if (!await root.exists()) continue;
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final relative = _relativeSupportPath(entity.path);
        final bytes = await entity.length();
        final digest = (await sha256.bind(entity.openRead()).first).toString();
        files.add(
          _BackupFile(
            path: entity.path,
            archivePath: relative,
            bytes: bytes,
            digest: digest,
          ),
        );
      }
    }
    files.sort(
      (first, second) => first.archivePath.compareTo(second.archivePath),
    );
    return files;
  }

  String _relativeSupportPath(String filePath) {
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
        !normalized.startsWith('media-originals/')) {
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
                name.startsWith('files/media-originals/'))) {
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
    } on FormatException catch (error) {
      throw RecordConflict('导出包 JSON 无效：${error.message}');
    }
  }

  void _validateManifest(
    Map<String, dynamic> manifest,
    Map<String, dynamic> data,
  ) {
    final manifestSchema = manifest['schemaVersion'];
    final dataSchema = data['schemaVersion'];
    if (manifest['formatVersion'] != _formatVersion ||
        data['formatVersion'] != _formatVersion ||
        ![4, 5, 6, 7, 8].contains(manifestSchema) ||
        ![4, 5, 6, 7, 8].contains(dataSchema) ||
        manifestSchema != dataSchema) {
      throw const RecordConflict('导出包版本与当前应用不兼容。');
    }
    if (manifest['dataSha256'] is! String || manifest['files'] is! List) {
      throw const RecordConflict('导出包清单不完整。');
    }
    if (data['tables'] is! Map) {
      throw const RecordConflict('导出包缺少数据库快照。');
    }
    final tables = data['tables'] as Map;
    for (final table in _tables.take(8)) {
      if (tables[table] is! List) {
        throw const RecordConflict('导出包缺少数据库表。');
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
      row['path'] = paths.join(supportDirectory.path, relative);
    }
    return tables;
  }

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
        throw const RecordConflict('导出包中的媒体原件与数据库不一致。');
      }
    }
  }

  Future<void> _clearData(DatabaseExecutor transaction) async {
    for (final table in [
      'entry_media',
      'album_photos',
      'album_age_config',
      'ai_jobs',
      'ai_texts',
      'sync_conflicts',
      'sync_media_states',
      'sync_operations',
      'recording_segments',
      'recording_drafts',
      'media_originals',
      'operations',
      'revisions',
      'drafts',
      'entries',
    ]) {
      await transaction.delete(table);
    }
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
    final entries = [...tables['entries']!];
    final inserted = <String>{};
    while (entries.isNotEmpty) {
      final ready = entries.where((row) {
        final parent = row['parent_id'] as String?;
        return parent == null || inserted.contains(parent);
      }).toList();
      if (ready.isEmpty) throw const RecordConflict('导出包的卡片父子关系无效。');
      for (final row in ready) {
        await transaction.insert('entries', row);
        inserted.add(row['id'] as String);
        entries.remove(row);
      }
    }
    for (final row in tables['ai_texts']!) {
      await transaction.insert('ai_texts', row);
    }
    for (final row in tables['ai_jobs']!) {
      await transaction.insert('ai_jobs', row);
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

  Future<List<_MovedDirectory>> _swapFiles(
    Directory staging,
    String backupId,
  ) async {
    final moved = <_MovedDirectory>[];
    try {
      for (final name in ['recordings', 'media-originals']) {
        final current = Directory(paths.join(supportDirectory.path, name));
        final incoming = Directory(paths.join(staging.path, 'files', name));
        final old = Directory(
          paths.join(supportDirectory.path, '.backup-old-$backupId-$name'),
        );
        if (await old.exists()) await old.delete(recursive: true);
        final hadOld = await current.exists();
        if (hadOld) await current.rename(old.path);
        if (await incoming.exists()) {
          await incoming.rename(current.path);
        } else {
          await current.create(recursive: true);
        }
        moved.add(_MovedDirectory(current: current, old: old, hadOld: hadOld));
      }
      return moved;
    } catch (_) {
      await _rollbackFiles(moved);
      rethrow;
    }
  }

  Future<void> _rollbackFiles(List<_MovedDirectory> moved) async {
    for (final item in moved.reversed) {
      if (await item.current.exists()) {
        await item.current.delete(recursive: true);
      }
      if (item.hadOld && await item.old.exists()) {
        await item.old.rename(item.current.path);
      }
    }
  }

  Future<void> _removeOldFiles(List<_MovedDirectory> moved) async {
    for (final item in moved) {
      if (await item.old.exists()) {
        await item.old.delete(recursive: true);
      }
    }
  }

  String _requiredId(Object? value, String name) {
    if (value is String && RegExp(r'^[a-zA-Z0-9-]{8,80}$').hasMatch(value)) {
      return value;
    }
    throw RecordConflict('导出包 $name 无效。');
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

class _MovedDirectory {
  const _MovedDirectory({
    required this.current,
    required this.old,
    required this.hadOld,
  });

  final Directory current;
  final Directory old;
  final bool hadOld;
}
