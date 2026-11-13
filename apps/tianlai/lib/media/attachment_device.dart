import 'package:flutter/services.dart';

import 'attachment_store.dart';

class AttachmentDevice {
  const AttachmentDevice._();

  static const _channel = MethodChannel('app.yanzhen.tianlai/attachments');

  static Future<MediaAttachment?> pick(AttachmentKind kind) async {
    final value = await _channel.invokeMethod<Map<Object?, Object?>>('pick', {
      'kind': kind.name,
    });
    if (value == null) return null;
    return MediaAttachment(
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
  }

  static Future<void> open(MediaAttachment attachment) async {
    await _channel.invokeMethod<bool>('open', {
      'kind': attachment.kind.name,
      'mime': attachment.mime,
      'path': attachment.path,
      'uri': attachment.sourceUri,
    });
  }
}
