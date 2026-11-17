import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

/// 一条可用音色。标准音色不写库，克隆音色落库后长期保留供应商引用；
/// 供应商侧失效时把 [status] 改为 failed 并记录原因。
class VoiceProfile {
  const VoiceProfile({
    required this.id,
    required this.name,
    required this.kind,
    required this.provider,
    required this.providerVoiceId,
    required this.model,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.sourceEntryId,
    this.error,
  });

  final String id;
  final String name;

  /// `cloned` 为本人克隆音色；`standard` 仅用于从内置列表迁移进来的记录。
  final String kind;
  final String provider;
  final String providerVoiceId;
  final String model;
  final String status;
  final String? sourceEntryId;
  final String? error;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get cloned => kind == 'cloned';
  bool get ready => status == 'ready';

  factory VoiceProfile.fromRow(Map<String, Object?> row) => VoiceProfile(
    id: row['id'] as String,
    name: row['name'] as String,
    kind: row['kind'] as String,
    provider: row['provider'] as String,
    providerVoiceId: row['provider_voice_id'] as String,
    model: row['model'] as String,
    status: row['status'] as String,
    sourceEntryId: row['source_entry_id'] as String?,
    error: row['error'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );
}

/// 合成参数。只影响每句话怎么读，不改变克隆出来的音色本身；
/// 音色不像只能换更干净的素材重新克隆。
class VoiceTuning {
  const VoiceTuning({this.speed = 1, this.pitch = 0});

  /// 0.5–2.0，1 为原速。放慢一点更接近孩子说话的节奏。
  final double speed;

  /// -12 到 12 半音，0 为原音高。
  final int pitch;

  bool get adjusted => speed != 1 || pitch != 0;

  factory VoiceTuning.fromJson(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) return const VoiceTuning();
      final speed = (decoded['speed'] as num?)?.toDouble() ?? 1;
      final pitch = (decoded['pitch'] as num?)?.toInt() ?? 0;
      return VoiceTuning(
        speed: speed.clamp(0.8, 1.2),
        pitch: pitch.clamp(-6, 6),
      );
    } on FormatException {
      return const VoiceTuning();
    }
  }

  String toJson() => jsonEncode({'speed': speed, 'pitch': pitch});
}

/// 可用来建立音色的一条真实记录。只统计已保存到记录里的原音片段，
/// 草稿和未确认录音不进入候选。
class VoiceSource {
  const VoiceSource({
    required this.entryId,
    required this.title,
    required this.occurredAt,
    required this.durationMs,
  });
  final String entryId;
  final String title;
  final DateTime occurredAt;
  final int durationMs;

  bool get longEnough => durationMs >= 10000;
  bool get withinLimit => durationMs <= 5 * 60 * 1000;
  bool get usable => longEnough && withinLimit;
}

class VoiceStore {
  VoiceStore(this.database, this.directory);
  final Database database;

  /// 合成音频与上传副本的本地目录；不放进 recordings，
  /// 那里的文件是用户不可再生的原音。
  final Directory directory;

  static Future<void> createSchema(DatabaseExecutor database) async {
    await database.execute('''CREATE TABLE IF NOT EXISTS voice_profiles (
      id TEXT PRIMARY KEY, name TEXT NOT NULL,
      kind TEXT NOT NULL CHECK(kind IN ('standard', 'cloned')),
      provider TEXT NOT NULL, provider_voice_id TEXT NOT NULL,
      model TEXT NOT NULL,
      status TEXT NOT NULL CHECK(status IN ('ready', 'processing', 'failed')),
      source_entry_id TEXT, error TEXT,
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''');
    await database.execute('''CREATE TABLE IF NOT EXISTS voice_settings (
      key TEXT PRIMARY KEY, value TEXT NOT NULL)''');
  }

  /// 默认音色选择；可以是内置音色的 `standard:<id>`，也可以是克隆音色 id。
  static const defaultSelectionKey = 'default_voice_selection';

  Future<List<VoiceProfile>> cloned() async {
    final rows = await database.query(
      'voice_profiles',
      where: 'kind = ?',
      whereArgs: ['cloned'],
      orderBy: 'created_at DESC',
    );
    return rows.map(VoiceProfile.fromRow).toList();
  }

  Future<VoiceProfile?> get(String id) async {
    final rows = await database.query(
      'voice_profiles',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : VoiceProfile.fromRow(rows.single);
  }

  Future<String?> defaultSelection() async {
    final rows = await database.query(
      'voice_settings',
      where: 'key = ?',
      whereArgs: [defaultSelectionKey],
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<void> setDefaultSelection(String selection) async {
    await database.insert('voice_settings', {
      'key': defaultSelectionKey,
      'value': selection,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static String _tuningKey(String selection) => 'tuning:$selection';

  Future<VoiceTuning> tuning(String selection) async {
    final rows = await database.query(
      'voice_settings',
      where: 'key = ?',
      whereArgs: [_tuningKey(selection)],
    );
    if (rows.isEmpty) return const VoiceTuning();
    return VoiceTuning.fromJson(rows.single['value'] as String);
  }

  Future<void> setTuning(String selection, VoiceTuning tuning) async {
    await database.insert('voice_settings', {
      'key': _tuningKey(selection),
      'value': tuning.toJson(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static String _pronunciationKey(String selection) =>
      'pronunciation:$selection';

  /// 该音色的发音习惯：原文 → 拼音（带声调数字）。只用于合成请求，
  /// 不改动记录或界面上的正确写法。
  Future<Map<String, String>> pronunciation(String selection) async {
    final rows = await database.query(
      'voice_settings',
      where: 'key = ?',
      whereArgs: [_pronunciationKey(selection)],
    );
    if (rows.isEmpty) return const {};
    try {
      final decoded = jsonDecode(rows.single['value'] as String);
      if (decoded is! Map) return const {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } on FormatException {
      return const {};
    }
  }

  Future<void> setPronunciation(
    String selection,
    Map<String, String> rules,
  ) async {
    await database.insert('voice_settings', {
      'key': _pronunciationKey(selection),
      'value': jsonEncode(rules),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> save(VoiceProfile profile) async {
    await database.insert('voice_profiles', {
      'id': profile.id,
      'name': profile.name,
      'kind': profile.kind,
      'provider': profile.provider,
      'provider_voice_id': profile.providerVoiceId,
      'model': profile.model,
      'status': profile.status,
      'source_entry_id': profile.sourceEntryId,
      'error': profile.error,
      'created_at': profile.createdAt.millisecondsSinceEpoch,
      'updated_at': profile.updatedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 删除音色引用与本地生成的音频副本。真实原音和记录不在删除范围内。
  Future<void> remove(String id) async {
    await database.delete('voice_profiles', where: 'id = ?', whereArgs: [id]);
    if (await defaultSelection() == id) {
      await database.delete(
        'voice_settings',
        where: 'key = ?',
        whereArgs: [defaultSelectionKey],
      );
    }
    final folder = Directory(path.join(directory.path, id));
    if (await folder.exists()) await folder.delete(recursive: true);
  }

  Future<void> markStatus(String id, String status, [String? error]) async {
    await database.update(
      'voice_profiles',
      {
        'status': status,
        'error': error,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<VoiceSource>> sources() async {
    final rows = await database.rawQuery('''
      SELECT entry.id, entry.title, entry.body, entry.occurred_at,
        COALESCE(SUM(original.duration_ms), 0) AS duration_ms
      FROM entries entry
      JOIN entry_media media ON media.entry_id = entry.id
        AND media.recording_id IS NOT NULL
      JOIN recording_segments segment ON segment.draft_id = media.recording_id
      JOIN media_originals original ON original.id = segment.media_id
      GROUP BY entry.id
      ORDER BY entry.occurred_at DESC''');
    return rows
        .map(
          (row) => VoiceSource(
            entryId: row['id'] as String,
            title: (row['title'] as String).trim().isEmpty
                ? (row['body'] as String).trim().split('\n').first
                : (row['title'] as String).trim(),
            occurredAt: DateTime.fromMillisecondsSinceEpoch(
              row['occurred_at'] as int,
            ),
            durationMs: (row['duration_ms'] as num).toInt(),
          ),
        )
        .toList();
  }

  /// 为某个音色准备一个本地音频文件路径；目录按音色隔离，便于整体删除。
  Future<File> audioFile(String profileId, String extension) async {
    final folder = Directory(path.join(directory.path, profileId));
    await folder.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return File(path.join(folder.path, 'sample-$stamp.$extension'));
  }

  /// 试听文件固定覆盖，避免每次试听都在手机里多留一份合成音频。
  Future<File> previewFile(String selection) async {
    final folder = Directory(
      path.join(directory.path, selection.replaceAll(':', '_')),
    );
    await folder.create(recursive: true);
    return File(path.join(folder.path, 'preview.mp3'));
  }
}
