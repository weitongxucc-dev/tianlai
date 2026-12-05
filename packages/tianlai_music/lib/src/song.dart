import 'lyrics.dart';

/// 可安全交给宿主记录流程的当前歌曲快照。
///
/// 只包含稳定身份和展示元数据，不携带歌词、原件字节或临时文件路径。
final class SongReference {
  const SongReference({
    required this.id,
    required this.title,
    required this.artist,
  });

  final String id;
  final String title;
  final String artist;
}

class LocalSong {
  const LocalSong({
    required this.reference,
    required this.fileName,
    required this.bytes,
    required this.duration,
    this.lyrics,
    this.album,
    this.trackNumber,
    this.discNumber,
    this.coverFileName,
    this.lyricsOffset = Duration.zero,
    this.preserveReference = false,
  });

  final SongReference reference;
  final String fileName;
  final bool preserveReference;
  final int bytes;
  final Duration duration;
  final String? lyrics;
  final String? album;
  final int? trackNumber;
  final int? discNumber;
  final String? coverFileName;

  /// 这首歌的歌词整体偏移；正数表示歌词延后，负数表示提前。
  /// 内嵌 LRC 的 `[offset:]` 已在解析时生效，这里叠加在解析结果之上。
  final Duration lyricsOffset;

  LocalSong withLyrics(String value) => LocalSong(
    reference: reference,
    fileName: fileName,
    bytes: bytes,
    preserveReference: preserveReference,
    duration: duration,
    lyrics: value,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    coverFileName: coverFileName,
    lyricsOffset: lyricsOffset,
  );

  LocalSong withLyricsOffset(Duration value) => LocalSong(
    reference: reference,
    fileName: fileName,
    bytes: bytes,
    preserveReference: preserveReference,
    duration: duration,
    lyrics: lyrics,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    coverFileName: coverFileName,
    lyricsOffset: clampLyricsOffset(value),
  );

  LocalSong withMetadata({
    required String title,
    required String artist,
    String? album,
    int? trackNumber,
    int? discNumber,
    String? coverFileName,
  }) => LocalSong(
    reference: SongReference(id: reference.id, title: title, artist: artist),
    fileName: fileName,
    bytes: bytes,
    preserveReference: preserveReference,
    duration: duration,
    lyrics: lyrics,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    coverFileName: coverFileName,
    lyricsOffset: lyricsOffset,
  );

  Map<String, Object?> toJson() => {
    'id': reference.id,
    'title': reference.title,
    'artist': reference.artist,
    'fileName': fileName,
    if (preserveReference) 'preserveReference': true,
    'bytes': bytes,
    'durationMs': duration.inMilliseconds,
    'lyrics': lyrics,
    'album': album,
    'trackNumber': trackNumber,
    'discNumber': discNumber,
    'coverFileName': coverFileName,
    'lyricsOffsetMs': lyricsOffset.inMilliseconds,
  };

  factory LocalSong.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final fileName = json['fileName'] as String;
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id) ||
        !RegExp(
          r'^[a-f0-9]{64}\.(mp3|flac|m4a|aac|alac|wav|ogg|opus)$',
        ).hasMatch(fileName) ||
        !fileName.startsWith('$id.')) {
      throw const FormatException('音乐索引中的文件身份无效');
    }
    final bytes = json['bytes'] as int;
    final durationMs = json['durationMs'] as int;
    if (bytes <= 0 || durationMs <= 0) {
      throw const FormatException('音乐索引中的文件信息无效');
    }
    final trackNumber = json['trackNumber'] as int?;
    final discNumber = json['discNumber'] as int?;
    final coverFileName = json['coverFileName'] as String?;
    // 旧版索引没有这个字段，按 0 处理；异常值限制回 ±30 秒，避免阻塞曲库打开。
    final lyricsOffsetMs = json['lyricsOffsetMs'] as int? ?? 0;
    if ((trackNumber != null && trackNumber <= 0) ||
        (discNumber != null && discNumber <= 0) ||
        (coverFileName != null &&
            !RegExp(
              r'^[a-f0-9]{64}\.(jpg|jpeg|png|webp)$',
            ).hasMatch(coverFileName))) {
      throw const FormatException('音乐索引中的标签信息无效');
    }
    return LocalSong(
      reference: SongReference(
        id: id,
        title: json['title'] as String,
        artist: json['artist'] as String,
      ),
      fileName: fileName,
      bytes: bytes,
      preserveReference: json['preserveReference'] == true,
      duration: Duration(milliseconds: durationMs),
      lyrics: json['lyrics'] as String?,
      album: json['album'] as String?,
      trackNumber: trackNumber,
      discNumber: discNumber,
      coverFileName: coverFileName,
      lyricsOffset: clampLyricsOffset(Duration(milliseconds: lyricsOffsetMs)),
    );
  }
}
