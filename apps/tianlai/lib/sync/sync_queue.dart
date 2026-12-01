import 'dart:convert';
import 'dart:io';

import 'local_sync.dart';

abstract interface class SyncTransport {
  Future<void> send(SyncOperation operation);
}

class SyncQueueResult {
  const SyncQueueResult({
    required this.sent,
    required this.failed,
    this.received = 0,
    this.waiting = 0,
    this.conflicts = 0,
  });

  final int sent;
  final int failed;
  final int received;
  final int waiting;
  final int conflicts;
}

class LocalSyncQueue {
  LocalSyncQueue(this.store);

  final LocalSyncStore store;

  Future<SyncQueueResult> runOnce({
    required SyncTransport transport,
    DateTime? now,
    int limit = 10,
    Set<String>? only,
  }) async {
    final timestamp = now ?? DateTime.now();
    await store.recoverSending(now: timestamp);
    final due = only == null
        ? await store.due(now: timestamp, limit: limit)
        : await store.dueIds(only, now: timestamp);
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

/// Project-level build configuration: the public endpoint and publishable
/// key. Owner identity and the access token come from the signed-in Supabase
/// Auth session, not from build flags.
class SupabaseProject {
  const SupabaseProject({
    required this.projectUrl,
    required this.publishableKey,
  });

  final String projectUrl;
  final String publishableKey;

  static SupabaseProject? fromEnvironment() {
    const projectUrl = String.fromEnvironment('SUPABASE_URL');
    const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    if (projectUrl.trim().isEmpty || publishableKey.trim().isEmpty) {
      return null;
    }
    return SupabaseProject(
      projectUrl: projectUrl,
      publishableKey: publishableKey,
    );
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

  /// Builds a configuration from `--dart-define` values without placing any
  /// project credential in the repository. The publishable key is safe for a
  /// mobile client; the access token must come from Supabase Auth and is
  /// intentionally optional so the app can continue working offline.
  static SupabaseSyncConfig? fromEnvironment() {
    const projectUrl = String.fromEnvironment('SUPABASE_URL');
    const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    const ownerId = String.fromEnvironment('SUPABASE_OWNER_ID');
    const accessToken = String.fromEnvironment('SUPABASE_ACCESS_TOKEN');
    if (projectUrl.trim().isEmpty ||
        publishableKey.trim().isEmpty ||
        ownerId.trim().isEmpty) {
      return null;
    }
    return SupabaseSyncConfig(
      projectUrl: projectUrl,
      publishableKey: publishableKey,
      ownerId: ownerId,
      accessToken: accessToken.trim().isEmpty ? null : accessToken,
    );
  }

  bool get configured =>
      projectUrl.trim().isNotEmpty &&
      publishableKey.trim().isNotEmpty &&
      ownerId.trim().isNotEmpty;

  bool get authenticated =>
      configured && accessToken?.trim().isNotEmpty == true;
}

class SupabaseNotConfigured implements Exception {
  const SupabaseNotConfigured();
  @override
  String toString() => 'Supabase 尚未配置项目 URL 和 publishable key';
}

class SupabaseAuthRequired implements Exception {
  const SupabaseAuthRequired();
  @override
  String toString() => 'Supabase 尚未获得 Auth access token，队列保持本地待同步。';
}

class SupabaseSyncTransport implements SyncTransport {
  SupabaseSyncTransport(this.config, {HttpClient? client})
    : _client = client ?? HttpClient();

  final SupabaseSyncConfig config;
  final HttpClient _client;

  @override
  Future<void> send(SyncOperation operation) async {
    if (!config.configured) throw const SupabaseNotConfigured();
    if (!config.authenticated) throw const SupabaseAuthRequired();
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
      ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8')
      ..set('Prefer', 'resolution=merge-duplicates,return=minimal');
    // Write UTF-8 bytes directly: HttpClientRequest.write falls back to
    // latin1 whenever the request has no charset, which rejects Chinese text.
    request.add(
      utf8.encode(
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
      ),
    );
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Supabase HTTP ${response.statusCode}: $body');
    }
  }
}
