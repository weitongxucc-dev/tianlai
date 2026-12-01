import 'dart:io';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../media/attachment_store.dart';
import '../records/record.dart';

class AlbumAgeConfig {
  const AlbumAgeConfig({required this.birthDate, required this.source});

  final DateTime birthDate;
  final String source;
}

class AlbumPhoto {
  const AlbumPhoto({
    required this.id,
    required this.media,
    required this.capturedAt,
    required this.createdAt,
    this.caption,
  });

  final String id;
  final MediaAttachment media;
  final String? caption;
  final DateTime capturedAt;
  final DateTime createdAt;
}

/// 陪伴页照片检索结果：照片本身，以及命中的照片补充或关联记录。
class AlbumPhotoHit {
  const AlbumPhotoHit({
    required this.photo,
    required this.noteCount,
    this.noteMatch,
    this.recordMatch,
  });

  final AlbumPhoto photo;
  final int noteCount;
  final String? noteMatch;
  final String? recordMatch;
}

class AlbumStore {
  AlbumStore(this.database, this.attachments);

  final Database database;
  final AttachmentStore attachments;

  Future<AlbumAgeConfig?> ageConfig() async {
    final rows = await database.query('album_age_config', limit: 1);
    if (rows.isEmpty) return null;
    return AlbumAgeConfig(
      birthDate: DateTime.fromMillisecondsSinceEpoch(
        rows.single['birth_date'] as int,
      ),
      source: rows.single['source'] as String,
    );
  }

  Future<void> configureBirthDate(DateTime date) async {
    final normalized = DateTime(date.year, date.month, date.day);
    if (normalized.isAfter(DateTime.now())) {
      throw const RecordConflict('出生日期不能晚于今天。');
    }
    await database.insert('album_age_config', {
      'id': 'default',
      'birth_date': normalized.millisecondsSinceEpoch,
      'source': 'user_birth_date',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<AlbumPhoto> addPhoto({
    required String mediaId,
    required DateTime capturedAt,
  }) async {
    final media = await attachments.get(mediaId);
    if (media.kind != AttachmentKind.image) {
      throw const RecordConflict('小桐相册目前只接收照片原件。');
    }
    if (!await File(media.path).exists()) {
      throw const RecordConflict('照片原件不存在，相册未保存。');
    }
    final normalized = normalizeCapturedDate(capturedAt);
    final id = const Uuid().v4();
    await database.insert('album_photos', {
      'id': id,
      'media_id': mediaId,
      'captured_at': normalized.millisecondsSinceEpoch,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    return get(id);
  }

  /// 修改拍摄日期后立即按新日期重新归组；失败时不写入，原值保持不变。
  Future<AlbumPhoto> updateCapturedDate({
    required String photoId,
    required DateTime capturedAt,
  }) async {
    final normalized = normalizeCapturedDate(capturedAt);
    final changed = await database.update(
      'album_photos',
      {'captured_at': normalized.millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [photoId],
    );
    if (changed == 0) throw const RecordConflict('相册照片不存在。');
    return get(photoId);
  }

  /// 校验并归一化到当天零点。
  ///
  /// 只接受 1900-01-01 到今天：未来日期无法对应已经发生的成长记录。
  DateTime normalizeCapturedDate(DateTime capturedAt) {
    final date = DateTime(capturedAt.year, capturedAt.month, capturedAt.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (date.isAfter(today)) {
      throw const RecordConflict('拍摄日期不能晚于今天。');
    }
    if (date.isBefore(DateTime(1900))) {
      throw const RecordConflict('拍摄日期不能早于 1900 年。');
    }
    return date;
  }

  Future<AlbumPhoto> get(String id) async {
    final rows = await database.rawQuery(
      '''SELECT photo.id AS photo_id, photo.captured_at, photo.created_at,
      original.* FROM album_photos photo
      JOIN media_originals original ON original.id = photo.media_id
      WHERE photo.id = ?''',
      [id],
    );
    if (rows.isEmpty) throw const RecordConflict('相册照片不存在。');
    return _fromRow(rows.single);
  }

  Future<List<AlbumPhoto>> list() async {
    final rows = await database.rawQuery(
      '''SELECT photo.id AS photo_id, photo.captured_at, photo.created_at,
      (SELECT coalesce(nullif(trim(note.title), ''), trim(note.body)) FROM entries note
        WHERE note.album_photo_id = photo.id AND (trim(note.title) <> '' OR trim(note.body) <> '')
        ORDER BY note.created_at DESC, note.id LIMIT 1) AS caption,
      original.* FROM album_photos photo
      JOIN media_originals original ON original.id = photo.media_id
      ORDER BY photo.captured_at DESC, photo.id''',
    );
    return rows.map(_fromRow).toList();
  }

  /// 相册照片总数；只读聚合，不加载照片记录。
  Future<int> count() async {
    final rows = await database.rawQuery(
      'SELECT count(*) AS total FROM album_photos',
    );
    return rows.single['total'] as int;
  }

  /// 按拍摄日期范围和关键词读取照片，供陪伴页查找使用。
  ///
  /// 关键词匹配两类现有的文字来源：照片下的补充（标题或正文），以及
  /// 与照片原件关联的记录（标题或正文）。不额外建立索引或复制一份数据。
  Future<List<AlbumPhotoHit>> searchPhotos({
    String search = '',
    DateTime? from,
    DateTime? until,
  }) async {
    final term = search.trim();
    final conditions = <String>[];
    final arguments = <Object?>[];
    if (from != null) {
      conditions.add('photo.captured_at >= ?');
      arguments.add(from.millisecondsSinceEpoch);
    }
    if (until != null) {
      conditions.add('photo.captured_at < ?');
      arguments.add(until.millisecondsSinceEpoch);
    }
    if (term.isNotEmpty) {
      conditions.add('''(
        EXISTS(SELECT 1 FROM entries note
          WHERE note.album_photo_id = photo.id
            AND instr(lower(note.title || char(10) || note.body), lower(?)) > 0)
        OR EXISTS(SELECT 1 FROM entries entry
          JOIN entry_media link ON link.entry_id = entry.id
          WHERE link.media_id = photo.media_id
            AND entry.parent_id IS NULL
            AND instr(lower(entry.title || char(10) || entry.body), lower(?)) > 0)
      )''');
      arguments.addAll([term, term]);
    }
    final where = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';
    final matchArguments = <Object?>[];
    final matchSelect = term.isEmpty
        ? 'NULL AS note_match, NULL AS record_match'
        : '''(
            SELECT trim(note.title || char(10) || note.body) FROM entries note
            WHERE note.album_photo_id = photo.id
              AND instr(lower(note.title || char(10) || note.body), lower(?)) > 0
            ORDER BY note.created_at DESC, note.id LIMIT 1
          ) AS note_match,
          (
            SELECT CASE WHEN trim(entry.title) <> '' THEN entry.title
              ELSE entry.body END
            FROM entries entry
            JOIN entry_media link ON link.entry_id = entry.id
            WHERE link.media_id = photo.media_id
              AND entry.parent_id IS NULL
              AND instr(lower(entry.title || char(10) || entry.body), lower(?)) > 0
            ORDER BY entry.created_at DESC, entry.id LIMIT 1
          ) AS record_match''';
    if (term.isNotEmpty) matchArguments.addAll([term, term]);
    final rows = await database.rawQuery(
      '''SELECT photo.id AS photo_id,
      photo.captured_at, photo.created_at,
      (SELECT count(*) FROM entries note
        WHERE note.album_photo_id = photo.id) AS note_count,
      $matchSelect,
      original.* FROM album_photos photo
      JOIN media_originals original ON original.id = photo.media_id
      $where
      ORDER BY photo.captured_at DESC, photo.id''',
      [...matchArguments, ...arguments],
    );
    return rows.map((row) {
      return AlbumPhotoHit(
        photo: _fromRow(row),
        noteCount: row['note_count'] as int? ?? 0,
        noteMatch: row['note_match'] as String?,
        recordMatch: row['record_match'] as String?,
      );
    }).toList();
  }

  Future<List<RecordEntry>> linkedEntries(String photoId) async {
    final rows = await database.rawQuery(
      '''SELECT entry.* FROM entries entry JOIN entry_media link
      ON link.entry_id = entry.id JOIN album_photos photo
      ON photo.media_id = link.media_id WHERE photo.id = ?
      ORDER BY entry.created_at, entry.id''',
      [photoId],
    );
    return rows.map(RecordEntry.fromRow).toList();
  }

  int? ageAt(DateTime capturedAt, AlbumAgeConfig? config) {
    if (config == null) return null;
    final birth = config.birthDate;
    final date = DateTime(capturedAt.year, capturedAt.month, capturedAt.day);
    if (date.isBefore(birth)) return null;
    var age = date.year - birth.year;
    final birthday = DateTime(date.year, birth.month, birth.day);
    if (date.isBefore(birthday)) age--;
    return age < 0 ? null : age;
  }

  String groupLabel(AlbumPhoto photo, AlbumAgeConfig? config) {
    final age = ageAt(photo.capturedAt, config);
    if (config == null) return '未配置出生日期';
    return age == null ? '出生前' : '$age 岁';
  }

  AlbumPhoto _fromRow(Map<String, Object?> row) => AlbumPhoto(
    id: row['photo_id'] as String,
    media: MediaAttachment.fromRow(row),
    caption: row['caption'] as String?,
    capturedAt: DateTime.fromMillisecondsSinceEpoch(row['captured_at'] as int),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
  );
}
