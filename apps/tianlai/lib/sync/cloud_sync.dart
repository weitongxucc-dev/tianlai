import 'dart:io';

import '../records/record_repository.dart';
import 'local_sync.dart';
import 'supabase_auth.dart';
import 'supabase_session_store.dart';
import 'sync_queue.dart';

/// Connects the signed-in Supabase Auth session with the local sync queue.
///
/// Responsibilities: password login, token refresh before sending, the
/// account-isolation boundary (one local database belongs to exactly one
/// cloud account) and one bounded queue pass. Everything stays local until a
/// complete project configuration and session exist.
class CloudSync {
  CloudSync(
    this.repository, {
    SupabaseProject? project,
    SupabaseSessionStore? sessionStore,
    HttpClient? client,
    DateTime Function()? now,
  }) : _projectOverride = project,
       _sessionStore = sessionStore ?? supabaseSessionDevice,
       _client = client,
       _now = now ?? DateTime.now;

  final RecordRepository repository;
  final SupabaseProject? _projectOverride;
  final SupabaseSessionStore _sessionStore;
  final HttpClient? _client;
  final DateTime Function() _now;

  SupabaseProject? get project =>
      _projectOverride ?? SupabaseProject.fromEnvironment();

  SupabaseAuthClient _authClient(SupabaseProject project) => SupabaseAuthClient(
    projectUrl: project.projectUrl,
    publishableKey: project.publishableKey,
    client: _client,
    now: _now,
  );

  /// The stored session without any network activity, for display only.
  Future<SupabaseAuthSession?> storedSession() => _sessionStore.read();

  /// Reads the stored session and renews it when the access token is about to
  /// expire. Returns null when nobody has signed in on this device.
  Future<SupabaseAuthSession?> currentSession() async {
    final session = await _sessionStore.read();
    if (session == null) return null;
    if (!session.needsRefresh(_now())) return session;
    final target = project;
    if (target == null) return session;
    final renewed = await _authClient(target).refresh(session);
    await _sessionStore.save(renewed);
    return renewed;
  }

  /// Signs the owner in with email and password. Refuses to sign in a second
  /// account while the local database is already bound to another owner, so
  /// pending operations can never leak across accounts.
  Future<SupabaseAuthSession> login(String email, String password) async {
    final target = project;
    if (target == null) throw const SupabaseNotConfigured();
    final session = await _authClient(target).loginWithPassword(email, password);
    return _storeSession(session);
  }

  /// Creates the owner account on first use and stores the first session.
  Future<SupabaseAuthSession> signUp(String email, String password) async {
    final target = project;
    if (target == null) throw const SupabaseNotConfigured();
    final session = await _authClient(target).signUp(email, password);
    return _storeSession(session);
  }

  Future<SupabaseAuthSession> _storeSession(SupabaseAuthSession session) async {
    final bound = await repository.sync.boundOwner();
    if (bound != null && bound != session.ownerId) {
      throw SyncOwnerMismatch(bound, session.ownerId);
    }
    await _sessionStore.save(session);
    return session;
  }

  /// Signs out and keeps every local record. Server sign-out is best effort;
  /// the stored session is always removed.
  Future<void> logout() async {
    final target = project;
    final session = await _sessionStore.read();
    if (target != null && session != null) {
      try {
        await _authClient(target).signOut(session);
      } on Exception {
        // The refresh token may already be invalid; local sign-out continues.
      }
    }
    await _sessionStore.clear();
  }

  /// Runs one bounded queue pass with the signed-in session. Returns null
  /// when the project is not configured or nobody signed in yet.
  Future<SyncQueueResult?> syncNow() async {
    final target = project;
    if (target == null) return null;
    final session = await currentSession();
    if (session == null) return null;
    return repository.syncOnce(
      config: SupabaseSyncConfig(
        projectUrl: target.projectUrl,
        publishableKey: target.publishableKey,
        ownerId: session.ownerId,
        accessToken: session.accessToken,
      ),
      client: _client,
    );
  }

  Future<int> pendingCount() async {
    final pending = await repository.sync.pending();
    return pending.length;
  }

  /// 最近同步操作，供状态列表展示。
  Future<List<SyncOperation>> recentOperations({int limit = 20}) =>
      repository.sync.recent(limit: limit);

  /// 单条重试：沿用原 operationId，仅把这一条重新发送一次，
  /// 不触发队列里其他条目。
  Future<SyncQueueResult?> retryOperation(String operationId) async {
    final config = await _sessionConfig();
    if (config == null) return null;
    final restored = await repository.sync.retry(operationId);
    if (restored == null) return const SyncQueueResult(sent: 0, failed: 0);
    return repository.syncQueue.runOnce(
      transport: SupabaseSyncTransport(config, client: _client),
      only: {operationId},
    );
  }

  /// 全部重试：清空退避时间后整队列再跑一轮。
  Future<SyncQueueResult?> retryAll() async {
    final config = await _sessionConfig();
    if (config == null) return null;
    await repository.sync.retryAll();
    return repository.syncQueue.runOnce(
      transport: SupabaseSyncTransport(config, client: _client),
    );
  }

  /// 重试路径需要与 syncOnce 一致的账号隔离检查：本机数据库只能上传到
  /// 已绑定的同一个账号。
  Future<SupabaseSyncConfig?> _sessionConfig() async {
    final target = project;
    if (target == null) return null;
    final session = await currentSession();
    if (session == null) return null;
    final bound = await repository.sync.boundOwner();
    if (bound != null && bound != session.ownerId) {
      throw SyncOwnerMismatch(bound, session.ownerId);
    }
    return SupabaseSyncConfig(
      projectUrl: target.projectUrl,
      publishableKey: target.publishableKey,
      ownerId: session.ownerId,
      accessToken: session.accessToken,
    );
  }
}
