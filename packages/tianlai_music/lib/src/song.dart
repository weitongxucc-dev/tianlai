class SongReference {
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
  });

  final SongReference reference;
  final String fileName;
  final int bytes;
  final Duration duration;
  final String? lyrics;
  final String? album;
  final int? trackNumber;
  final int? discNumber;
  final String? coverFileName;

  LocalSong withLyrics(String value) => LocalSong(
    reference: reference,
    fileName: fileName,
    bytes: bytes,
    duration: duration,
    lyrics: value,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    coverFileName: coverFileName,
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
    duration: duration,
    lyrics: lyrics,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    coverFileName: coverFileName,
  );

  Map<String, Object?> toJson() => {
    'id': reference.id,
    'title': reference.title,
    'artist': reference.artist,
    'fileName': fileName,
    'bytes': bytes,
    'durationMs': duration.inMilliseconds,
    'lyrics': lyrics,
    'album': album,
    'trackNumber': trackNumber,
    'discNumber': discNumber,
    'coverFileName': coverFileName,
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
      duration: Duration(milliseconds: durationMs),
      lyrics: json['lyrics'] as String?,
      album: json['album'] as String?,
      trackNumber: trackNumber,
      discNumber: discNumber,
      coverFileName: coverFileName,
    );
  }
}
