import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:tianlai/album/album_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record_repository.dart';

/// 1×1 PNG，让相册缩略图有可解码的内容。
final Uint8List tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

/// 直接按指定时间写入主记录或补充，避免列表页依赖当前时间。
Future<void> insertRecord(
  RecordRepository repository, {
  required String id,
  required DateTime createdAt,
  String title = '',
  String body = '',
  String? parentId,
  String? albumPhotoId,
  bool allowAi = true,
  bool forXiaotong = true,
}) async {
  await repository.database.insert('entries', {
    'id': id,
    'parent_id': parentId,
    'created_at': createdAt.millisecondsSinceEpoch,
    'occurred_at': createdAt.millisecondsSinceEpoch,
    'updated_at': createdAt.millisecondsSinceEpoch,
    'revision': 1,
    'title': title,
    'body': body,
    'for_xiaotong': forXiaotong ? 1 : 0,
    'allow_ai': allowAi ? 1 : 0,
    'song_id': null,
    'song_json': null,
    'album_photo_id': albumPhotoId,
  });
}

/// 登记一张真实存在的图片并加入相册；返回的 photo.media.id 可继续建关联。
Future<AlbumPhoto> insertPhoto(
  RecordRepository repository, {
  required String id,
  required DateTime capturedAt,
}) async {
  final originals = await repository.attachments.originalsDirectory.create(
    recursive: true,
  );
  final file = File(path.join(originals.path, '$id.png'))
    ..writeAsBytesSync(tinyPng);
  final media = await repository.attachments.registerCopied(
    id: 'media-$id',
    filePath: file.path,
    kind: AttachmentKind.image,
    mime: 'image/png',
    displayName: '$id.png',
    width: 1,
    height: 1,
    durationMs: 0,
  );
  return repository.album.addPhoto(mediaId: media.id, capturedAt: capturedAt);
}

Future<void> linkRecordToPhoto(
  RecordRepository repository, {
  required String entryId,
  required AlbumPhoto photo,
}) async {
  await repository.database.insert('entry_media', {
    'entry_id': entryId,
    'recording_id': null,
    'media_id': photo.media.id,
    'ordinal': 0,
  });
}
