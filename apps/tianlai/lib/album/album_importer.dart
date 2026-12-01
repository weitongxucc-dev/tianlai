import '../media/attachment_store.dart';
import 'album_store.dart';

class AlbumImportOutcome {
  const AlbumImportOutcome({
    required this.imported,
    required this.failed,
    this.failure,
  });

  final int imported;
  final int failed;

  /// 第一张失败照片的原因，用来在全部失败时说明发生了什么。
  final Object? failure;
}

/// 把一次选择的多张照片逐张登记进相册。
///
/// 每张照片都走 `AttachmentStore.registerCopied`：原件由平台侧复制到应用存储，
/// 这里只登记同一个文件，不搬动、不改写用户的原始照片。单张失败只记录并继续，
/// 不删除已成功的照片，也不影响其他照片。
class AlbumImporter {
  const AlbumImporter(this.album, this.attachments);

  final AlbumStore album;
  final AttachmentStore attachments;

  Future<AlbumImportOutcome> importAll(
    List<MediaAttachment> picked, {
    required DateTime capturedAt,
    Map<String, DateTime> dates = const {},
  }) async {
    var imported = 0;
    var failed = 0;
    Object? firstFailure;
    for (final item in picked) {
      try {
        final media = await attachments.registerCopied(
          id: item.id,
          filePath: item.path,
          kind: item.kind,
          mime: item.mime,
          displayName: item.displayName,
          width: item.width,
          height: item.height,
          durationMs: item.durationMs,
        );
        await album.addPhoto(
          mediaId: media.id,
          capturedAt: dates[item.id] ?? capturedAt,
        );
        imported++;
      } catch (error) {
        failed++;
        firstFailure ??= error;
      }
    }
    return AlbumImportOutcome(
      imported: imported,
      failed: failed,
      failure: firstFailure,
    );
  }
}
