import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../records/record.dart';
import 'album_store.dart';

/// 相册仍需确认拍摄日期时使用的既有日期字段哨兵，不改变数据库结构。
final albumPendingDate = DateTime(1900, 1, 1);

bool isPendingAlbumPhoto(AlbumPhoto photo) =>
    photo.capturedAt.year == albumPendingDate.year &&
    photo.capturedAt.month == albumPendingDate.month &&
    photo.capturedAt.day == albumPendingDate.day;

typedef StoryPage = ({String photoId, String caption});
typedef AlbumStory = ({
  String id,
  String title,
  int revision,
  String? entryId,
  DateTime? eventDate,
  DateTime createdAt,
  Map<String, String> chapters,
  List<StoryPage> pages,
});

class AlbumStories {
  const AlbumStories(this.db);
  final Database db;

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute(
      '''CREATE TABLE album_stories (
      id TEXT PRIMARY KEY, title TEXT NOT NULL, revision INTEGER NOT NULL,
      entry_id TEXT REFERENCES entries(id), event_at INTEGER, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''',
    );
    await db.execute(
      '''CREATE TABLE album_story_pages (
      story_id TEXT NOT NULL REFERENCES album_stories(id) ON DELETE CASCADE,
      photo_id TEXT NOT NULL REFERENCES album_photos(id), ordinal INTEGER NOT NULL,
      caption TEXT NOT NULL, chapter TEXT NOT NULL DEFAULT '', PRIMARY KEY(story_id, photo_id), UNIQUE(story_id, ordinal))''',
    );
  }

  Future<List<AlbumStory>> list() => db.transaction((txn) async {
    final pages = <String, List<StoryPage>>{};
    final chapters = <String, Map<String, String>>{};
    for (final row in await txn.query(
      'album_story_pages',
      orderBy: 'story_id, ordinal',
    )) {
      chapters.putIfAbsent(
        row['story_id'] as String,
        () => {},
      )[row['photo_id'] as String] = row['chapter'] as String;
      pages.putIfAbsent(row['story_id'] as String, () => []).add((
        photoId: row['photo_id'] as String,
        caption: row['caption'] as String,
      ));
    }
    return [
      for (final row in await txn.query(
        'album_stories',
        orderBy: 'updated_at DESC, id',
      ))
        (
          id: row['id'] as String,
          title: row['title'] as String,
          entryId: row['entry_id'] as String?,
          eventDate: row['event_at'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(row['event_at'] as int),
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
          ),
          revision: row['revision'] as int,
          chapters: chapters[row['id']] ?? <String, String>{},
          pages: pages[row['id']] ?? <StoryPage>[],
        ),
    ];
  });

  Future<void> save({
    AlbumStory? original,
    required String title,
    required List<StoryPage> pages,
    String? entryId,
    Map<String, String> chapters = const {},
    DateTime? eventDate,
  }) async {
    if (title.trim().isEmpty || pages.isEmpty) {
      throw const RecordConflict('请填写故事标题并选择照片。');
    }
    final id = original?.id ?? const Uuid().v4();
    await db.transaction((txn) async {
      final values = {
        'title': title.trim(),
        'entry_id': entryId,
        'event_at': eventDate?.millisecondsSinceEpoch,
        'created_at':
            original?.createdAt.millisecondsSinceEpoch ??
            DateTime.now().millisecondsSinceEpoch,
        'revision': (original?.revision ?? 0) + 1,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      };
      if (original == null) {
        await txn.insert('album_stories', {'id': id, ...values});
      } else {
        final count = await txn.update(
          'album_stories',
          values,
          where: 'id = ? AND revision = ?',
          whereArgs: [id, original.revision],
        );
        if (count == 0) throw const RecordConflict('故事已变更，请返回后重新打开。');
        await txn.delete(
          'album_story_pages',
          where: 'story_id = ?',
          whereArgs: [id],
        );
      }
      for (var index = 0; index < pages.length; index++) {
        final page = pages[index];
        await txn.insert('album_story_pages', {
          'story_id': id,
          'photo_id': page.photoId,
          'ordinal': index,
          'caption': page.caption,
          'chapter': chapters[page.photoId] ?? '',
        });
      }
    });
  }

  Future<void> dissolve(AlbumStory story) async {
    final count = await db.delete(
      'album_stories',
      where: 'id = ? AND revision = ?',
      whereArgs: [story.id, story.revision],
    );
    if (count == 0) throw const RecordConflict('故事已变更，请返回后重新打开。');
  }
}
