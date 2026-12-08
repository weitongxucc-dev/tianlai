import 'dart:convert';

class SongSnapshot {
  const SongSnapshot({
    required this.id,
    required this.title,
    required this.artist,
    this.positionMs,
  }) : assert(positionMs == null || positionMs >= 0);

  final String id;
  final String title;
  final String artist;

  final int? positionMs;

  String get label {
    final value = positionMs;
    final parts = [title, if (artist.isNotEmpty) artist];
    if (value != null) {
      final seconds = value ~/ 1000;
      parts.add(
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}',
      );
    }
    return parts.join(' · ');
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    if (positionMs != null) 'positionMs': positionMs,
  };

  factory SongSnapshot.fromJson(Map<String, dynamic> value) => SongSnapshot(
    id: value['id'] as String,
    title: value['title'] as String,
    artist: value['artist'] as String,
    positionMs: switch (value['positionMs']) {
      int n when n >= 0 => n,
      _ => null,
    },
  );
}

class GrowthFragmentSuggestion {
  const GrowthFragmentSuggestion({
    required this.title,
    required this.summary,
    required this.keywords,
  });

  final String title;
  final String summary;
  final List<String> keywords;

  Map<String, Object?> toJson() => {
    'title': title,
    'summary': summary,
    'keywords': keywords,
  };

  factory GrowthFragmentSuggestion.fromJson(Map<String, dynamic> value) =>
      GrowthFragmentSuggestion(
        title: value['title'] as String,
        summary: value['summary'] as String,
        keywords: (value['keywords'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
      );
}

class RecordEntry {
  const RecordEntry({
    required this.id,
    required this.parentId,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.occurredAt,
    required this.updatedAt,
    required this.revision,
    required this.forXiaotong,
    required this.allowAi,
    required this.song,
    this.albumPhotoId,
    this.growthSummary,
    this.growthKeywords = const [],
    this.additionCount = 0,
    this.primaryKind,
    this.primaryName,
    this.primaryDurationMs = 0,
  });

  final String id;
  final String? parentId;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime occurredAt;
  final DateTime updatedAt;
  final int revision;
  final bool forXiaotong;
  final bool allowAi;
  final SongSnapshot? song;
  final String? albumPhotoId;
  final String? growthSummary;
  final List<String> growthKeywords;
  final int additionCount;

  final String? primaryKind;
  final String? primaryName;
  final int primaryDurationMs;

  String? get mediaLabel => switch (primaryKind) {
    'recording' => '一段原音',
    'image' => '照片',
    'video' => '视频',
    'audio' => '音频',
    'link' => '链接',
    'file' => '文件',
    _ => null,
  };

  String? get mediaDetail {
    if (primaryDurationMs > 0) {
      final seconds = Duration(milliseconds: primaryDurationMs).inSeconds;
      return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    }
    return primaryName;
  }

  String get displayTitle => title.isNotEmpty
      ? title
      : body.trim().isNotEmpty
      ? body.trim().split('\n').first
      : mediaLabel ?? '记录';

  factory RecordEntry.fromRow(Map<String, Object?> row) => RecordEntry(
    id: row['id'] as String,
    parentId: row['parent_id'] as String?,
    title: row['title'] as String,
    body: row['body'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    occurredAt: DateTime.fromMillisecondsSinceEpoch(row['occurred_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    revision: row['revision'] as int,
    forXiaotong: row['for_xiaotong'] == 1,
    allowAi: row['allow_ai'] == 1,
    song: row['song_json'] == null
        ? null
        : SongSnapshot.fromJson(
            jsonDecode(row['song_json'] as String) as Map<String, dynamic>,
          ),
    albumPhotoId: row['album_photo_id'] as String?,
    growthSummary: row['growth_summary'] as String?,
    growthKeywords: row['growth_keywords_json'] == null
        ? const []
        : (jsonDecode(row['growth_keywords_json'] as String) as List<dynamic>)
              .whereType<String>()
              .toList(),
    additionCount: row['addition_count'] as int? ?? 0,
    primaryKind: row['primary_kind'] as String?,
    primaryName: row['primary_name'] as String?,
    primaryDurationMs: row['primary_duration_ms'] as int? ?? 0,
  );
}

class RecordRevision {
  const RecordRevision({
    required this.number,
    required this.title,
    required this.body,
    required this.savedAt,
  });

  final int number;
  final String title;
  final String body;
  final DateTime savedAt;

  factory RecordRevision.fromRow(Map<String, Object?> row) => RecordRevision(
    number: row['number'] as int,
    title: row['title'] as String,
    body: row['body'] as String,
    savedAt: DateTime.fromMillisecondsSinceEpoch(row['saved_at'] as int),
  );
}

enum DraftKind { create, append, edit }

class RecordDraft {
  const RecordDraft({
    required this.id,
    required this.scope,
    required this.kind,
    required this.entryId,
    required this.targetId,
    required this.baseRevision,
    required this.occurredAt,
    this.title = '',
    this.body = '',
    this.forXiaotong = true,
    this.allowAi = true,
    this.song,
    this.recordingIds = const [],
    this.attachmentIds = const [],
    this.albumPhotoId,
    this.growthSuggestion,
    this.growthSuggestionConfirmed = false,
  });

  final String id;
  final String scope;
  final DraftKind kind;
  final String entryId;
  final String? targetId;
  final int? baseRevision;
  final DateTime occurredAt;
  final String title;
  final String body;
  final bool forXiaotong;
  final bool allowAi;
  final SongSnapshot? song;
  final List<String> recordingIds;
  final List<String> attachmentIds;
  final String? albumPhotoId;
  final GrowthFragmentSuggestion? growthSuggestion;
  final bool growthSuggestionConfirmed;

  RecordDraft withContent({
    required String title,
    required String body,
    required bool forXiaotong,
    required bool allowAi,
    required DateTime occurredAt,
  }) => RecordDraft(
    id: id,
    scope: scope,
    kind: kind,
    entryId: entryId,
    targetId: targetId,
    baseRevision: baseRevision,
    title: title,
    body: body,
    forXiaotong: forXiaotong,
    allowAi: allowAi,
    occurredAt: occurredAt,
    song: song,
    recordingIds: recordingIds,
    attachmentIds: attachmentIds,
    albumPhotoId: albumPhotoId,
    growthSuggestion: growthSuggestion,
    growthSuggestionConfirmed: growthSuggestionConfirmed,
  );

  RecordDraft withGrowthSuggestion(
    GrowthFragmentSuggestion? value, {
    bool confirmed = false,
  }) => RecordDraft(
    id: id,
    scope: scope,
    kind: kind,
    entryId: entryId,
    targetId: targetId,
    baseRevision: baseRevision,
    title: title,
    body: body,
    forXiaotong: forXiaotong,
    allowAi: allowAi,
    occurredAt: occurredAt,
    song: song,
    recordingIds: recordingIds,
    attachmentIds: attachmentIds,
    albumPhotoId: albumPhotoId,
    growthSuggestion: value,
    growthSuggestionConfirmed: confirmed,
  );

  RecordDraft withAttachments(List<String> value) => RecordDraft(
    id: id,
    scope: scope,
    kind: kind,
    entryId: entryId,
    targetId: targetId,
    baseRevision: baseRevision,
    title: title,
    body: body,
    forXiaotong: forXiaotong,
    allowAi: allowAi,
    occurredAt: occurredAt,
    song: song,
    recordingIds: recordingIds,
    attachmentIds: List.unmodifiable(value),
    albumPhotoId: albumPhotoId,
    growthSuggestion: growthSuggestion,
    growthSuggestionConfirmed: growthSuggestionConfirmed,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'scope': scope,
    'kind': kind.name,
    'entryId': entryId,
    'targetId': targetId,
    'baseRevision': baseRevision,
    'title': title,
    'body': body,
    'forXiaotong': forXiaotong,
    'allowAi': allowAi,
    'occurredAt': occurredAt.millisecondsSinceEpoch,
    'song': song?.toJson(),
    if (recordingIds.isNotEmpty) 'recordingIds': recordingIds,
    if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
    if (albumPhotoId != null) 'albumPhotoId': albumPhotoId,
    if (growthSuggestion != null)
      'growthSuggestion': growthSuggestion!.toJson(),
    if (growthSuggestion != null)
      'growthSuggestionConfirmed': growthSuggestionConfirmed,
  };

  factory RecordDraft.fromJson(Map<String, dynamic> value) => RecordDraft(
    id: value['id'] as String,
    scope: value['scope'] as String,
    kind: DraftKind.values.byName(value['kind'] as String),
    entryId: value['entryId'] as String,
    targetId: value['targetId'] as String?,
    baseRevision: value['baseRevision'] as int?,
    title: value['title'] as String,
    body: value['body'] as String,
    forXiaotong: value['forXiaotong'] as bool,
    allowAi: value['allowAi'] as bool,
    occurredAt: DateTime.fromMillisecondsSinceEpoch(value['occurredAt'] as int),
    song: value['song'] == null
        ? null
        : SongSnapshot.fromJson(value['song'] as Map<String, dynamic>),
    recordingIds: (value['recordingIds'] as List<dynamic>? ?? [])
        .cast<String>(),
    attachmentIds: (value['attachmentIds'] as List<dynamic>? ?? [])
        .cast<String>(),
    albumPhotoId: value['albumPhotoId'] as String?,
    growthSuggestion: value['growthSuggestion'] == null
        ? null
        : GrowthFragmentSuggestion.fromJson(
            value['growthSuggestion'] as Map<String, dynamic>,
          ),
    growthSuggestionConfirmed:
        value['growthSuggestionConfirmed'] as bool? ?? false,
  );
}

class RecordConflict implements Exception {
  const RecordConflict(this.message);
  final String message;
  @override
  String toString() => message;
}
