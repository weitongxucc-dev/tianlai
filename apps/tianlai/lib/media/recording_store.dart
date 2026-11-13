import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../records/record.dart';

class AudioOriginal {
  const AudioOriginal({
    required this.path,
    required this.bytes,
    required this.digest,
    required this.durationMs,
    required this.ordinal,
  });
  final String path;
  final int bytes;
  final String digest;
  final int durationMs;
  final int ordinal;

  factory AudioOriginal.fromRow(Map<String, Object?> row) => AudioOriginal(
    path: row['path'] as String,
    bytes: row['bytes'] as int,
    digest: row['sha256'] as String,
    durationMs: row['duration_ms'] as int,
    ordinal: row['ordinal'] as int,
  );
}

class RecordingDraft {
  const RecordingDraft({
    required this.id,
    required this.record,
    required this.status,
    required this.message,
    required this.segments,
  });
  final String id;
  final RecordDraft record;
  final String status;
  final String? message;
  final List<AudioOriginal> segments;
  int get durationMs =>
      segments.fold(0, (total, item) => total + item.durationMs);
}

class RecordingStore {
  RecordingStore(this.database, this.directory);
  final Database database;
  final Directory directory;

  static Future<void> createSchema(DatabaseExecutor database) async {
    await database.execute('''CREATE TABLE media_originals (
      id TEXT PRIMARY KEY, path TEXT NOT NULL UNIQUE, kind TEXT NOT NULL,
      mime TEXT NOT NULL, bytes INTEGER NOT NULL, sha256 TEXT NOT NULL,
      duration_ms INTEGER NOT NULL, created_at INTEGER NOT NULL,
      display_name TEXT NOT NULL DEFAULT '', source_uri TEXT,
      width INTEGER NOT NULL DEFAULT 0, height INTEGER NOT NULL DEFAULT 0)''');
    await database.execute('''CREATE TABLE recording_drafts (
      id TEXT PRIMARY KEY, record_json TEXT NOT NULL, status TEXT NOT NULL,
      message TEXT, committed_entry_id TEXT REFERENCES entries(id))''');
    await database.execute('''CREATE TABLE recording_segments (
      draft_id TEXT NOT NULL REFERENCES recording_drafts(id),
      ordinal INTEGER NOT NULL, media_id TEXT NOT NULL REFERENCES media_originals(id),
      PRIMARY KEY(draft_id, ordinal), UNIQUE(media_id))''');
    await database.execute('''CREATE TABLE entry_media (
      entry_id TEXT NOT NULL REFERENCES entries(id),
      recording_id TEXT UNIQUE REFERENCES recording_drafts(id),
      media_id TEXT REFERENCES media_originals(id), ordinal INTEGER NOT NULL,
      CHECK ((recording_id IS NULL) != (media_id IS NULL)),
      PRIMARY KEY(entry_id, ordinal))''');
  }

  String sessionPath(String id) {
    if (!RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(id)) {
      throw const RecordConflict('录音标识无效。');
    }
    return path.join(directory.path, id);
  }

  Future<void> create(String id, RecordDraft record) async {
    if (record.recordingIds.length != 1 ||
        record.recordingIds.single != id ||
        record.kind == DraftKind.edit) {
      throw const RecordConflict('录音目标无效。');
    }
    await database.insert('recording_drafts', {
      'id': id,
      'record_json': jsonEncode(record.toJson()),
      'status': 'starting',
    });
    await Directory(sessionPath(id)).create(recursive: true);
  }

  Future<List<AudioOriginal>> segments(String id) async {
    final rows = await database.rawQuery(
      '''SELECT original.*, segment.ordinal
      FROM recording_segments segment JOIN media_originals original
      ON original.id = segment.media_id WHERE segment.draft_id = ?
      ORDER BY segment.ordinal''',
      [id],
    );
    return rows.map(AudioOriginal.fromRow).toList();
  }

  Future<RecordingDraft> get(String id) async {
    final rows = await database.query(
      'recording_drafts',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw const RecordConflict('录音草稿不存在。');
    final row = rows.single;
    return RecordingDraft(
      id: id,
      record: RecordDraft.fromJson(
        jsonDecode(row['record_json'] as String) as Map<String, dynamic>,
      ),
      status: row['status'] as String,
      message: row['message'] as String?,
      segments: await segments(id),
    );
  }

  Future<List<RecordingDraft>> pending() async {
    final rows = await database.query(
      'recording_drafts',
      where: 'committed_entry_id IS NULL AND status != ?',
      whereArgs: ['discarded'],
      orderBy: 'rowid DESC',
    );
    return Future.wait(rows.map((row) => get(row['id'] as String)));
  }

  Future<void> setStatus(String id, String status, [String? message]) async {
    await database.update(
      'recording_drafts',
      {'status': status, 'message': message},
      where: 'id = ? AND committed_entry_id IS NULL',
      whereArgs: [id],
    );
  }

  Future<RecordingDraft> reconcile(
    String id, {
    bool processEnded = false,
  }) async {
    final draft = await get(id);
    final session = Directory(sessionPath(id));
    var status = draft.status;
    String? message = draft.message;
    final checkpoint = File(path.join(session.path, 'state.json'));
    if (await checkpoint.exists()) {
      try {
        final decoded = jsonDecode(await checkpoint.readAsString());
        if (decoded is! Map<String, dynamic> ||
            decoded['id'] != id ||
            ![
              'starting',
              'recording',
              'paused',
              'ready',
              'interrupted',
              'failed',
            ].contains(decoded['state'])) {
          throw const FormatException('录音检查点格式或标识不匹配');
        }
        status = decoded['state'] as String;
        message = decoded['message'] is String
            ? decoded['message'] as String
            : null;
      } on FormatException catch (error) {
        status = 'interrupted';
        message = '检查点损坏，正在按实际音频恢复：${error.message}';
      } on FileSystemException catch (error) {
        status = 'interrupted';
        message = '检查点无法读取，正在按实际音频恢复：${error.message}';
      }
    }
    if (['starting', 'recording', 'paused'].contains(status)) {
      if (!processEnded) throw const RecordConflict('录音尚未结束，请先结束再保存。');
      status = 'interrupted';
      message = '上次录音已中断，已找回落盘的原音。不会自动继续录音。';
    }
    if (await session.exists()) {
      final files = await session
          .list()
          .where(
            (item) =>
                item is File &&
                RegExp(
                  r'^segment-\d{6}\.wav$',
                ).hasMatch(path.basename(item.path)),
          )
          .cast<File>()
          .toList();
      files.sort((first, second) => first.path.compareTo(second.path));
      for (final file in files) {
        final ordinal = int.parse(path.basename(file.path).substring(8, 14));
        final known = await database.query(
          'media_originals',
          where: 'path = ?',
          whereArgs: [file.path],
        );
        if (known.isNotEmpty) continue;
        ({int bytes, String digest, int durationMs})? info;
        try {
          info = await inspectWav(file, repair: true);
        } on RecordConflict catch (error) {
          status = 'interrupted';
          message =
              '${message == null ? '' : '$message\n'}片段 $ordinal 未能整理：$error。其他有效片段仍会保留。';
          continue;
        } on FileSystemException catch (error) {
          status = 'interrupted';
          message =
              '${message == null ? '' : '$message\n'}片段 $ordinal 无法读取：${error.message}。请保留草稿检查存储。';
          continue;
        }
        if (info == null) continue;
        final original = info;
        final mediaId = '$id-$ordinal';
        await database.transaction((transaction) async {
          await transaction.insert('media_originals', {
            'id': mediaId,
            'path': file.path,
            'kind': 'audio',
            'mime': 'audio/wav',
            'bytes': original.bytes,
            'sha256': original.digest,
            'duration_ms': original.durationMs,
            'created_at': DateTime.now().millisecondsSinceEpoch,
          });
          await transaction.insert('recording_segments', {
            'draft_id': id,
            'ordinal': ordinal,
            'media_id': mediaId,
          });
        });
      }
    }
    await setStatus(id, status, message);
    return get(id);
  }

  Future<void> recover({String? activeId}) async {
    for (final draft in await pending()) {
      if (draft.id != activeId && draft.status != 'discarded') {
        await reconcile(draft.id, processEnded: true);
      }
    }
  }

  Future<void> validateReady(RecordDraft record) async {
    for (final id in record.recordingIds) {
      final draft = await get(id);
      if (!['ready', 'interrupted'].contains(draft.status) ||
          draft.segments.isEmpty) {
        throw const RecordConflict('没有可保存的原音，或录音尚未结束。');
      }
      if (draft.record.entryId != record.entryId ||
          draft.record.targetId != record.targetId ||
          draft.record.kind != record.kind ||
          draft.record.id != record.id ||
          jsonEncode(draft.record.song?.toJson()) !=
              jsonEncode(record.song?.toJson())) {
        throw const RecordConflict('录音绑定的记录、歌曲或补充目标发生变化。');
      }
      for (final original in draft.segments) {
        final file = File(original.path);
        if (!await file.exists() ||
            await file.length() != original.bytes ||
            (await sha256.bind(file.openRead()).first).toString() !=
                original.digest) {
          throw const RecordConflict('原音文件缺失或校验失败，草稿已保留。');
        }
      }
    }
  }

  Future<void> attach(DatabaseExecutor transaction, RecordDraft record) async {
    for (final (ordinal, id) in record.recordingIds.indexed) {
      final affected = await transaction.update(
        'recording_drafts',
        {'committed_entry_id': record.entryId},
        where: 'id = ? AND committed_entry_id IS NULL AND status IN (?, ?)',
        whereArgs: [id, 'ready', 'interrupted'],
      );
      if (affected != 1) throw const RecordConflict('这份原音已保存或状态已改变，请重新打开。');
      await transaction.insert('entry_media', {
        'entry_id': record.entryId,
        'recording_id': id,
        'ordinal': ordinal,
      });
    }
  }

  Future<List<RecordingDraft>> forEntry(String entryId) async {
    final rows = await database.query(
      'entry_media',
      where: 'entry_id = ? AND recording_id IS NOT NULL',
      whereArgs: [entryId],
      orderBy: 'ordinal',
    );
    return Future.wait(rows.map((row) => get(row['recording_id'] as String)));
  }

  static Future<({int bytes, String digest, int durationMs})?> inspectWav(
    File file, {
    bool repair = false,
  }) async {
    final handle = await file.open(
      mode: repair ? FileMode.append : FileMode.read,
    );
    try {
      final length = await handle.length();
      if (length < 44) throw const RecordConflict('原音 WAV 文件头不完整。');
      if (length == 44) return null;
      await handle.setPosition(0);
      final header = await handle.read(44);
      if (header.length != 44 ||
          String.fromCharCodes(header.sublist(0, 4)) != 'RIFF' ||
          String.fromCharCodes(header.sublist(8, 16)) != 'WAVEfmt ' ||
          String.fromCharCodes(header.sublist(36, 40)) != 'data') {
        throw const RecordConflict('原音 WAV 文件头无效。');
      }
      final fields = ByteData.sublistView(header);
      if (fields.getUint16(20, Endian.little) != 1 ||
          fields.getUint16(22, Endian.little) != 1 ||
          fields.getUint32(24, Endian.little) != 16000 ||
          fields.getUint16(34, Endian.little) != 16) {
        throw const RecordConflict('原音采样格式不匹配。');
      }
      final payload = (length - 44) ~/ 2 * 2;
      if (repair) {
        fields.setUint32(4, payload + 36, Endian.little);
        fields.setUint32(40, payload, Endian.little);
        await handle.setPosition(0);
        await handle.writeFrom(header);
        await handle.truncate(payload + 44);
        await handle.flush();
      } else if (fields.getUint32(40, Endian.little) != payload) {
        throw const RecordConflict('原音尚未完成落盘。');
      }
      return (
        bytes: payload + 44,
        digest: (await sha256.bind(file.openRead()).first).toString(),
        durationMs: payload * 1000 ~/ 32000,
      );
    } finally {
      await handle.close();
    }
  }
}
