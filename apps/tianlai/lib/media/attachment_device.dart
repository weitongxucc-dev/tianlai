import 'package:flutter/services.dart';

import 'attachment_store.dart';

/// 一次照片选择的结果。
///
/// [items] 是平台侧已经复制到应用私有目录、可以直接登记的照片；
/// [failed] 是复制失败的张数，单张失败不会让其他照片一起失败。
class AttachmentSelection {
  const AttachmentSelection({
    this.items = const [],
    this.failed = 0,
    this.capturedDates = const {},
  });

  final List<MediaAttachment> items;
  final int failed;
  final Map<String, DateTime> capturedDates;
}

/// 导入的克隆素材副本。原文件不动，副本由调用方用完删除。
class ImportedAudio {
  const ImportedAudio({
    required this.path,
    required this.durationMs,
    required this.displayName,
  });
  final String path;
  final int durationMs;
  final String displayName;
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
      capturedDates: {
        for (final raw in rawItems.cast<Map<Object?, Object?>>())
          if (raw['capturedDate'] case final String day)
            if (_captureDay(day) case final DateTime date)
              raw['id'] as String: date,
      },
      items: [
        for (final item in rawItems) _fromMap(item as Map<Object?, Object?>),
      ],
      failed: (value['failed'] as num?)?.toInt() ?? 0,
    );
  }

  /// 选择 mp3/m4a/wav，或含声音的视频并在原生侧抽出音轨。
  static Future<ImportedAudio?> importVoiceAudio() async {
    final value = await _channel.invokeMethod<Map<Object?, Object?>>(
      'pickAudio',
    );
    if (value == null) return null;
    final path = value['path'];
    if (path is! String || path.isEmpty) {
      throw const FormatException('导入结果缺少文件路径');
    }
    return ImportedAudio(
      path: path,
      durationMs: (value['durationMs'] as num?)?.toInt() ?? 0,
      displayName: value['displayName'] as String? ?? '导入音频',
    );
  }

  static DateTime? _captureDay(String raw) {
    final d = DateTime.tryParse(raw);
    if (d == null ||
        d.year < 1900 ||
        d.isAfter(DateTime.now()) ||
        d.toIso8601String().substring(0, 10) != raw)
      return null;
    return d;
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
