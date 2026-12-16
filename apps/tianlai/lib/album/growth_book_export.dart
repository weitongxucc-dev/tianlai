import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import '../records/record.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'album_stories.dart';

class GrowthBookExport {
  const GrowthBookExport(this.repo);
  final RecordRepository repo;
  static const _channel = MethodChannel('app.yanzhen.tianlai/album_share');

  Future<File> pdf(AlbumStory story, Directory destination) async {
    final pages = <Map<String, String>>[];
    for (final page in story.pages) {
      final photo = await repo.album.get(page.photoId);
      pages.add({
        'path': photo.media.path,
        'chapter': story.chapters[page.photoId] ?? '',
        'date': isPendingAlbumPhoto(photo) ? '' : dateLabel(photo.capturedAt),
        'caption': page.caption,
      });
    }
    final file = File(path.join(destination.path, '成长册.pdf'));
    await _channel.invokeMethod<void>('bookPdf', {
      'title': story.title,
      'pages': pages,
      'outputPath': file.path,
    });
    if (!await file.exists() || await file.length() < 5) {
      throw const RecordConflict('成长册 PDF 未成功生成。');
    }
    return file;
  }

  Future<File> audio(AlbumStory story, Directory destination) async {
    final sources = <String, Set<String>>{};
    if (story.entryId != null) sources[story.entryId!] = {'story'};
    for (final page in story.pages) {
      for (final note in await repo.albumNotes(page.photoId)) {
        sources.putIfAbsent(note.id, () => {}).add(page.photoId);
      }
    }
    final clips = <Map<String, Object?>>[];
    final files = <String, File>{};
    for (final entry in sources.entries) {
      for (final recording in await repo.recordings.forEntry(entry.key)) {
        for (final segment in recording.segments) {
          final name = 'audio/${segment.digest}.wav';
          final source = File(segment.path);
          if (!await source.exists() ||
              await source.length() != segment.bytes ||
              (await sha256.bind(source.openRead()).first).toString() !=
                  segment.digest) {
            throw const RecordConflict('原音缺失或校验失败，未生成资料包。');
          }
          files[name] = source;
          clips.add({
            'entryId': entry.key,
            'references': entry.value.toList(),
            'recordingId': recording.id,
            'ordinal': segment.ordinal,
            'durationMs': segment.durationMs,
            'bytes': segment.bytes,
            'sha256': segment.digest,
            'file': name,
          });
        }
      }
    }
    if (clips.isEmpty) throw const RecordConflict('所选照片和关联记录中没有原音。');
    final index = File(path.join(destination.path, 'manifest.json'));
    await index.writeAsString(
      jsonEncode({
        'version': 1,
        'storyId': story.id,
        'title': story.title,
        'revision': story.revision,
        'pages': [
          for (final page in story.pages)
            {
              'photoId': page.photoId,
              'caption': page.caption,
              'chapter': story.chapters[page.photoId],
            },
        ],
        'clips': clips,
      }),
      flush: true,
    );
    final file = File(path.join(destination.path, '成长册原音.zip'));
    final zip = ZipFileEncoder()..open(file.path);
    try {
      await zip.addFile(index, 'manifest.json');
      for (final part in files.entries) {
        await zip.addFile(part.value, part.key);
      }
    } finally {
      await zip.close();
    }
    return file;
  }
}
