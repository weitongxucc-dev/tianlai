import 'dart:async';
import 'dart:io';

import '../ai/ai_config_device.dart';
import '../connectors/connector_contract.dart';
import '../records/personal_profile.dart';
import '../records/record.dart';
import '../sync/supabase_auth.dart';

/// Guidance for shared failure widgets. Unknown exceptions only use the
/// recovery copy at the point of display.
String? userFailureGuidance(Object error) => switch (error) {
  TimeoutException() => '等候时间太长。请稍后再试。',
  SocketException() => '暂时连不上网络。请检查网络连接后再试。',
  ConnectorAuthExpired() => '授权已过期或权限不足。请重新连接后再试。',
  ConnectorRateLimited() => '服务暂时繁忙。请稍后再试。',
  ConnectorRevoked() => '授权已撤销。请重新连接后再试。',
  AiConfigUnavailable() => '当前资料库的在线服务设置不可用。请重新打开后再试。',
  ProfileChanged() => '设置已更新。请重新核对后再保存。',
  SupabaseAuthError(:final message) => _businessGuidance(message),
  RecordConflict(:final message) => _businessGuidance(message),
  String() => _businessGuidance(error),
  FormatException(:final message, source: null, offset: null)
      when _formatGuidance.contains(message) =>
    message,
  _ => null,
};

// These callers use FormatException for local validation. Other format
// exceptions can contain fragments of files and service responses.
const _formatGuidance = {
  '未获麦克风权限，仍可键入文字。',
  '请重新核对计划的读取范围。',
  '请重新核对每一步要读取的资料，再创建任务。',
  '云端服务地址无效。',
};

// Some existing callers pass authored copy or a RecordConflict's message as
// a String. Keep its Chinese text and ordinary quantities, with a narrow
// character set that also excludes paths, identifiers, and structured data.
final _businessCopy = RegExp(
  r'^[\u3400-\u9FFF](?:[\u3400-\u9FFF0-9 ，。！？、；（）「」“”–—.%％]|kg|mmHg|次/分)*$',
);
final _diagnosticTerms = RegExp(r'错误码|状态码|内部字段|堆栈|数据库|接口|工具参数|(?:错误|状态)[ ]*\d');

String? _businessGuidance(String message) {
  final text = message.trim();
  return _businessCopy.hasMatch(text) && !_diagnosticTerms.hasMatch(text)
      ? text
      : null;
}
