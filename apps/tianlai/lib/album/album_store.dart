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
  });

  final String id;
  final MediaAttachment media;
  final DateTime capturedAt;
  final DateTime createdAt;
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
      original.* FROM album_photos photo
      JOIN media_originals original ON original.id = photo.media_id
      ORDER BY photo.captured_at DESC, photo.id''',
    );
    return rows.map(_fromRow).toList();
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
    return age == null ? '无法按已配置年龄分组' : '$age 岁';
  }

  AlbumPhoto _fromRow(Map<String, Object?> row) => AlbumPhoto(
    id: row['photo_id'] as String,
    media: MediaAttachment.fromRow(row),
    capturedAt: DateTime.fromMillisecondsSinceEpoch(row['captured_at'] as int),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
  );
}
