import 'package:flutter/services.dart';

import 'attachment_store.dart';

/// 一次照片选择的结果。
///
/// [items] 是平台侧已经复制到应用私有目录、可以直接登记的照片；
/// [failed] 是复制失败的张数，单张失败不会让其他照片一起失败。
class AttachmentSelection {
  const AttachmentSelection({this.items = const [], this.failed = 0});

  final List<MediaAttachment> items;
  final int failed;
}

class AttachmentDevice {
  const AttachmentDevice._();

  static const _channel = MethodChannel('app.yanzhen.tianlai/attachments');

  static Future<MediaAttachment?> pick(AttachmentKind kind) async {
    final value = await _channel.invokeMethod<Map<Object?, Object?>>('pick', {
      'kind': kind.name,
    });
    return value == null ? null : _fromMap(value);
  }

  /// 一次选择多张照片。平台侧逐张复制，失败的张数计入 [failed]。
  static Future<AttachmentSelection> pickMany(AttachmentKind kind) async {
    final value = await _channel.invokeMethod<Map<Object?, Object?>>(
      'pickMultiple',
      {'kind': kind.name},
    );
    if (value == null) return const AttachmentSelection();
    final rawItems = value['items'] as List<Object?>? ?? const [];
    return AttachmentSelection(
      items: [
        for (final item in rawItems) _fromMap(item as Map<Object?, Object?>),
      ],
      failed: (value['failed'] as num?)?.toInt() ?? 0,
    );
  }

  static MediaAttachment _fromMap(Map<Object?, Object?> value) =>
      MediaAttachment(
        id: value['id']! as String,
        kind: AttachmentKind.values.byName(value['kind']! as String),
        mime: value['mime']! as String,
        bytes: (value['bytes']! as num).toInt(),
        sha256: value['sha256']! as String,
        displayName: value['displayName']! as String,
        path: value['path']! as String,
        sourceUri: null,
        width: (value['width']! as num).toInt(),
        height: (value['height']! as num).toInt(),
        durationMs: (value['durationMs']! as num).toInt(),
      );

  static Future<void> open(MediaAttachment attachment) async {
    await _channel.invokeMethod<bool>('open', {
      'kind': attachment.kind.name,
      'mime': attachment.mime,
      'path': attachment.path,
      'uri': attachment.sourceUri,
    });
  }
}
