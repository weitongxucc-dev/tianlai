import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../life/life_store.dart';
import '../records/record_repository.dart';
import 'agent_cloud_sync.dart';
import 'archive_identity.dart';
import 'incoming_records.dart';
import 'local_sync.dart';
import 'media_cloud_sync.dart';
import 'supabase_auth.dart';
import 'supabase_session_store.dart';
import 'sync_queue.dart';

/// Shared by all entry points using the same device session. Only local
/// credential access is serialized. Invalidate local work before remote logout.
class _SessionLifecycle {
  int version = 0;
  Future<void> _tail = Future.value();

  Future<T> write<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    // The caller receives the original failure. Keep the queue usable after it.
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  void check(int ticket) {
    if (ticket != version) throw const SyncSessionEnded();
  }
}

class CloudSyncSummary {
  const CloudSyncSummary({
    required this.session,
    required this.owner,
    this.needsProjectConfirmation = false,
    required this.pending,
    required this.queue,
    required this.conflicts,
    required this.originals,
    required this.lastRun,
  });
  final ({String ownerId, String email})? session;
  final String? owner;
  final bool needsProjectConfirmation;
  bool get needsConfirmation => owner == null || needsProjectConfirmation;
  final int pending;
  final List<SyncOperation> queue;
  final List<Map<String, Object?>> conflicts;
  final List<BackupOriginal> originals;
  final String? lastRun;
  int get pendingMedia => originals
      .where((m) => m.state != null && m.state != SyncMediaState.ready)
      .length;
}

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
       _sessionStore =
           sessionStore ?? sessionStoreForArchive(repository.credentialScope),
       _client = client,
       _now = now ?? DateTime.now;

  final RecordRepository repository;
  final SupabaseProject? _projectOverride;
  final SupabaseSessionStore _sessionStore;
  final HttpClient? _client;
  final DateTime Function() _now;
  static final _activePasses = Expando<Future<void>>();
  static final _lifecycles = Expando<_SessionLifecycle>();
  _SessionLifecycle get _session =>
      _lifecycles[_sessionStore] ??= _SessionLifecycle();

  AgentCloudSync get agentLife => AgentCloudSync(repository.sync);

  SupabaseProject? get project =>
      _projectOverride ?? SupabaseProject.fromEnvironment();

  SupabaseAuthClient _authClient(SupabaseProject project) => SupabaseAuthClient(
    projectUrl: project.projectUrl,
    publishableKey: project.publishableKey,
    client: _client,
    now: _now,
  );

  /// The stored session without any network activity, for display only.
  Future<SupabaseAuthSession?> storedSession() async {
    // Offline archives have no project to match. Do not touch device credentials.
    if (project == null) return null;
    final ticket = _session.version;
    final value = await _session.write(_sessionStore.read);
    if (ticket != _session.version || value == null || !_belongsHere(value)) {
      return null;
    }
    return value;
  }

  bool _belongsHere(SupabaseAuthSession session) {
    final target = project;
    return target != null &&
        target.projectUrl.trim().isNotEmpty &&
        session.projectId == syncProjectId(target.projectUrl);
  }

  Future<String?> _checkProject(SupabaseProject target) async {
    final binding = await LocalSyncStore.readBinding(repository.database);
    if (binding.project != null &&
        binding.project != syncProjectId(target.projectUrl)) {
      throw const SyncInputRejected('本机资料已关联其他云端服务，请使用原服务。');
    }
    return binding.owner;
  }

  /// Reads the stored session and renews it when the access token is about to
  /// expire. Returns null when nobody has signed in on this device.
  Future<SupabaseAuthSession?> currentSession() async {
    final ticket = _session.version;
    final session = await storedSession();
    if (session == null) return null;
    await _checkOwner(session.ownerId);
    if (ticket != _session.version) return null;
    if (!session.needsRefresh(_now())) return session;
    final target = project;
    if (target == null || !await hasCloudNetwork(target.projectUrl)) {
      return session;
    }
    if (ticket != _session.version) return null;
    final renewed = await _authClient(target).refresh(session);
    if (ticket != _session.version) return null;
    if (renewed.ownerId != session.ownerId) {
      throw SyncOwnerMismatch(session.ownerId, renewed.ownerId);
    }
    return _storeSession(renewed, ticket, refreshing: true);
  }

  /// Signs the owner in with email and password. Refuses to sign in a second
  /// account while the local database is already bound to another owner, so
  /// pending operations can never leak across accounts.
  Future<SupabaseAuthSession> login(String email, String password) async {
    final ticket = _session.version;
    final target = project;
    if (target == null) throw const SupabaseNotConfigured();
    await _checkProject(target);
    _session.check(ticket);
    final session = await _authClient(
      target,
    ).loginWithPassword(email, password);
    return _storeSession(session, ticket);
  }

  /// Creates the owner account on first use and stores the first session.
  Future<SupabaseAuthSession> signUp(String email, String password) async {
    final ticket = _session.version;
    final target = project;
    if (target == null) throw const SupabaseNotConfigured();
    if (await repository.sync.boundOwner() != null) {
      throw const SyncInputRejected('这份本机资料已绑定账号，请用原账号登录。');
    }
    _session.check(ticket);
    final session = await _authClient(target).signUp(email, password);
    return _storeSession(session, ticket);
  }

  Future<SupabaseAuthSession> _storeSession(
    SupabaseAuthSession session,
    int ticket, {
    bool refreshing = false,
  }) => _session.write(() async {
    _session.check(ticket);
    await _checkOwner(session.ownerId);
    _session.check(ticket);
    await _sessionStore.save(session);
    _session.check(ticket);
    if (!refreshing) _session.version++;
    return session;
  });

  /// The owner shown at confirmation must still be the authenticated owner.
  /// Neither a stored session nor a background sync is permission to adopt a DB.
  Future<void> confirmArchiveOwner(String expectedOwner) async {
    final ticket = _session.version;
    final target = project;
    final verified = await currentSession();
    if (target == null ||
        target.projectUrl.trim().isEmpty ||
        target.publishableKey.trim().isEmpty ||
        verified == null ||
        verified.accessToken.trim().isEmpty ||
        verified.needsRefresh(_now()) ||
        verified.ownerId != expectedOwner ||
        expectedOwner.trim().isEmpty) {
      throw const SyncInputRejected('账号已变化或已过期，请重新核对。');
    }
    await _session.write(() async {
      _session.check(ticket);
      final current = await _sessionStore.read();
      _session.check(ticket);
      if (current == null ||
          !_belongsHere(current) ||
          current.ownerId != expectedOwner ||
          current.accessToken != verified.accessToken) {
        throw const SyncInputRejected('账号已变化，请重新核对。');
      }
      await repository.sync.bindOwner(
        expectedOwner,
        projectUrl: target.projectUrl,
      );
    });
    repository.notifyChanged();
  }

  Future<void> _checkOwner(String ownerId) async {
    final bound = await _checkProject(project!);
    if (bound != null && bound != ownerId) {
      throw SyncOwnerMismatch(bound, ownerId);
    }
  }

  /// Signs out and keeps every local record. Server sign-out is best effort;
  /// the stored session is always removed.
  Future<void> logout() async {
    _session.version++;
    final target = project;
    final session = await _session.write(() async {
      final previous = await _sessionStore.read();
      if (previous != null && !_belongsHere(previous)) return null;
      await _sessionStore.clear();
      return previous;
    });
    repository.notifyChanged();
    if (target != null && session != null) {
      try {
        await _authClient(
          target,
        ).signOut(session).timeout(const Duration(seconds: 8));
      } on Exception {
        // The refresh token may already be invalid; local sign-out continues.
      }
    }
  }

  /// Runs one bounded queue pass with the signed-in session. Returns null
  /// when the project is not configured or nobody signed in yet.
  Future<SyncQueueResult?> syncNow({bool online = true}) => _serialize(
    () async {
      final config = await _sessionConfig(online: online);
      if (config == null) return null;
      try {
        final uploaded = await repository.syncQueue.runOnce(
          transport: SupabaseSyncTransport(config, client: _client),
          isActive: config.isActive,
        );
        if (!config.active) return null;
        final pulled = await pullRecords(repository, config, client: _client);
        if (!config.active) return null;
        final replayed = await agentLife.replayIncoming(
          config.ownerId,
          checkActive: config.checkActive,
          applyDomain: LifeStore.applyIncoming,
        );
        if (!config.active) return null;
        await MediaCloudSync(
          repository.sync,
          config: config,
          client: _client,
        ).uploadSelected();
        if (!config.active) return null;
        final result = SyncQueueResult(
          sent: uploaded.sent,
          failed: uploaded.failed,
          received: pulled.applied + replayed.applied,
          waiting: pulled.waiting - replayed.processed,
          conflicts: pulled.conflicts + replayed.conflicts,
        );
        await _recordRun(
          '已推送 ${result.sent} 条，收到 ${result.received} 条，失败 ${result.failed} 条',
        );
        return result;
      } on SyncSessionEnded {
        return null;
      } on Exception {
        await _recordRun('同步中断，可重新同步');
        rethrow;
      } finally {
        repository.notifyChanged();
      }
    },
  );

  Future<void> _recordRun(String status) async {
    final time = _now().toLocal().toString().split('.').first;
    await repository.database.insert('sync_settings', {
      'key': 'last_sync',
      'value': '$time · $status',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> selectMedia(String id, bool selected) => _serialize(() async {
    final ticket = _session.version;
    final session = await storedSession();
    if (session == null || project == null) {
      throw const SyncInputRejected('请先登录云端账号。');
    }
    await repository.sync.requireOwner(
      session.ownerId,
      projectUrl: project!.projectUrl,
    );
    _session.check(ticket);
    await MediaCloudSync(
      repository.sync,
    ).selectOriginal(id, selected, checkActive: () => _session.check(ticket));
    repository.notifyChanged();
    if (selected) {
      _session.check(ticket);
      final config = await _sessionConfig(online: true);
      if (config == null) return;
      await MediaCloudSync(
        repository.sync,
        config: config,
        client: _client,
      ).uploadSelected(only: id);
      repository.notifyChanged();
    }
  });

  static const _pendingFilter = "status IN ('pending','sending','failed')";
  Future<int> pendingCount() async => Sqflite.firstIntValue(
    await repository.database.rawQuery(
      'SELECT COUNT(*) FROM sync_operations WHERE $_pendingFilter',
    ),
  )!;

  Future<CloudSyncSummary> summary() async {
    final session = await storedSession();
    return repository.database.transaction((txn) async {
      final settings = {
        for (final row in await txn.query('sync_settings'))
          row['key']: row['value'] as String,
      };
      final pending = Sqflite.firstIntValue(
        await txn.rawQuery(
          'SELECT COUNT(*) FROM sync_operations WHERE $_pendingFilter',
        ),
      )!;
      final operations = await txn.query(
        'sync_operations',
        where: _pendingFilter,
        orderBy: 'updated_at, operation_id',
        limit: 30,
      );
      final conflicts = <Map<String, Object?>>[];
      final ownerId = settings['owner_id'];
      final inbox = ownerId == null
          ? const <Map<String, Object?>>[]
          : await txn.query(
              'sync_inbox',
              where: 'owner_id = ? AND state = ?',
              whereArgs: [ownerId, 'conflict'],
            );
      final byConflictId = <String, Map<String, Object?>>{};
      for (final row in inbox) {
        final envelope =
            jsonDecode(row['envelope'] as String) as Map<String, Object?>;
        final item = <String, Object?>{
          ...row,
          'entity_type': envelope['entity_type'],
          'entity_id': envelope['entity_id'],
          'remote_revision': envelope['local_revision'],
        };
        conflicts.add(item);
        byConflictId['agent-life:${row['operation_id']}'] = item;
      }
      for (final row in await txn.query(
        'sync_conflicts',
        where: "status = 'open'",
      )) {
        final item = byConflictId[row['id']];
        if (item == null) {
          conflicts.add(row);
        } else {
          item['local_revision'] = row['local_revision'];
        }
      }
      return CloudSyncSummary(
        session: session == null
            ? null
            : (ownerId: session.ownerId, email: session.email),
        owner: settings['owner_id'],
        needsProjectConfirmation: settings['project_id'] == null,
        pending: pending,
        queue: operations.map(SyncOperation.fromRow).toList(),
        conflicts: conflicts,
        originals: await MediaCloudSync.originalsOn(txn),
        lastRun: settings['last_sync'],
      );
    });
  }

  /// 最近同步操作，供状态列表展示。
  Future<List<SyncOperation>> recentOperations({int limit = 20}) =>
      repository.sync.recent(limit: limit);

  /// 单条重试：沿用原 operationId，仅把这一条重新发送一次，
  /// 不触发队列里其他条目。
  Future<SyncQueueResult?> retryOperation(
    String operationId, {
    bool online = true,
  }) => _serialize(() async {
    final config = await _sessionConfig(online: online);
    if (config == null) return null;
    if ((await repository.sync.get(operationId))?.status ==
        SyncOperationStatus.conflict) {
      throw const SyncOperationConflict('双方版本已保留，请核对后再操作。');
    }
    final restored = await repository.sync.retry(operationId);
    if (restored == null) return const SyncQueueResult(sent: 0, failed: 0);
    return repository.syncQueue.runOnce(
      transport: SupabaseSyncTransport(config, client: _client),
      isActive: config.isActive,
      only: {operationId},
    );
  });

  /// 全部重试：清空退避时间后整队列再跑一轮。
  Future<SyncQueueResult?> retryAll({bool online = true}) =>
      _serialize(() async {
        final config = await _sessionConfig(online: online);
        if (config == null) return null;
        await repository.database.update('sync_operations', {
          'status': 'pending',
          'next_attempt_at': null,
        }, where: "status = 'failed'");
        return repository.syncQueue.runOnce(
          transport: SupabaseSyncTransport(config, client: _client),
          isActive: config.isActive,
        );
      });

  Future<SupabaseSyncConfig?> _sessionConfig({required bool online}) async {
    final ticket = _session.version;
    final target = project;
    if (!online ||
        target == null ||
        target.projectUrl.trim().isEmpty ||
        target.publishableKey.trim().isEmpty ||
        !await hasCloudNetwork(target.projectUrl)) {
      return null;
    }
    if ((await LocalSyncStore.readBinding(repository.database)).project ==
            null ||
        ticket != _session.version) {
      return null;
    }
    final session = await currentSession();
    if (session == null ||
        session.ownerId.trim().isEmpty ||
        session.accessToken.trim().isEmpty) {
      return null;
    }
    await repository.sync.requireOwner(
      session.ownerId,
      projectUrl: project!.projectUrl,
    );
    if (ticket != _session.version) return null;
    return SupabaseSyncConfig(
      isActive: () => ticket == _session.version,
      projectUrl: target.projectUrl,
      publishableKey: target.publishableKey,
      ownerId: session.ownerId,
      accessToken: session.accessToken,
    );
  }

  // Separate CloudSync instances can use the same repository. Keep recovery
  // from claiming an operation that another pass is still sending.
  Future<T> _serialize<T>(Future<T> Function() run) async {
    final ticket = _session.version;
    final db = repository.database;
    final previous = _activePasses[db];
    final finished = Completer<void>();
    _activePasses[db] = finished.future;
    try {
      if (previous != null) await previous;
      _session.check(ticket);
      return await run();
    } finally {
      finished.complete();
      if (identical(_activePasses[db], finished.future)) {
        _activePasses[db] = null;
      }
    }
  }
}
