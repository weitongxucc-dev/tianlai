import 'dart:io';

import '../records/record_repository.dart';
import 'life_models.dart';

typedef LifeRelatedPhoto = ({
  String id,
  String path,
  DateTime capturedDay,
  bool linkedToDayRecord,
  bool available,
});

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
SELECT photo.id, original.path,
  EXISTS (
    SELECT 1 FROM entry_media link
    JOIN entries entry ON entry.id = link.entry_id
    LEFT JOIN entries parent ON parent.id = entry.parent_id
    WHERE link.media_id = photo.media_id AND entry.album_photo_id IS NULL
      AND entry.occurred_at >= ? AND entry.occurred_at < ?
      AND entry.for_xiaotong = 1
      AND (entry.parent_id IS NULL OR parent.for_xiaotong = 1)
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
      path: path,
      capturedDay: start,
      linkedToDayRecord: row['linked_to_day_record'] == 1,
      available: await lifePhotoOriginalAvailable(path),
    ));
  }
  return photos;
}

Future<bool> lifePhotoOriginalAvailable(String path) async {
  final stat = await FileStat.stat(path);
  return stat.type == FileSystemEntityType.file && stat.size > 0;
}
