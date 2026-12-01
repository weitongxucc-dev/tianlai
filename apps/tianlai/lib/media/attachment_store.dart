import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';

enum AttachmentKind { image, video, audio, file, link }

class MediaAttachment {
  const MediaAttachment({
    required this.id,
    required this.kind,
    required this.mime,
    required this.bytes,
    required this.sha256,
    required this.displayName,
    required this.path,
    required this.sourceUri,
    required this.width,
    required this.height,
    required this.durationMs,
  });

  final String id;
  final AttachmentKind kind;
  final String mime;
  final int bytes;
  final String sha256;
  final String displayName;
  final String path;
  final String? sourceUri;
  final int width;
  final int height;
  final int durationMs;

  bool get isLink => kind == AttachmentKind.link;
  String get label => displayName.isEmpty ? (sourceUri ?? '附件') : displayName;

  factory MediaAttachment.fromRow(Map<String, Object?> row) => MediaAttachment(
    id: row['id'] as String,
    kind: AttachmentKind.values.byName(row['kind'] as String),
    mime: row['mime'] as String,
    bytes: row['bytes'] as int,
    sha256: row['sha256'] as String,
    displayName: row['display_name'] as String? ?? '',
    path: row['path'] as String,
    sourceUri: row['source_uri'] as String?,
    width: row['width'] as int? ?? 0,
    height: row['height'] as int? ?? 0,
    durationMs: row['duration_ms'] as int,
  );
}

class AttachmentStore {
  AttachmentStore(this.database, this.directory);

  final Database database;
  final Directory directory;

  Directory get originalsDirectory =>
      Directory(paths.join(directory.path, 'media-originals'));

  Future<MediaAttachment> registerCopied({
    required String id,
    required String filePath,
    required AttachmentKind kind,
    required String mime,
    required String displayName,
    required int width,
    required int height,
    required int durationMs,
  }) async {
    if (kind == AttachmentKind.link || !isSupportedMime(mime, kind)) {
      throw const RecordConflict('附件类型不支持，草稿已保留。');
    }
    final file = File(filePath);
    if (!await file.exists()) {
      throw const RecordConflict('附件原件不存在，草稿已保留。');
    }
    final root = (await originalsDirectory.create(
      recursive: true,
    )).resolveSymbolicLinksSync();
    final canonicalPath = await file.resolveSymbolicLinks();
    if (!canonicalPath.startsWith('$root${Platform.pathSeparator}')) {
      throw const RecordConflict('附件原件不在应用存储目录，草稿已保留。');
    }
    final bytes = await file.length();
    if (bytes == 0) throw const RecordConflict('附件为空，草稿已保留。');
    final digest = (await sha256.bind(file.openRead()).first).toString();
    await database.insert('media_originals', {
      'id': id,
      'path': canonicalPath,
      'kind': kind.name,
      'mime': mime,
      'bytes': bytes,
      'sha256': digest,
      'duration_ms': durationMs,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'display_name': displayName,
      'source_uri': null,
      'width': width,
      'height': height,
    });
    return get(id);
  }

  Future<MediaAttachment> addLink(String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw const RecordConflict('链接必须是 http 或 https 地址，草稿已保留。');
    }
    final normalized = uri.toString();
    final id = const Uuid().v4();
    final bytes = normalized.codeUnits.length;
    await database.insert('media_originals', {
      'id': id,
      'path': 'link:$id',
      'kind': AttachmentKind.link.name,
      'mime': 'text/uri-list',
      'bytes': bytes,
      'sha256': sha256.convert(normalized.codeUnits).toString(),
      'duration_ms': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'display_name': normalized,
      'source_uri': normalized,
      'width': 0,
      'height': 0,
    });
    return get(id);
  }

  Future<MediaAttachment> get(String id) async {
    final rows = await database.query(
      'media_originals',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw const RecordConflict('附件原件不存在，草稿已保留。');
    return MediaAttachment.fromRow(rows.single);
  }

  /// 分享重试时同一份原件可能已经登记过；返回 null 表示尚未登记。
  Future<MediaAttachment?> find(String id) async {
    final rows = await database.query(
      'media_originals',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : MediaAttachment.fromRow(rows.single);
  }

  Future<List<MediaAttachment>> forIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    return Future.wait(ids.map(get));
  }

  Future<List<MediaAttachment>> forEntry(String entryId) async {
    final rows = await database.rawQuery(
      '''SELECT original.* FROM entry_media link
      JOIN media_originals original ON original.id = link.media_id
      WHERE link.entry_id = ? ORDER BY link.ordinal''',
      [entryId],
    );
    return rows.map(MediaAttachment.fromRow).toList();
  }

  Future<void> validateReady(RecordDraft draft) async {
    for (final attachment in await forIds(draft.attachmentIds)) {
      if (attachment.isLink) continue;
      final file = File(attachment.path);
      if (!await file.exists() ||
          await file.length() != attachment.bytes ||
          (await sha256.bind(file.openRead()).first).toString() !=
              attachment.sha256) {
        throw const RecordConflict('附件原件缺失或校验失败，草稿已保留。');
      }
    }
  }

  Future<void> attach(DatabaseExecutor transaction, RecordDraft draft) async {
    final rows = await transaction.rawQuery(
      'SELECT COALESCE(MAX(ordinal), -1) AS last_ordinal FROM entry_media WHERE entry_id = ?',
      [draft.entryId],
    );
    final linked = await transaction.query(
      'entry_media',
      columns: ['media_id'],
      where: 'entry_id = ? AND media_id IS NOT NULL',
      whereArgs: [draft.entryId],
    );
    final existingIds = {for (final row in linked) row['media_id'] as String};
    var ordinal = (rows.single['last_ordinal'] as int) + 1;
    for (final id in draft.attachmentIds) {
      if (!existingIds.add(id)) continue;
      await transaction.insert('entry_media', {
        'entry_id': draft.entryId,
        'recording_id': null,
        'media_id': id,
        'ordinal': ordinal,
      });
      ordinal++;
    }
  }

  static bool isSupportedMime(String mime, AttachmentKind kind) {
    final value = mime.toLowerCase();
    return switch (kind) {
      AttachmentKind.image => value.startsWith('image/'),
      AttachmentKind.video => value.startsWith('video/'),
      AttachmentKind.audio => value.startsWith('audio/'),
      AttachmentKind.file => value.startsWith('application/'),
      AttachmentKind.link => false,
    };
  }
}
