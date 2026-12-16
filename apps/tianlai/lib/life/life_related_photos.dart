import 'dart:io';

import '../records/record_repository.dart';
import 'life_models.dart';

typedef LifeRelatedPhoto = ({
  String id,
  String mediaId,
  String path,
  DateTime capturedDay,
  bool linkedToDayRecord,
  bool available,
});

typedef LifePhotoRecord = ({
  String id,
  String title,
  DateTime occurredAt,
  int revision,
  String? parentId,
  int? parentRevision,
});

const _recordJoins = '''
JOIN entries entry ON entry.id = link.entry_id
LEFT JOIN entries parent ON parent.id = entry.parent_id
''';

const _dayRecord = '''
entry.album_photo_id IS NULL
AND entry.occurred_at >= ? AND entry.occurred_at < ?
AND entry.for_xiaotong = 1
AND (entry.parent_id IS NULL OR parent.for_xiaotong = 1)
''';

/// Album days use local midnight and have no reliable time of day. A shared
/// date alone says nothing about the relation to any other timeline entry.
Future<List<LifeRelatedPhoto>> loadLifeRelatedPhotos(
  RecordRepository repository,
  DateTime day,
) async {
  final start = lifeDay(day);
  final end = DateTime(start.year, start.month, start.day + 1);
  final from = start.millisecondsSinceEpoch;
  final until = end.millisecondsSinceEpoch;
  final rows = await repository.database.rawQuery(
    '''
SELECT photo.id, photo.media_id, original.path,
  EXISTS (
    SELECT 1 FROM entry_media link
    $_recordJoins
    WHERE link.media_id = photo.media_id AND $_dayRecord
  ) AS linked_to_day_record
FROM album_photos photo
JOIN media_originals original ON photo.media_id = original.id
WHERE photo.captured_at >= ? AND photo.captured_at < ? AND original.kind = 'image'
ORDER BY photo.captured_at, photo.id
''',
    [from, until, from, until],
  );

  final photos = <LifeRelatedPhoto>[];
  for (final row in rows) {
    final path = row['path'] as String;
    photos.add((
      id: row['id'] as String,
      mediaId: row['media_id'] as String,
      path: path,
      capturedDay: start,
      linkedToDayRecord: row['linked_to_day_record'] == 1,
      available: await lifePhotoOriginalAvailable(path),
    ));
  }
  return photos;
}

/// Recheck the current photo, real media link, dates and both record scopes
/// together. The optional record id narrows the read after a user selection.
Future<List<LifePhotoRecord>> loadLifePhotoRecords(
  RecordRepository repository,
  LifeRelatedPhoto photo, {
  String? recordId,
}) async {
  final day = lifeDay(photo.capturedDay);
  final from = day.millisecondsSinceEpoch;
  final until = DateTime(
    day.year,
    day.month,
    day.day + 1,
  ).millisecondsSinceEpoch;
  final rows = await repository.database.rawQuery(
    '''
SELECT DISTINCT entry.id, entry.title, entry.occurred_at, entry.revision,
       entry.parent_id, parent.revision AS parent_revision
FROM album_photos photo
JOIN media_originals original ON original.id = photo.media_id
JOIN entry_media link ON link.media_id = photo.media_id
$_recordJoins
WHERE photo.id = ? AND photo.media_id = ? AND original.kind = 'image'
  AND photo.captured_at >= ? AND photo.captured_at < ?
  AND $_dayRecord
  ${recordId == null ? '' : 'AND entry.id = ?'}
ORDER BY entry.occurred_at, entry.id
''',
    [photo.id, photo.mediaId, from, until, from, until, ?recordId],
  );
  return [
    for (final row in rows)
      (
        id: row['id'] as String,
        title: (row['title'] as String).trim(),
        occurredAt: DateTime.fromMillisecondsSinceEpoch(
          row['occurred_at'] as int,
        ),
        revision: row['revision'] as int,
        parentId: row['parent_id'] as String?,
        parentRevision: row['parent_revision'] as int?,
      ),
  ];
}

Future<bool> lifePhotoOriginalAvailable(String path) async {
  final stat = await FileStat.stat(path);
  return stat.type == FileSystemEntityType.file && stat.size > 0;
}
