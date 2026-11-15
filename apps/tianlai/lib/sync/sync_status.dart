import 'dart:convert';

import 'local_sync.dart';

/// 用户可见的同步阶段。内部状态有四种，界面只呈现这四个词。
enum SyncStage { pending, uploading, uploaded, failed }

/// 失败分类对应的中文文案和可执行的下一步。
class SyncFailureCopy {
  const SyncFailureCopy(this.label, this.nextStep);

  final String label;
  final String nextStep;
}

const Map<SyncFailureKind, SyncFailureCopy> syncFailureCopy = {
  SyncFailureKind.network: SyncFailureCopy('网络不可用', '检查网络后点“重试”，记录仍在本机。'),
  SyncFailureKind.authExpired: SyncFailureCopy('登录已失效', '重新登录后继续上传，本机记录不会丢失。'),
  SyncFailureKind.serverRejected: SyncFailureCopy('服务器拒绝', '稍后点“重试”；若持续失败，先保留本机记录。'),
  SyncFailureKind.contentInvalid: SyncFailureCopy('内容校验未通过', '在本机打开这条记录重新保存后再重试。'),
  SyncFailureKind.unknown: SyncFailureCopy('同步未完成', '稍后点“重试”，记录仍在本机。'),
};

SyncFailureCopy describeFailureKind(SyncFailureKind kind) =>
    syncFailureCopy[kind] ?? syncFailureCopy[SyncFailureKind.unknown]!;

/// 单条同步操作的用户可见描述。不包含异常堆栈，也不再暴露内部枚举名。
class SyncOperationView {
  const SyncOperationView({
    required this.operationId,
    required this.stage,
    required this.stageLabel,
    required this.title,
    required this.failureKind,
    required this.failureLabel,
    required this.nextStep,
    required this.canRetry,
  });

  final String operationId;
  final SyncStage stage;
  final String stageLabel;

  /// 记录标题；内容为空时退回到一个中性描述。
  final String title;
  final SyncFailureKind? failureKind;
  final String? failureLabel;
  final String? nextStep;
  final bool canRetry;
}

const Map<SyncOperationStatus, SyncStage> _stageByStatus = {
  SyncOperationStatus.pending: SyncStage.pending,
  SyncOperationStatus.sending: SyncStage.uploading,
  SyncOperationStatus.succeeded: SyncStage.uploaded,
  SyncOperationStatus.failed: SyncStage.failed,
  SyncOperationStatus.conflict: SyncStage.failed,
};

const Map<SyncStage, String> _labelByStage = {
  SyncStage.pending: '待上传',
  SyncStage.uploading: '上传中',
  SyncStage.uploaded: '已上传',
  SyncStage.failed: '失败',
};

SyncOperationView describeSyncOperation(SyncOperation operation) {
  final stage = _stageByStatus[operation.status] ?? SyncStage.pending;
  final failureKind = stage == SyncStage.failed
      ? (operation.failureKind ?? SyncFailureKind.unknown)
      : null;
  final failure = failureKind == null
      ? null
      : describeFailureKind(failureKind);
  return SyncOperationView(
    operationId: operation.operationId,
    stage: stage,
    stageLabel: _labelByStage[stage]!,
    title: _titleOf(operation),
    failureKind: failureKind,
    failureLabel: failure?.label,
    nextStep: failure?.nextStep,
    canRetry: stage == SyncStage.failed || stage == SyncStage.pending,
  );
}

/// 从入队 payload 里取一个可读标题。解析失败时不抛异常，
/// 用一条中性描述占位，界面照常显示状态。
String _titleOf(SyncOperation operation) {
  final fallback = switch (operation.kind) {
    'delete' => '一条删除操作',
    'upload' => '一份随记录上传的媒体',
    _ => '一条记录',
  };
  if (operation.payload.trim().isEmpty) return fallback;
  try {
    final decoded = jsonDecode(operation.payload);
    if (decoded is! Map) return fallback;
    final title = decoded['title'];
    final body = decoded['body'];
    final text = (title is String && title.trim().isNotEmpty)
        ? title.trim()
        : (body is String ? body.trim() : '');
    if (text.isEmpty) return fallback;
    final flattened = text.replaceAll(RegExp(r'\s+'), ' ');
    return flattened.length > 24
        ? '${flattened.substring(0, 24)}…'
        : flattened;
  } on FormatException {
    return fallback;
  }
}

/// 队列整体文案：有待重试项时给出数量，全部完成时如实说明。
String describeQueueSummary(List<SyncOperation> operations) {
  if (operations.isEmpty) return '还没有需要同步的内容。';
  var pending = 0;
  var failed = 0;
  var uploaded = 0;
  for (final operation in operations) {
    switch (_stageByStatus[operation.status]) {
      case SyncStage.failed:
        failed++;
      case SyncStage.uploaded:
        uploaded++;
      default:
        pending++;
    }
  }
  if (failed > 0) return '$pending 条待上传，$failed 条失败待重试，$uploaded 条已上传。';
  if (pending > 0) return '$pending 条待上传，$uploaded 条已上传。';
  return '$uploaded 条已全部上传。';
}
