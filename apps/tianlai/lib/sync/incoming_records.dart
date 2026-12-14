import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../records/record.dart';
import '../records/record_repository.dart';
import 'sync_queue.dart';

/// The server assigns commit-ordered cursors per owner. Keep the full row for
/// operations waiting on media or parents and for edits requiring a decision.
Future<({int applied, int waiting, int conflicts})> pullRecords(
  RecordRepository repo,
  SupabaseSyncConfig config, {
  HttpClient? client,
}) async {
  final db = repo.database;
  final owner = config.ownerId;
  await repo.sync.requireOwner(owner, projectUrl: config.projectUrl);
  final cursor =
      Sqflite.firstIntValue(
        await db.rawQuery(
          'SELECT max(server_cursor) FROM sync_inbox WHERE owner_id = ?',
          [owner],
        ),
      ) ??
      0;
  final uri =
      Uri.parse(
        '${config.projectUrl.replaceFirst(RegExp(r'/+$'), '')}/rest/v1/sync_operations',
      ).replace(
        queryParameters: {
          'owner_id': 'eq.$owner',
          'server_cursor': 'gt.$cursor',
          'order': 'server_cursor.asc',
          'limit': '100',
          'select':
              'server_cursor,owner_id,operation_id,entity_type,entity_id,kind,payload,payload_sha256,base_revision,local_revision,tombstone,created_at',
        },
      );
  final http = client ?? HttpClient();
  late final List<dynamic> rows;
  try {
    config.checkActive();
    final request = await http.getUrl(uri);
    config.checkActive(request);
    request.headers.set('apikey', config.publishableKey);
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${config.accessToken}',
    );
    final response = await request.close();
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw HttpException('同步读取失败 HTTP ${response.statusCode}');
    }
    rows = jsonDecode(await response.transform(utf8.decoder).join()) as List;
  } finally {
    if (client == null) http.close();
  }
  var applied = 0;
  final result = await db.transaction((txn) async {
    config.checkActive();
    var last = cursor;
    for (final row in rows.cast<Map<String, dynamic>>()) {
      final sequence = row['server_cursor'] as int;
      if (row['owner_id'] != owner ||
          sequence <= last ||
          sha256.convert(utf8.encode(row['payload'] as String)).toString() !=
              row['payload_sha256']) {
        throw const RecordConflict('同步响应账号、顺序或校验值不匹配。');
      }
      last = sequence;
      await txn.insert('sync_inbox', {
        'server_cursor': sequence,
        'owner_id': owner,
        'operation_id': row['operation_id'],
        'envelope': jsonEncode(row),
        'state': 'waiting',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    final pending = await txn.query(
      'sync_inbox',
      where: 'owner_id = ? AND state = ?',
      whereArgs: [owner, 'waiting'],
      orderBy: 'server_cursor',
    );
    for (final item in pending) {
      final row =
          jsonDecode(item['envelope'] as String) as Map<String, dynamic>;
      final payload = row['payload'] as String;
      final id = row['operation_id'] as String;
      final local = await txn.query(
        'operations',
        columns: ['payload'],
        where: 'id = ?',
        whereArgs: [id],
      );
      String state;
      if (local.isNotEmpty) {
        state = local.single['payload'] == payload ? 'applied' : 'conflict';
      } else {
        if (row['entity_type'] != 'entry' || row['tombstone'] != false) {
          continue;
        }
        final draft = RecordDraft.fromJson(
          jsonDecode(payload) as Map<String, dynamic>,
        );
        if (draft.id != id ||
            draft.entryId != row['entity_id'] ||
            draft.kind.name != row['kind'] ||
            draft.baseRevision != row['base_revision'] ||
            (draft.baseRevision ?? 0) + 1 != row['local_revision']) {
          throw const RecordConflict('远端操作与记录版本不一致。');
        }
        if (draft.recordingIds.isNotEmpty ||
            draft.attachmentIds.isNotEmpty ||
            draft.albumPhotoId != null) {
          continue;
        }
        final entries = await txn.query(
          'entries',
          columns: ['revision'],
          where: 'id = ?',
          whereArgs: [draft.entryId],
        );
        final revision = entries.firstOrNull?['revision'] as int?;
        if (draft.kind == DraftKind.edit &&
            (revision == null || revision < draft.baseRevision!)) {
          continue;
        }
        if (draft.kind == DraftKind.append &&
            (await txn.query(
              'entries',
              columns: ['id'],
              where: 'id = ? AND parent_id IS NULL',
              whereArgs: [draft.targetId],
            )).isEmpty) {
          continue;
        }
        if (revision != draft.baseRevision) {
          state = 'conflict';
        } else {
          await repo.applyRemoteText(
            txn,
            draft,
            payload,
            DateTime.parse(row['created_at'] as String).millisecondsSinceEpoch,
          );
          applied++;
          state = 'applied';
        }
      }
      await txn.update(
        'sync_inbox',
        {'state': state},
        where: 'operation_id = ?',
        whereArgs: [id],
      );
    }
    final counts = await txn.rawQuery(
      'SELECT state, count(*) AS n FROM sync_inbox WHERE owner_id = ? GROUP BY state',
      [owner],
    );
    final byState = {for (final row in counts) row['state']: row['n'] as int};
    config.checkActive();
    return (
      applied: applied,
      waiting: byState['waiting'] ?? 0,
      conflicts: byState['conflict'] ?? 0,
    );
  });
  if (applied > 0) repo.notifyChanged();
  return result;
}
