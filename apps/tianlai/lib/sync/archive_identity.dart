import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Stable across key rotation, email changes and equivalent endpoint spellings.
/// A reverse proxy can host different projects under different base paths.
String syncProjectId(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      url != url.trim() ||
      url.contains('\\')) {
    throw const FormatException('云端服务地址无效。');
  }
  final base = uri.normalizePath().toString().replaceFirst(RegExp(r'/+$'), '');
  return sha256.convert(utf8.encode(base)).toString();
}

bool isSyncProjectId(String value) => RegExp(r'^[a-f0-9]{64}$').hasMatch(value);

String archiveDirectoryName(String projectId, String ownerId) {
  if (!isSyncProjectId(projectId) || ownerId.trim().isEmpty) {
    throw const FormatException('资料库归属无效。');
  }
  final identity = jsonEncode([projectId, ownerId]);
  return 'v1-${sha256.convert(utf8.encode(identity))}';
}
