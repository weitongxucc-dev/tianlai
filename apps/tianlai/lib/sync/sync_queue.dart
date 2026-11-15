import 'dart:convert';
import 'dart:io';

import 'local_sync.dart';

abstract interface class SyncTransport {
  Future<void> send(SyncOperation operation);
}

class SyncQueueResult {
  const SyncQueueResult({required this.sent, required this.failed});

  final int sent;
  final int failed;
}

class LocalSyncQueue {
  LocalSyncQueue(this.store);

  final LocalSyncStore store;

  Future<SyncQueueResult> runOnce({
    required SyncTransport transport,
    DateTime? now,
    int limit = 10,
  }) async {
    final timestamp = now ?? DateTime.now();
    await store.recoverSending(now: timestamp);
    final due = await store.due(now: timestamp, limit: limit);
    var sent = 0;
    var failed = 0;
    for (final operation in due) {
      final claimed = await store.claim(operation.operationId, now: timestamp);
      if (claimed == null) continue;
      try {
        await transport.send(claimed);
        await store.markSuccess(claimed.operationId, now: timestamp);
        sent++;
      } catch (error) {
        await store.markFailure(claimed.operationId, error, now: timestamp);
        failed++;
      }
    }
    return SyncQueueResult(sent: sent, failed: failed);
  }
}

class SupabaseSyncConfig {
  const SupabaseSyncConfig({
    required this.projectUrl,
    required this.publishableKey,
    required this.ownerId,
    this.accessToken,
  });

  final String projectUrl;
  final String publishableKey;
  final String ownerId;
  final String? accessToken;

  bool get configured =>
      projectUrl.trim().isNotEmpty &&
      publishableKey.trim().isNotEmpty &&
      ownerId.trim().isNotEmpty;
}

class SupabaseNotConfigured implements Exception {
  const SupabaseNotConfigured();
  @override
  String toString() => 'Supabase 尚未配置项目 URL 和 publishable key';
}

class SupabaseSyncTransport implements SyncTransport {
  SupabaseSyncTransport(this.config, {HttpClient? client})
    : _client = client ?? HttpClient();

  final SupabaseSyncConfig config;
  final HttpClient _client;

  @override
  Future<void> send(SyncOperation operation) async {
    if (!config.configured) throw const SupabaseNotConfigured();
    final base = config.projectUrl.replaceFirst(RegExp(r'/+$'), '');
    final request = await _client.postUrl(
      Uri.parse('$base/rest/v1/sync_operations'),
    );
    request.headers
      ..set('apikey', config.publishableKey)
      ..set(
        HttpHeaders.authorizationHeader,
        'Bearer ${config.accessToken ?? config.publishableKey}',
      )
      ..set(HttpHeaders.contentTypeHeader, 'application/json')
      ..set('Prefer', 'resolution=merge-duplicates,return=minimal');
    request.write(
      jsonEncode({
        'operation_id': operation.operationId,
        'owner_id': config.ownerId,
        'entity_type': operation.entityType,
        'entity_id': operation.entityId,
        'kind': operation.kind,
        'payload': operation.payload,
        'payload_sha256': operation.payloadSha256,
        'base_revision': operation.baseRevision,
        'local_revision': operation.localRevision,
        'status': operation.status.name,
        'tombstone': operation.tombstone,
        'error': operation.error,
        'attempt_count': operation.attemptCount,
        'created_at': operation.createdAt.toUtc().toIso8601String(),
        'updated_at': operation.updatedAt.toUtc().toIso8601String(),
      }),
    );
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Supabase HTTP ${response.statusCode}: $body');
    }
  }
}
