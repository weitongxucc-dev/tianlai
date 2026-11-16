import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class CoverArt {
  const CoverArt(this.bytes, this.extension);
  final Uint8List bytes;
  final String extension;
}

class AudioMetadata {
  const AudioMetadata({
    this.title,
    this.artist,
    this.album,
    this.trackNumber,
    this.discNumber,
    this.cover,
    this.lyrics,
  });

  final String? title;
  final String? artist;
  final String? album;
  final int? trackNumber;
  final int? discNumber;
  final CoverArt? cover;

  /// 文件内嵌歌词（USLT / LYRICS / ©lyr）。可能是带时间轴的 LRC，
  /// 也可能是纯文本；由 Lyrics.parse 决定是否跟随播放。
  final String? lyrics;
}

Future<AudioMetadata> readAudioMetadata(File file, String extension) async {
  try {
    final length = await file.length();
    if (length > 64 * 1024 * 1024) return const AudioMetadata();
    final bytes = Uint8List.fromList(await file.readAsBytes());
    return switch (extension) {
      '.mp3' => _readId3(bytes),
      '.flac' => _readFlac(bytes),
      '.ogg' || '.opus' => _readOgg(bytes),
      '.m4a' || '.alac' => _readM4a(bytes),
      _ => const AudioMetadata(),
    };
  } on FormatException {
    return const AudioMetadata();
  } on FileSystemException {
    return const AudioMetadata();
  }
}

AudioMetadata _readId3(Uint8List bytes) {
  if (bytes.length < 10 ||
      ascii.decode(bytes.sublist(0, 3), allowInvalid: true) != 'ID3') {
    return const AudioMetadata();
  }
  final version = bytes[3];
  if (version < 3 || version > 4) return const AudioMetadata();
  final size = _syncSafe(bytes.sublist(6, 10));
  final end = (10 + size).clamp(10, bytes.length);
  var offset = 10;
  String? title;
  String? artist;
  String? album;
  int? track;
  int? disc;
  CoverArt? cover;
  String? lyrics;
  while (offset + 10 <= end) {
    final id = ascii.decode(
      bytes.sublist(offset, offset + 4),
      allowInvalid: true,
    );
    if (id.codeUnits.every((value) => value == 0)) break;
    final frameSize = version == 4
        ? _syncSafe(bytes.sublist(offset + 4, offset + 8))
        : _u32(bytes, offset + 4);
    final start = offset + 10;
    final frameEnd = start + frameSize;
    if (frameEnd > end || frameSize == 0) break;
    final body = bytes.sublist(start, frameEnd);
    switch (id) {
      case 'TIT2':
        title = _firstText(body);
      case 'TPE1':
        artist = _firstText(body);
      case 'TALB':
        album = _firstText(body);
      case 'TRCK':
        track = _leadingNumber(_firstText(body));
      case 'TPOS':
        disc = _leadingNumber(_firstText(body));
      case 'APIC':
        cover ??= _readApic(body);
      case 'USLT':
        lyrics ??= _readUslt(body);
    }
    offset = frameEnd;
  }
  return AudioMetadata(
    title: title,
    artist: artist,
    album: album,
    trackNumber: track,
    discNumber: disc,
    cover: cover,
    lyrics: lyrics,
  );
}

AudioMetadata _readFlac(Uint8List bytes) {
  if (bytes.length < 4 || ascii.decode(bytes.sublist(0, 4)) != 'fLaC') {
    return const AudioMetadata();
  }
  var offset = 4;
  String? title;
  String? artist;
  String? album;
  int? track;
  int? disc;
  CoverArt? cover;
  String? lyrics;
  var last = false;
  while (!last && offset + 4 <= bytes.length) {
    final header = bytes[offset];
    final size =
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    final start = offset + 4;
    final end = start + size;
    if (end > bytes.length) break;
    last = header & 0x80 != 0;
    if ((header & 0x7f) == 4) {
      final comments = _readVorbisComments(bytes.sublist(start, end));
      title ??= comments['TITLE'];
      artist ??= comments['ARTIST'];
      album ??= comments['ALBUM'];
      track ??= _leadingNumber(comments['TRACKNUMBER']);
      disc ??= _leadingNumber(comments['DISCNUMBER']);
      lyrics ??= _cleanLyrics(comments['LYRICS'] ?? comments['UNSYNCEDLYRICS']);
    } else if ((header & 0x7f) == 6) {
      cover ??= _readPictureBlock(bytes.sublist(start, end));
    }
    offset = end;
  }
  return AudioMetadata(
    title: title,
    artist: artist,
    album: album,
    trackNumber: track,
    discNumber: disc,
    cover: cover,
    lyrics: lyrics,
  );
}

AudioMetadata _readOgg(Uint8List bytes) {
  final comments = <String, String>{};
  final marker = _indexOf(bytes, ascii.encode('vorbis'));
  if (marker < 0 || marker + 7 >= bytes.length) return const AudioMetadata();
  final start = marker + 7;
  final parsed = _readVorbisComments(bytes.sublist(start));
  comments.addAll(parsed);
  return AudioMetadata(
    title: comments['TITLE'],
    artist: comments['ARTIST'],
    album: comments['ALBUM'],
    trackNumber: _leadingNumber(comments['TRACKNUMBER']),
    discNumber: _leadingNumber(comments['DISCNUMBER']),
    lyrics: _cleanLyrics(comments['LYRICS'] ?? comments['UNSYNCEDLYRICS']),
  );
}

AudioMetadata _readM4a(Uint8List bytes) {
  final values = <String, String>{};
  CoverArt? cover;
  void visit(int start, int end) {
    var offset = start;
    while (offset + 8 <= end) {
      final size = _u32(bytes, offset);
      if (size < 8 || offset + size > end) return;
      final type = latin1.decode(bytes.sublist(offset + 4, offset + 8));
      final bodyStart = offset + 8;
      final bodyEnd = offset + size;
      if (type == 'meta') {
        if (bodyStart + 4 <= bodyEnd) visit(bodyStart + 4, bodyEnd);
      } else if (type == 'data' && bodyStart + 8 <= bodyEnd) {
        final value = bytes.sublist(bodyStart + 8, bodyEnd);
        final parent = values.remove('_lastAtom');
        if (parent == 'covr') {
          cover ??= _coverFromBytes(value);
        } else if (parent == 'trkn' || parent == 'disk') {
          if (value.length >= 4) {
            values[parent!] = '${(value[2] << 8) | value[3]}';
          }
        } else {
          values[parent ?? ''] = utf8
              .decode(value, allowMalformed: true)
              .trim();
        }
      } else if (type == '©nam' ||
          type == '©ART' ||
          type == '©alb' ||
          type == '©lyr' ||
          type == 'trkn' ||
          type == 'disk' ||
          type == 'covr') {
        values['_lastAtom'] = type;
        visit(bodyStart, bodyEnd);
        values.remove('_lastAtom');
      } else if (const {'moov', 'udta', 'ilst'}.contains(type)) {
        visit(bodyStart, bodyEnd);
      }
      offset += size;
    }
  }

  visit(0, bytes.length);
  return AudioMetadata(
    title: values['©nam'],
    artist: values['©ART'],
    album: values['©alb'],
    trackNumber: int.tryParse(values['trkn'] ?? ''),
    discNumber: int.tryParse(values['disk'] ?? ''),
    cover: cover,
    lyrics: _cleanLyrics(values['©lyr']),
  );
}

Map<String, String> _readVorbisComments(Uint8List bytes) {
  final values = <String, String>{};
  if (bytes.length < 8) return values;
  var offset = 0;
  final vendorLength = _u32le(bytes, offset);
  offset += 4 + vendorLength;
  if (offset + 4 > bytes.length) return values;
  final count = _u32le(bytes, offset);
  offset += 4;
  for (var index = 0; index < count && offset + 4 <= bytes.length; index++) {
    final length = _u32le(bytes, offset);
    offset += 4;
    if (offset + length > bytes.length) break;
    final comment = utf8.decode(
      bytes.sublist(offset, offset + length),
      allowMalformed: true,
    );
    final separator = comment.indexOf('=');
    if (separator > 0) {
      values[comment.substring(0, separator).toUpperCase()] = comment.substring(
        separator + 1,
      );
    }
    offset += length;
  }
  return values;
}

CoverArt? _readPictureBlock(Uint8List bytes) {
  if (bytes.length < 32) return null;
  var offset = 0;
  final type = _u32be(bytes, offset);
  offset += 4;
  final mimeLength = _u32be(bytes, offset);
  offset += 4;
  if (type != 3 || offset + mimeLength + 4 > bytes.length) return null;
  final mime = ascii
      .decode(bytes.sublist(offset, offset + mimeLength), allowInvalid: true)
      .toLowerCase();
  offset += mimeLength;
  final descriptionLength = _u32be(bytes, offset);
  offset += 4;
  if (offset + descriptionLength + 20 > bytes.length) return null;
  offset += descriptionLength + 16;
  final imageLength = _u32be(bytes, offset);
  offset += 4;
  if (imageLength > 4 * 1024 * 1024 || offset + imageLength > bytes.length) {
    return null;
  }
  final image = Uint8List.fromList(bytes.sublist(offset, offset + imageLength));
  return CoverArt(image, _extensionForMime(mime, image));
}

/// USLT 帧：编码(1) + 语言(3) + 内容描述(终止符结尾) + 歌词正文。
/// 与 APIC 的差异只有开头少了 MIME，多出 3 字节语言。
String? _readUslt(Uint8List bytes) {
  if (bytes.length < 5) return null;
  final encoding = bytes[0];
  var offset = 4;
  final descriptionEnd = encoding == 1 || encoding == 2
      ? _utf16Terminator(bytes, offset)
      : bytes.indexOf(0, offset);
  if (descriptionEnd < 0) return null;
  offset = encoding == 1 || encoding == 2
      ? descriptionEnd + 2
      : descriptionEnd + 1;
  if (offset >= bytes.length) return null;
  return _cleanLyrics(_decodeText(encoding, bytes.sublist(offset)));
}

/// 歌词正文统一换行、去掉首尾空白；空内容按缺失处理。
String? _cleanLyrics(String? value) {
  if (value == null) return null;
  final cleaned = value
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\u0000')
      .first
      .trim();
  return cleaned.isEmpty ? null : cleaned;
}

CoverArt? _readApic(Uint8List bytes) {
  if (bytes.length < 4) return null;
  final encoding = bytes[0];
  var offset = 1;
  final mimeEnd = bytes.indexOf(0, offset);
  if (mimeEnd < 0 || mimeEnd + 1 >= bytes.length) return null;
  final mime = latin1.decode(bytes.sublist(offset, mimeEnd)).toLowerCase();
  offset = mimeEnd + 2;
  if (offset >= bytes.length) return null;
  final descriptionEnd = encoding == 1 || encoding == 2
      ? _utf16Terminator(bytes, offset)
      : bytes.indexOf(0, offset);
  if (descriptionEnd < 0 || descriptionEnd >= bytes.length) return null;
  offset = encoding == 1 || encoding == 2
      ? descriptionEnd + 2
      : descriptionEnd + 1;
  if (offset >= bytes.length) return null;
  if (bytes.length - offset > 4 * 1024 * 1024) return null;
  final image = Uint8List.fromList(bytes.sublist(offset));
  return CoverArt(image, _extensionForMime(mime, image));
}

CoverArt? _coverFromBytes(Uint8List bytes) {
  if (bytes.length > 4 * 1024 * 1024) return null;
  if (bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    return CoverArt(bytes, 'png');
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return CoverArt(bytes, 'jpg');
  }
  return null;
}

String _extensionForMime(String mime, Uint8List bytes) =>
    mime.contains('png') ||
        (bytes.length > 1 && bytes[0] == 0x89 && bytes[1] == 0x50)
    ? 'png'
    : 'jpg';

/// 解析一个文本帧（首字节是编码，其后是文本与可选终止符）。
///
/// - encoding 0（ID3v2.3 规定 ISO-8859-1）：只接受纯 ASCII。实际文件里常见把
///   GBK 写进 encoding 0；Dart 没有内置 GBK 解码器，本包也不为此引入依赖，
///   因此含 >= 0x80 字节时视为「编码不可识别」返回 null，由上层回退到文件名，
///   用户可在 App 内改歌名/歌手，而不是展示乱码。
/// - encoding 1/2（UTF-16 带/不带 BOM）：终止符是 2 字节对齐的 `00 00`。
///   逐字节找 `0x00` 会把低字节为 0 的汉字（如 U+4E00「一」、U+5F00「开」）
///   截断成半个字符，所以必须按 2 字节步进扫描。
/// - encoding 3（UTF-8）：按单字节 NUL 终止，容忍非法序列并去掉 BOM。
String? _firstText(Uint8List bytes) {
  if (bytes.isEmpty) return null;
  final encoding = bytes[0];
  if (encoding == 1 || encoding == 2) {
    final terminator = _utf16Terminator(bytes, 1);
    final end = terminator < 0 ? bytes.length : terminator;
    return _cleanText(_decodeText(encoding, bytes.sublist(1, end)));
  }
  final terminator = bytes.indexOf(0, 1);
  final body = bytes.sublist(1, terminator < 0 ? bytes.length : terminator);
  if (encoding == 0 && body.any((byte) => byte >= 0x80)) return null;
  return _cleanText(_decodeText(encoding, body));
}

/// 去掉帧内残留的 NUL 与首尾空白；空文本按缺失处理。
String? _cleanText(String value) {
  final cleaned = value.split('\u0000').first.trim();
  return cleaned.isEmpty ? null : cleaned;
}

String _decodeText(int encoding, Uint8List bytes) {
  if (encoding == 3) {
    final start =
        bytes.length >= 3 &&
            bytes[0] == 0xef &&
            bytes[1] == 0xbb &&
            bytes[2] == 0xbf
        ? 3
        : 0;
    return utf8.decode(bytes.sublist(start), allowMalformed: true);
  }
  if (encoding == 1 || encoding == 2) return _decodeUtf16(bytes, encoding == 2);
  return latin1.decode(bytes, allowInvalid: true);
}

String _decodeUtf16(Uint8List bytes, bool bigEndian) {
  var offset = 0;
  var endian = bigEndian;
  if (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xfe) {
    endian = false;
    offset = 2;
  } else if (bytes.length >= 2 && bytes[0] == 0xfe && bytes[1] == 0xff) {
    endian = true;
    offset = 2;
  }
  final codes = <int>[];
  for (; offset + 1 < bytes.length; offset += 2) {
    codes.add(
      endian
          ? (bytes[offset] << 8) | bytes[offset + 1]
          : bytes[offset] | (bytes[offset + 1] << 8),
    );
  }
  return String.fromCharCodes(codes);
}

int? _leadingNumber(String? value) => value == null
    ? null
    : int.tryParse(RegExp(r'^\s*(\d+)').firstMatch(value)?.group(1) ?? '');
int _u32(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
int _u32be(Uint8List b, int o) => _u32(b, o);
int _u32le(Uint8List b, int o) =>
    b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
int _syncSafe(List<int> b) => (b[0] << 21) | (b[1] << 14) | (b[2] << 7) | b[3];
int _indexOf(Uint8List bytes, List<int> needle) {
  for (var i = 0; i + needle.length <= bytes.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (bytes[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  return -1;
}

int _utf16Terminator(Uint8List bytes, int start) {
  for (var i = start; i + 1 < bytes.length; i += 2) {
    if (bytes[i] == 0 && bytes[i + 1] == 0) return i;
  }
  return -1;
}
