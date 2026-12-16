import 'dart:async';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../media/attachment_store.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import 'shared_text.dart';

/// 原生侧已经复制到应用私有存储的一份分享原件。
class SharedMediaItem {
  const SharedMediaItem({
    required this.id,
    required this.path,
    required this.kind,
    required this.mime,
    required this.displayName,
    required this.width,
    required this.height,
    required this.durationMs,
  });

  final String id;
  final String path;
  final AttachmentKind kind;
  final String mime;
  final String displayName;
  final int width;
  final int height;
  final int durationMs;

  /// 平台数据缺字段或类型不支持时返回 null，由调用方说明失败。
  static SharedMediaItem? tryFromChannel(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final path = value['path'];
    final kindName = value['kind'];
    final mime = value['mime'];
    if (id is! String ||
        id.isEmpty ||
        path is! String ||
        path.isEmpty ||
        kindName is! String ||
        mime is! String ||
        mime.isEmpty) {
      return null;
    }
    final kind = AttachmentKind.values.asNameMap()[kindName];
    if (kind == null || kind == AttachmentKind.link) return null;
    return SharedMediaItem(
      id: id,
      path: path,
      kind: kind,
      mime: mime,
      displayName: value['displayName'] is String
          ? value['displayName'] as String
          : '',
      width: _intValue(value['width']),
      height: _intValue(value['height']),
      durationMs: _intValue(value['durationMs']),
    );
  }
}

/// 一次系统分享；同一批内容只生成一份草稿。
class SharedIntentBatch {
  const SharedIntentBatch({
    required this.id,
    required this.action,
    required this.mimeType,
    required this.text,
    required this.media,
    required this.errors,
    this.receivedAt,
  });

  final String id;
  final String action;
  final String mimeType;

  /// 原始分享文字，URL 也原样保留；不抓取页面，不发起网络请求。
  final String text;
  final List<SharedMediaItem> media;

  /// 原生侧复制失败等说明，草稿仍会保留其他可用内容。
  final List<String> errors;

  /// 系统分享发生的时间；冷启动晚些处理时用它作为草稿日期。
  final DateTime? receivedAt;

  factory SharedIntentBatch.fromChannel(Object? value) {
    if (value is! Map) {
      throw const FormatException('分享内容无法识别。');
    }
    final id = value['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('分享内容缺少标识。');
    }
    final rawMedia = value['media'];
    if (rawMedia != null && rawMedia is! List) {
      throw const FormatException('分享附件数据无法识别。');
    }
    final media = <SharedMediaItem>[];
    final errors = <String>[];
    final rawErrors = value['errors'];
    if (rawErrors is List) {
      for (final error in rawErrors) {
        if (error is String && error.isNotEmpty) errors.add(error);
      }
    }
    if (rawMedia is List) {
      for (final item in rawMedia) {
        final parsed = SharedMediaItem.tryFromChannel(item);
        if (parsed == null) {
          errors.add('有一份分享附件无法识别。');
        } else {
          media.add(parsed);
        }
      }
    }
    return SharedIntentBatch(
      id: id,
      action: value['action'] is String ? value['action'] as String : '',
      mimeType: value['mimeType'] is String ? value['mimeType'] as String : '',
      text: value['text'] is String ? value['text'] as String : '',
      media: List.unmodifiable(media),
      errors: List.unmodifiable(errors),
      receivedAt: value['receivedAt'] is num
          ? DateTime.fromMillisecondsSinceEpoch(
              (value['receivedAt'] as num).toInt(),
            )
          : null,
    );
  }
}

int _intValue(Object? value) => value is num ? value.toInt() : 0;

/// 收件箱的平台边界；测试用假实现替换 Android 通道。
abstract interface class ShareInboxSource {
  Future<List<Object?>> takePending();
  Future<void> acknowledge(String batchId);
  void listen(FutureOr<void> Function() onShare);
  void stopListening();
}

class MethodChannelShareInboxSource implements ShareInboxSource {
  const MethodChannelShareInboxSource();

  static const _channel = MethodChannel('app.yanzhen.tianlai/share');

  @override
  Future<List<Object?>> takePending() async {
    final value = await _channel.invokeMethod<Object?>('takePending');
    if (value is! List) return const [];
    return value.cast<Object?>();
  }

  @override
  Future<void> acknowledge(String batchId) async {
    await _channel.invokeMethod<Object?>('ack', {'id': batchId});
  }

  @override
  void listen(FutureOr<void> Function() onShare) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shareReceived') await onShare();
      return null;
    });
  }

  @override
  void stopListening() => _channel.setMethodCallHandler(null);
}

/// 新版纯文字批次保留在内存中，核对后仅在本人选择手札时入库。
/// 附件和老版本已入队的分享继续走原有草稿流。
///
/// 同一批次用草稿范围和手札 ID 识别重投。纯文字先从内存队列取出再核对，
/// 附件则在草稿落盘后才向原生确认。
class ShareInboxController {
  ShareInboxController({
    required this.repository,
    required this.source,
    required this.onDraft,
    required this.onFailure,
    this.onReviewText,
  });

  final RecordRepository repository;
  final ShareInboxSource source;
  final void Function(RecordDraft draft) onDraft;
  final void Function(String message) onFailure;
  final Future<String?> Function(String text, String batchId)? onReviewText;
  final _reviewed = <String>{};

  Future<void> _queue = Future.value();
  bool _started = false;
  bool _disposed = false;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    source.listen(() => unawaited(processPending()));
    unawaited(processPending());
  }

  Future<void> processPending() {
    if (_disposed) return Future.value();
    final next = _queue.then((_) => _drainPending());
    _queue = next.catchError((Object _) {
      _report('暂时无法读取分享内容，请回到原来的应用重新分享。');
    });
    return _queue;
  }

  Future<void> _drainPending() async {
    final pending = await source.takePending();
    for (final raw in pending) {
      if (_disposed) return;
      try {
        await _handle(raw);
      } on FormatException {
        _report('分享内容无法识别，请回到原来的应用重新选择。');
      } catch (_) {
        _report('未能确认是否保存成功。请先查看待办或手札草稿，找不到再重新分享。');
      }
    }
  }

  Future<void> _handle(Object? raw) async {
    final batch = SharedIntentBatch.fromChannel(raw);
    String body = batch.text;
    final reviewing = raw is Map && raw['reviewText'] == true;
    if (reviewing) {
      await source.acknowledge(batch.id);
      if (_disposed || !_reviewed.add(batch.id)) return;
      if (_reviewed.length > 64) _reviewed.remove(_reviewed.first);
      if (batch.errors.isNotEmpty ||
          batch.media.isNotEmpty ||
          body.trim().isEmpty ||
          body.length > 65536) {
        _report('这次没能读到文字。请回到原来的应用，选一段文字单独分享。');
        return;
      }
    }
    // 核对页也能直接建待办或追加到对话，重投已存手札的批次时要先拦住。
    final scope = 'share:${batch.id}';
    // 正式保存会在同一事务里移除草稿。只查两处的索引，不读取原文或比较内容。
    final entryId = const Uuid().v5(Namespace.url.value, 'tianlai:$scope');
    final existing = await repository.database.rawQuery(
      '''SELECT 1 FROM drafts WHERE scope = ?
         UNION ALL SELECT 1 FROM entries WHERE id = ? LIMIT 1''',
      [scope, entryId],
    );
    if (existing.isNotEmpty) {
      if (!reviewing) await source.acknowledge(batch.id);
      return;
    }
    if (reviewing) {
      if (_disposed) return;
      final reviewed = await onReviewText?.call(body, batch.id);
      if (_disposed || reviewed == null || reviewed.trim().isEmpty) return;
      if (sharedTextProblem(reviewed) case final problem?) {
        _report(problem);
        return;
      }
      body = reviewed;
    }
    var missing = batch.errors.length;
    final attachmentIds = <String>[];
    for (final item in batch.media) {
      try {
        final registered = await repository.attachments.find(item.id);
        final saved =
            registered ??
            await repository.attachments.registerCopied(
              id: item.id,
              filePath: item.path,
              kind: item.kind,
              mime: item.mime,
              displayName: item.displayName,
              width: item.width,
              height: item.height,
              durationMs: item.durationMs,
            );
        attachmentIds.add(saved.id);
      } catch (_) {
        missing++;
      }
    }

    if (batch.text.trim().isEmpty && attachmentIds.isEmpty) {
      await source.acknowledge(batch.id);
      _report(missing == 0 ? '这次分享没有可保存的文字或文件。' : '分享内容未能保存，可重新从来源 App 分享一次。');
      return;
    }

    final draft = RecordDraft(
      id: const Uuid().v4(),
      scope: scope,
      kind: DraftKind.create,
      entryId: entryId,
      targetId: null,
      baseRevision: null,
      occurredAt: batch.receivedAt ?? DateTime.now(),
      title: '',
      body: body,
      forXiaotong: true,
      allowAi: true,
      attachmentIds: List.unmodifiable(attachmentIds),
    );
    await repository.saveDraft(draft);
    if (!reviewing) await source.acknowledge(batch.id);
    onDraft(draft);
    if (missing > 0) {
      _report('草稿已保存，部分附件没有加进来。请核对草稿后单独分享缺少的附件。');
    }
  }

  void _report(String message) {
    if (!_disposed) onFailure(message);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    source.stopListening();
  }
}
