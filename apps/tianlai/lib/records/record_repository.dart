import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as paths;

import '../media/attachment_store.dart';
import '../media/recording_store.dart';
import '../album/album_store.dart';
import '../album/album_stories.dart';
import '../agent/agent_memory_governance.dart';
import '../agent/agent_runtime.dart';
import '../agent/agent_scheduler.dart';
import '../companion/companion_memory.dart';
import '../companion/conversation.dart';
import '../connectors/connector_credential_store.dart';
import '../connectors/connector_registry.dart';
import '../ai/ai_config_device.dart';
import '../ai/ai_services.dart';
import '../life/life_store.dart';
import '../sync/local_sync.dart';
import '../sync/supabase_auth.dart';
import 'archive_storage.dart';
import '../sync/sync_queue.dart';
import '../voice/voice_store.dart';
import 'record.dart';
import 'personal_profile.dart';

enum RecordCategory { all, audio, keepsakes, songs }

class RecordRepository extends ChangeNotifier {
  RecordRepository._(
    this._database,
    this.recordings,
    this._profile,
    this.credentialScope,
  ) : attachments = AttachmentStore(
        _database,
        Directory(paths.dirname(_database.path)),
      ) {
    album = AlbumStore(_database, attachments);
    ai = AiStore(_database);
    aiConfig = AiConfigDevice(archiveScope: credentialScope);
    sync = LocalSyncStore(_database);
    syncQueue = LocalSyncQueue(sync);
    voices = VoiceStore(
      _database,
      Directory(paths.join(paths.dirname(_database.path), 'voice')),
    );
    agent = AgentRuntime(this);
    memoryGovernance = AgentMemoryGovernance(agent);
    scheduler = AgentScheduler(agent);
    connectors = ConnectorRegistry(
      _database,
      DeviceConnectorCredentialStore(archiveScope: credentialScope),
    );
  }

  /// Count the same primary records as the unfiltered journal, without loading bodies.
  Future<int> journalCount() async {
    final filters = _listFilters(search: '');
    final result = await database.rawQuery(
      "SELECT COUNT(*) AS total FROM entries entry WHERE ${filters.conditions.join(' AND ')}",
      filters.arguments,
    );
    return result.single['total'] as int;
  }

  final Database _database;
  final String? credentialScope;
  PersonalProfile _profile;
  PersonalProfile get profile => _profile;

  Future<void> saveProfile(
    PersonalProfile profile, {
    int? expectedRevision,
  }) async {
    _profile = await profile.save(
      _database,
      expectedRevision: expectedRevision ?? _profile.revision,
    );
    notifyListeners();
  }

  final RecordingStore recordings;
  final AttachmentStore attachments;
  late final AlbumStore album;
  late final AiStore ai;
  late final AiConfigDevice aiConfig;
  late final LocalSyncStore sync;
  late final LocalSyncQueue syncQueue;
  late final VoiceStore voices;
  late final AgentRuntime agent;
  late final AgentMemoryGovernance memoryGovernance;
  late final AgentScheduler scheduler;
  late final ConnectorRegistry connectors;

  Database get database => _database;

  Directory get supportDirectory => Directory(paths.dirname(_database.path));

  Future<void> deferCompanionLead(String leadId, DateTime deferredAt) async {
    await _database.insert('companion_deferred_leads', {
      'lead_id': leadId,
      'deferred_at': deferredAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Set<String>> deferredCompanionLeadIds(DateTime now) async {
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(start.year, start.month, start.day + 1);
    final rows = await _database.query(
      'companion_deferred_leads',
      columns: ['lead_id'],
      where: 'deferred_at >= ? AND deferred_at < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
    );
    return rows.map((row) => row['lead_id']! as String).toSet();
  }

  /// Runs one bounded sync pass when a complete runtime configuration exists.
  /// A build-time config cannot claim an unbound archive.
  Future<SyncQueueResult?> syncOnce({
    SupabaseSyncConfig? config,
    HttpClient? client,
  }) async {
    final resolved = config ?? SupabaseSyncConfig.fromEnvironment();
    if (resolved == null) return null;
    await sync.requireOwner(resolved.ownerId, projectUrl: resolved.projectUrl);
    return syncQueue.runOnce(
      transport: SupabaseSyncTransport(resolved, client: client),
    );
  }

  /// 当前数据库结构版本；迁移入口与升级测试都以这一处为准。
  static const schemaVersion = 23;

  static Future<RecordRepository> openLocal(
    Directory root, {
    DatabaseFactory? factory,
  }) => open(ArchiveStorage(root).localPath, factory: factory);

  /// Storage boundary only. The UI must still finish stopping old background
  /// work and isolating native services before it can switch live accounts.
  static Future<RecordRepository> openAccount(
    Directory root,
    VerifiedLogin login, {
    DatabaseFactory? factory,
  }) async {
    final storage = ArchiveStorage(root);
    final dbFactory = factory ?? databaseFactory;
    final path = await storage.forLogin(login, dbFactory);
    return _open(
      path,
      dbFactory,
      login: login,
      credentialScope: path == storage.localPath
          ? null
          : paths.basename(paths.dirname(path)),
    );
  }

  static Future<RecordRepository> open(
    String path, {
    DatabaseFactory? factory,
  }) => _open(path, factory ?? databaseFactory);

  static Future<RecordRepository> _open(
    String path,
    DatabaseFactory factory, {
    VerifiedLogin? login,
    String? credentialScope,
  }) async {
    final database = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: login == null,
        onConfigure: (database) async {
          if (login != null && await database.getVersion() != 0) {
            final identity = await LocalSyncStore.readBinding(database);
            if (identity.owner != login.ownerId ||
                identity.project != login.projectId) {
              throw const SyncInputRejected('资料库归属不符，已停止打开。');
            }
          }
          await database.execute('PRAGMA foreign_keys = ON');
          await database.execute('PRAGMA synchronous = FULL');
        },
        onCreate: (database, version) async {
          await database.execute('''CREATE TABLE entries (
            id TEXT PRIMARY KEY, parent_id TEXT REFERENCES entries(id),
            created_at INTEGER NOT NULL, occurred_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL, revision INTEGER NOT NULL,
            title TEXT NOT NULL, body TEXT NOT NULL,
            for_xiaotong INTEGER NOT NULL CHECK(for_xiaotong IN (0, 1)),
            allow_ai INTEGER NOT NULL CHECK(allow_ai IN (0, 1)),
            song_id TEXT, song_json TEXT,
            album_photo_id TEXT REFERENCES album_photos(id)
          )''');
          await database.execute(
            'CREATE INDEX entries_parent ON entries(parent_id, created_at)',
          );
          await database.execute(
            'CREATE INDEX entries_song ON entries(song_id)',
          );
          await database.execute('''CREATE TABLE revisions (
            entry_id TEXT NOT NULL REFERENCES entries(id), number INTEGER NOT NULL,
            title TEXT NOT NULL, body TEXT NOT NULL, saved_at INTEGER NOT NULL,
            for_xiaotong INTEGER NOT NULL, allow_ai INTEGER NOT NULL,
            occurred_at INTEGER NOT NULL, PRIMARY KEY(entry_id, number)
          )''');
          await database.execute('''CREATE TABLE operations (
            id TEXT PRIMARY KEY, payload TEXT NOT NULL,
            entry_id TEXT NOT NULL REFERENCES entries(id), revision INTEGER NOT NULL
          )''');
          await database.execute('''CREATE TABLE drafts (
            id TEXT PRIMARY KEY, scope TEXT UNIQUE NOT NULL, payload TEXT NOT NULL
          )''');
          await database.execute('''CREATE TABLE backup_imports (
            backup_id TEXT PRIMARY KEY, manifest_sha256 TEXT NOT NULL,
            imported_at INTEGER NOT NULL
          )''');
          await RecordingStore.createSchema(database);
          await _createAlbumSchema(database);
          await _createAiSchema(database);
          await LocalSyncStore.createSchema(database);
          await LifeStore.createSchema(database);
          await VoiceStore.createSchema(database);
          await AlbumStories.createSchema(database);
          await CompanionMemoryStore.createSchema(database);
          await Conversation.createSchema(database);
          await AgentRuntime.createSchema(database);
          await AgentMemoryGovernance.createSchema(database);
          await AgentScheduler.createSchema(database);
          await ConnectorRegistry.createSchema(database);
          await _createGrowthFragmentSchema(database);
          await _createCompanionSchema(database);
          await PersonalProfile.createSchema(database);
          if (login != null) {
            // sqflite wraps creation and attribution in one transaction.
            if (credentialScope == null) {
              throw const SyncInputRejected('原资料库已变化，请重新核对。');
            }
            await LocalSyncStore.bindOn(
              database,
              login.ownerId,
              login.projectId,
            );
          }
        },
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion >= 13 && oldVersion < 22) {
            await CompanionMemoryStore.upgradeTimeline(database);
          }
          if (oldVersion < 23) await PersonalProfile.createSchema(database);
          if (oldVersion < 2) {
            await RecordingStore.createSchema(database);
            await database.execute(
              'ALTER TABLE entries ADD COLUMN album_photo_id TEXT REFERENCES album_photos(id)',
            );
            await database.execute('''CREATE TABLE backup_imports (
              backup_id TEXT PRIMARY KEY, manifest_sha256 TEXT NOT NULL,
              imported_at INTEGER NOT NULL
            )''');
            await _createAlbumSchema(database);
            await _createAiSchema(database);
            await LocalSyncStore.createSchema(database);
            // 从 v1 直接升级时这条分支会提前返回，因此在这里补齐生活模块表。
            await LifeStore.createSchema(database);
            await VoiceStore.createSchema(database);
            await AlbumStories.createSchema(database);
            await CompanionMemoryStore.createSchema(database);
            await Conversation.createSchema(database);
            await AgentRuntime.createSchema(database);
            await AgentMemoryGovernance.createSchema(database);
            await AgentScheduler.createSchema(database);
            await ConnectorRegistry.createSchema(database);
            await _createGrowthFragmentSchema(database);
            await _createCompanionSchema(database);
            return;
          }
          if (oldVersion < 3) {
            await database.execute('''ALTER TABLE media_originals
              ADD COLUMN display_name TEXT NOT NULL DEFAULT '' ''');
            await database.execute(
              'ALTER TABLE media_originals ADD COLUMN source_uri TEXT',
            );
            await database.execute(
              'ALTER TABLE media_originals ADD COLUMN width INTEGER NOT NULL DEFAULT 0',
            );
            await database.execute(
              'ALTER TABLE media_originals ADD COLUMN height INTEGER NOT NULL DEFAULT 0',
            );
            await database.execute('''CREATE TABLE entry_media_v3 (
              entry_id TEXT NOT NULL REFERENCES entries(id),
              recording_id TEXT UNIQUE REFERENCES recording_drafts(id),
              media_id TEXT REFERENCES media_originals(id), ordinal INTEGER NOT NULL,
              CHECK ((recording_id IS NULL) != (media_id IS NULL)),
              PRIMARY KEY(entry_id, ordinal))''');
            await database.execute('''INSERT INTO entry_media_v3
              (entry_id, recording_id, media_id, ordinal)
              SELECT entry_id, recording_id, NULL, ordinal FROM entry_media''');
            await database.execute('DROP TABLE entry_media');
            await database.execute(
              'ALTER TABLE entry_media_v3 RENAME TO entry_media',
            );
          }
          if (oldVersion < 4) {
            await database.execute('''CREATE TABLE backup_imports (
              backup_id TEXT PRIMARY KEY, manifest_sha256 TEXT NOT NULL,
              imported_at INTEGER NOT NULL
            )''');
          }
          if (oldVersion < 5) {
            await database.execute(
              'ALTER TABLE entries ADD COLUMN album_photo_id TEXT REFERENCES album_photos(id)',
            );
            await _createAlbumSchema(database);
          }
          if (oldVersion < 6) {
            await _createAiSchema(database);
          }
          if (oldVersion < 7) {
            await LocalSyncStore.createSchema(database);
          }
          if (oldVersion < 8) {
            await database.execute(
              'ALTER TABLE sync_operations ADD COLUMN payload TEXT NOT NULL DEFAULT \'\'',
            );
            await database.execute(
              'ALTER TABLE sync_operations ADD COLUMN attempt_count INTEGER NOT NULL DEFAULT 0',
            );
            await database.execute(
              'ALTER TABLE sync_operations ADD COLUMN next_attempt_at INTEGER',
            );
            await database.execute(
              'ALTER TABLE sync_operations ADD COLUMN last_attempt_at INTEGER',
            );
          }
          if (oldVersion < 9) {
            await LocalSyncStore.createSchema(database);
          }
          if (oldVersion < 10) {
            // 生活模块（体重、步数、血压、饮食）：只新增表，不改动已有记录表，
            // 旧数据原样保留。
            await LifeStore.createSchema(database);
          }
          if (oldVersion < 11) {
            // 饮食识别状态改为 unrecognized/pending/confirmed，并新增饮食修订表；
            // 旧的 manual 值同义迁移为 unrecognized，条目与照片引用不变。
            await LifeStore.migrateToV11(database);
          }
          if (oldVersion < 12) {
            // 熟悉的声音：新增音色表与默认音色设置，只加表，不改动已有数据。
            await VoiceStore.createSchema(database);
          }
          if (oldVersion < 13) {
            await AlbumStories.createSchema(database);
            await CompanionMemoryStore.createSchema(database);
            await Conversation.createSchema(database);
            await LocalSyncStore.createInbox(database);
          }
          if (oldVersion < 14) {
            await AgentRuntime.createSchema(database);
          }
          if (oldVersion < 15) {
            await AgentRuntime.createToolSchema(database);
          }
          if (oldVersion < 16) {
            await AgentRuntime.createAuditSchema(database);
          }
          if (oldVersion < 17) {
            await _createGrowthFragmentSchema(database);
          }
          if (oldVersion < 18) {
            await _createCompanionSchema(database);
          }
          if (oldVersion < 19) {
            await AgentMemoryGovernance.createSchema(database);
            await AgentScheduler.createSchema(database);
            await ConnectorRegistry.createSchema(database);
          }
        },
      ),
    );
    return RecordRepository._(
      database,
      RecordingStore(
        database,
        Directory(paths.join(paths.dirname(database.path), 'recordings')),
      ),
      await PersonalProfile.read(database),
      credentialScope,
    );
  }

  Future<List<RecordEntry>> list({
    String? songId,
    String search = '',
    DateTime? date,
    RecordCategory category = RecordCategory.all,
  }) async {
    final filters = _listFilters(songId: songId, search: search);
    final conditions = filters.conditions;
    final arguments = filters.arguments;
    if (category == RecordCategory.audio) {
      conditions.add(
        'EXISTS(SELECT 1 FROM entry_media audio WHERE audio.entry_id=entry.id AND audio.recording_id IS NOT NULL)',
      );
    }
    if (category == RecordCategory.keepsakes) {
      conditions.add('entry.for_xiaotong=1');
    }
    if (category == RecordCategory.songs) {
      conditions.add('entry.song_json IS NOT NULL');
    }
    if (date != null) {
      final start = _localDay(date);
      final end = DateTime(start.year, start.month, start.day + 1);
      conditions.add('entry.created_at >= ? AND entry.created_at < ?');
      arguments.addAll([
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
      ]);
    }
    return _selectEntries(conditions, arguments);
  }

  /// 按关键词和本地时间范围读取主记录，供陪伴页回顾使用。
  ///
  /// 与 [list] 共用同一套筛选规则：排除照片下补充，关键词同时匹配标题、
  /// 正文和补充。只读；不改变记录列表本身的行为。
  Future<List<RecordEntry>> recordsInRange({
    String search = '',
    DateTime? from,
    DateTime? until,
  }) {
    final filters = _listFilters(search: search);
    final conditions = filters.conditions;
    final arguments = filters.arguments;
    if (from != null) {
      conditions.add('entry.created_at >= ?');
      arguments.add(from.millisecondsSinceEpoch);
    }
    if (until != null) {
      conditions.add('entry.created_at < ?');
      arguments.add(until.millisecondsSinceEpoch);
    }
    return _selectEntries(conditions, arguments);
  }

  /// 最近一条主记录；没有记录时返回 null。供陪伴页问候使用。
  Future<RecordEntry?> latest() async {
    final filters = _listFilters(search: '');
    final rows = await _selectEntries(
      filters.conditions,
      filters.arguments,
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<List<RecordEntry>> _selectEntries(
    List<String> conditions,
    List<Object?> arguments, {
    int? limit,
    DatabaseExecutor? executor,
    String order = 'entry.created_at DESC, entry.id',
  }) async {
    final rows = await (executor ?? _database).rawQuery('''SELECT entry.*,
        growth.confirmed_summary AS growth_summary,
        growth.confirmed_keywords_json AS growth_keywords_json,
        (SELECT count(*) FROM entries child WHERE child.parent_id = entry.id) AS addition_count,
        CASE WHEN media.recording_id IS NOT NULL THEN 'recording' ELSE original.kind END AS primary_kind,
        original.display_name AS primary_name,
        CASE WHEN media.recording_id IS NULL THEN original.duration_ms ELSE
          (SELECT SUM(segment.duration_ms) FROM recording_segments rs
           JOIN media_originals segment ON segment.id = rs.media_id
           WHERE rs.draft_id = media.recording_id) END AS primary_duration_ms
      FROM entries entry
      LEFT JOIN entry_media media ON media.entry_id = entry.id AND media.ordinal =
        (SELECT MIN(first.ordinal) FROM entry_media first WHERE first.entry_id = entry.id)
      LEFT JOIN media_originals original ON original.id = media.media_id
      LEFT JOIN growth_fragments growth ON growth.entry_id = entry.id
      WHERE ${conditions.join(' AND ')}
      ORDER BY $order${limit == null ? '' : ' LIMIT $limit'}''', arguments);
    return rows.map(RecordEntry.fromRow).toList();
  }

  /// 返回某个月里有记录的本地日期，供月历标记使用。
  ///
  /// 只读取该月范围内的 [entries.created_at]，不做全库扫描；[songId] 与
  /// [search] 和列表使用同一套条件，标记的日期与切换后的列表结果一致。
  Future<Set<DateTime>> recordedDaysInMonth({
    required DateTime month,
    String? songId,
    String search = '',
  }) async {
    final start = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1);
    final filters = _listFilters(songId: songId, search: search);
    final rows = await _database.rawQuery(
      '''SELECT entry.created_at FROM entries entry
      WHERE ${filters.conditions.join(' AND ')}
        AND entry.created_at >= ? AND entry.created_at < ?
      ORDER BY entry.created_at''',
      [
        ...filters.arguments,
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
      ],
    );
    return rows.map((row) {
      return _localDay(
        DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      );
    }).toSet();
  }

  static ({List<String> conditions, List<Object?> arguments}) _listFilters({
    String? songId,
    required String search,
  }) {
    final conditions = <String>[
      'entry.parent_id IS NULL',
      'entry.album_photo_id IS NULL',
    ];
    final arguments = <Object?>[];
    if (songId != null) {
      conditions.add('entry.song_id = ?');
      arguments.add(songId);
    }
    if (search.trim().isNotEmpty) {
      conditions.add(
        '''(instr(lower(entry.title || char(10) || entry.body), lower(?)) > 0
        OR instr(lower(coalesce((SELECT growth.confirmed_summary FROM growth_fragments growth
          WHERE growth.entry_id = entry.id), '')), lower(?)) > 0
        OR instr(lower(coalesce((SELECT growth.confirmed_keywords_json FROM growth_fragments growth
          WHERE growth.entry_id = entry.id), '')), lower(?)) > 0
        OR EXISTS(SELECT 1 FROM entries child WHERE child.parent_id = entry.id
          AND (instr(lower(child.title || char(10) || child.body), lower(?)) > 0
            OR instr(lower(coalesce((SELECT growth.confirmed_summary FROM growth_fragments growth
              WHERE growth.entry_id = child.id), '')), lower(?)) > 0
            OR instr(lower(coalesce((SELECT growth.confirmed_keywords_json FROM growth_fragments growth
              WHERE growth.entry_id = child.id), '')), lower(?)) > 0)))''',
      );
      arguments.addAll(List<Object?>.filled(6, search.trim()));
    }
    return (conditions: conditions, arguments: arguments);
  }

  static DateTime _localDay(DateTime value) {
    final local = value.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  Future<RecordEntry> get(String id) async => _get(_database, id);

  Future<RecordEntry> _get(DatabaseExecutor database, String id) async {
    final rows = await _selectEntries(
      ['entry.id = ?'],
      [id],
      executor: database,
    );
    if (rows.isEmpty) throw const RecordConflict('这条记录不存在，请返回列表重新打开。');
    return rows.single;
  }

  Future<List<RecordEntry>> additions(String parentId) => _selectEntries(
    ['entry.parent_id = ?'],
    [parentId],
    order: 'entry.created_at, entry.id',
  );

  Future<List<RecordEntry>> albumNotes(String photoId) => _selectEntries(
    ['entry.album_photo_id = ?'],
    [photoId],
    order: 'entry.created_at, entry.id',
  );

  Future<List<RecordRevision>> history(String entryId) async {
    final rows = await _database.query(
      'revisions',
      where: 'entry_id = ?',
      whereArgs: [entryId],
      orderBy: 'number DESC',
    );
    return rows.map(RecordRevision.fromRow).toList();
  }

  Future<RecordDraft?> readDraft(String scope) async {
    final rows = await _database.query(
      'drafts',
      where: 'scope = ?',
      whereArgs: [scope],
    );
    return rows.isEmpty
        ? null
        : RecordDraft.fromJson(
            jsonDecode(rows.single['payload'] as String)
                as Map<String, dynamic>,
          );
  }

  Future<List<RecordDraft>> listDrafts() async {
    final rows = await _database.query('drafts', orderBy: 'rowid DESC');
    return rows
        .map(
          (row) => RecordDraft.fromJson(
            jsonDecode(row['payload'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<void> saveDraft(RecordDraft draft) async {
    await _database.transaction((transaction) async {
      final existing = await transaction.query(
        'drafts',
        where: 'scope = ?',
        whereArgs: [draft.scope],
      );
      if (existing.isNotEmpty && existing.single['id'] != draft.id) {
        throw const RecordConflict('另一份草稿已保存，当前内容仍在编辑页，请先保留。');
      }
      await transaction.insert('drafts', {
        'id': draft.id,
        'scope': draft.scope,
        'payload': jsonEncode(draft.toJson()),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<void> discardDraft(String id) async {
    await _database.delete('drafts', where: 'id = ?', whereArgs: [id]);
  }

  Future<RecordEntry> save(RecordDraft draft) async {
    final payload = jsonEncode(draft.toJson());
    final receipt = await _savedOperation(_database, draft.id, payload);
    if (receipt != null) return receipt;
    if (draft.body.trim().isEmpty &&
        draft.recordingIds.isEmpty &&
        draft.attachmentIds.isEmpty &&
        (draft.kind != DraftKind.edit ||
            ((await recordings.forEntry(draft.entryId)).isEmpty &&
                (await attachments.forEntry(draft.entryId)).isEmpty))) {
      throw const RecordConflict('先写下一点内容或留下一段原音，再保存。');
    }
    await recordings.validateReady(draft);
    await attachments.validateReady(draft);
    final result = await _database.transaction(
      (txn) => _writeRecord(
        txn,
        draft,
        payload,
        DateTime.now().millisecondsSinceEpoch,
        local: true,
      ),
    );
    notifyListeners();
    return result;
  }

  Future<RecordEntry?> _savedOperation(
    DatabaseExecutor txn,
    String id,
    String payload,
  ) async {
    final receipts = await txn.query(
      'operations',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (receipts.isEmpty) return null;
    if (receipts.single['payload'] != payload) {
      throw const RecordConflict('这次操作已经保存，但重试内容发生变化。请重新打开记录后编辑。');
    }
    return _get(txn, receipts.single['entry_id'] as String);
  }

  /// Replay only text operations whose referenced parents are present. The
  /// inbox retains the complete envelope for unresolved media and conflicts.
  Future<RecordEntry> applyRemoteText(
    DatabaseExecutor txn,
    RecordDraft draft,
    String payload,
    int timestamp,
  ) => _writeRecord(txn, draft, payload, timestamp, local: false);

  Future<RecordEntry> _writeRecord(
    DatabaseExecutor transaction,
    RecordDraft draft,
    String payload,
    int now, {
    required bool local,
  }) async {
    final saved = await _savedOperation(transaction, draft.id, payload);
    if (saved != null) return saved;
    final nextRevision = draft.kind == DraftKind.edit
        ? draft.baseRevision! + 1
        : 1;
    if (local) {
      await LocalSyncStore.registerOn(
        transaction,
        operationId: draft.id,
        entityType: 'entry',
        entityId: draft.entryId,
        kind: draft.kind.name,
        payload: payload,
        baseRevision: draft.baseRevision,
        localRevision: nextRevision,
      );
    }
    final values = <String, Object?>{
      'title': draft.title.trim(),
      'body': draft.body,
      'occurred_at': draft.occurredAt.millisecondsSinceEpoch,
      'updated_at': now,
      'revision': nextRevision,
      'for_xiaotong': draft.forXiaotong ? 1 : 0,
      'allow_ai': draft.allowAi ? 1 : 0,
    };
    if (draft.kind == DraftKind.edit) {
      final affected = await transaction.update(
        'entries',
        values,
        where: 'id = ? AND revision = ?',
        whereArgs: [draft.entryId, draft.baseRevision],
      );
      if (affected != 1) {
        throw const RecordConflict('记录已有新的修订。你的草稿已保留，请返回详情核对后再编辑。');
      }
    } else {
      if (draft.kind == DraftKind.append) {
        final parent = await _get(transaction, draft.targetId!);
        if (parent.parentId != null) {
          throw const RecordConflict('补充必须保存在主卡片下。');
        }
      }
      await transaction.insert('entries', {
        ...values,
        'id': draft.entryId,
        'parent_id': draft.kind == DraftKind.append ? draft.targetId : null,
        'created_at': now,
        'song_id': draft.song?.id,
        'song_json': draft.song == null
            ? null
            : jsonEncode(draft.song!.toJson()),
        'album_photo_id': draft.albumPhotoId,
      });
    }
    await transaction.insert('revisions', {
      'entry_id': draft.entryId,
      'number': nextRevision,
      'title': values['title'],
      'body': values['body'],
      'saved_at': now,
      'for_xiaotong': values['for_xiaotong'],
      'allow_ai': values['allow_ai'],
      'occurred_at': values['occurred_at'],
    });
    await transaction.insert('operations', {
      'id': draft.id,
      'payload': payload,
      'entry_id': draft.entryId,
      'revision': nextRevision,
    });
    if (draft.growthSuggestion != null) {
      final suggestion = draft.growthSuggestion!;
      await transaction.insert('growth_fragments', {
        'entry_id': draft.entryId,
        'status': draft.growthSuggestionConfirmed ? 'confirmed' : 'pending',
        'pending_title': draft.growthSuggestionConfirmed
            ? null
            : suggestion.title,
        'pending_summary': draft.growthSuggestionConfirmed
            ? null
            : suggestion.summary,
        'pending_keywords_json': draft.growthSuggestionConfirmed
            ? null
            : jsonEncode(suggestion.keywords),
        'confirmed_title': draft.growthSuggestionConfirmed
            ? draft.title.trim()
            : null,
        'confirmed_summary': draft.growthSuggestionConfirmed
            ? suggestion.summary
            : null,
        'confirmed_keywords_json': draft.growthSuggestionConfirmed
            ? jsonEncode(suggestion.keywords)
            : null,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    if (local) {
      await recordings.attach(transaction, draft);
      await attachments.attach(transaction, draft);
      for (final recordingId in draft.recordingIds) {
        await LocalSyncStore.setMediaStateOn(
          transaction,
          mediaId: 'recording:$recordingId',
          operationId: 'recording-upload:$recordingId',
          state: SyncMediaState.ready,
        );
      }
      for (final mediaId in draft.attachmentIds) {
        final mediaRows = await transaction.query(
          'media_originals',
          where: 'id = ?',
          whereArgs: [mediaId],
        );
        final media = mediaRows.single;
        await LocalSyncStore.setMediaStateOn(
          transaction,
          mediaId: mediaId,
          operationId: 'media-upload:$mediaId',
          state: SyncMediaState.ready,
          bytes: media['bytes'] as int,
          sha256: media['sha256'] as String,
        );
      }
      await transaction.delete(
        'drafts',
        where: 'id = ?',
        whereArgs: [draft.id],
      );
    }
    return _get(transaction, draft.entryId);
  }

  Future<List<RecordEntry>> readerEntries() async {
    final rows = await database.rawQuery(
      '''SELECT e.* FROM entries e LEFT JOIN entries parent ON parent.id=e.parent_id
      WHERE e.for_xiaotong=1 AND (e.parent_id IS NULL OR parent.for_xiaotong=1)
      ORDER BY e.occurred_at DESC, e.id''',
    );
    return rows.map(RecordEntry.fromRow).toList();
  }

  Future<bool> effectiveFutureVisibility(String entryId) async {
    final entry = await get(entryId);
    if (!entry.forXiaotong) return false;
    return entry.parentId == null || (await get(entry.parentId!)).forXiaotong;
  }

  Future<bool> effectiveAiPermission(String entryId) async {
    final entry = await get(entryId);
    if (!entry.allowAi) return false;
    return entry.parentId == null || (await get(entry.parentId!)).allowAi;
  }

  void notifyChanged() => notifyListeners();

  static Future<void> _createCompanionSchema(DatabaseExecutor database) async {
    await database.execute(
      '''CREATE TABLE IF NOT EXISTS companion_deferred_leads (
      lead_id TEXT PRIMARY KEY, deferred_at INTEGER NOT NULL)''',
    );
    await database.execute(
      'CREATE INDEX IF NOT EXISTS companion_deferred_leads_date ON companion_deferred_leads(deferred_at)',
    );
  }

  static Future<void> _createAlbumSchema(DatabaseExecutor database) async {
    await database.execute('''CREATE TABLE IF NOT EXISTS album_age_config (
      id TEXT PRIMARY KEY CHECK(id = 'default'), birth_date INTEGER NOT NULL,
      source TEXT NOT NULL CHECK(source = 'user_birth_date'),
      updated_at INTEGER NOT NULL)''');
    await database.execute('''CREATE TABLE IF NOT EXISTS album_photos (
      id TEXT PRIMARY KEY, media_id TEXT NOT NULL UNIQUE REFERENCES media_originals(id),
      captured_at INTEGER NOT NULL, created_at INTEGER NOT NULL)''');
    await database.execute(
      'CREATE INDEX IF NOT EXISTS album_photos_captured ON album_photos(captured_at, id)',
    );
    await database.execute(
      'CREATE INDEX IF NOT EXISTS entries_album_photo ON entries(album_photo_id, created_at)',
    );
  }

  static Future<void> _createGrowthFragmentSchema(
    DatabaseExecutor database,
  ) async {
    await database.execute('''CREATE TABLE IF NOT EXISTS growth_fragments (
      entry_id TEXT PRIMARY KEY REFERENCES entries(id),
      status TEXT NOT NULL CHECK(status IN ('pending', 'confirmed')),
      pending_title TEXT,
      pending_summary TEXT,
      pending_keywords_json TEXT,
      confirmed_title TEXT,
      confirmed_summary TEXT,
      confirmed_keywords_json TEXT,
      updated_at INTEGER NOT NULL)''');
    await database.execute(
      'CREATE INDEX IF NOT EXISTS growth_fragments_keywords ON growth_fragments(confirmed_keywords_json)',
    );
  }

  static Future<void> _createAiSchema(DatabaseExecutor database) async {
    await database.execute('''CREATE TABLE IF NOT EXISTS ai_texts (
      entry_id TEXT PRIMARY KEY REFERENCES entries(id),
      original_text TEXT, corrected_text TEXT, pending_polish TEXT,
      confirmed_polish TEXT, updated_at INTEGER NOT NULL)''');
    await database.execute('''CREATE TABLE IF NOT EXISTS ai_jobs (
      id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES entries(id),
      kind TEXT NOT NULL CHECK(kind IN ('transcription', 'polish')),
      operation_id TEXT NOT NULL UNIQUE, status TEXT NOT NULL,
      provider TEXT, error TEXT, source_text TEXT,
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''');
    await database.execute(
      'CREATE INDEX IF NOT EXISTS ai_jobs_entry ON ai_jobs(entry_id, created_at)',
    );
  }

  Future<void> close() {
    aiConfig.close();
    return _database.close();
  }
}
