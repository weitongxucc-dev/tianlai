import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'music_library.dart';

/// 本版接受的音频扩展名（含点）。
const supportedAudioExtensions = {
  '.mp3',
  '.flac',
  '.m4a',
  '.aac',
  '.alac',
  '.wav',
  '.ogg',
  '.opus',
};

/// 按文件头识别格式；识别不出返回 null。
///
/// 系统文件选择器给的临时文件名不一定带扩展名（MIUI Android 10 会把
/// 「天空之城.mp3」存成「天空之城」），只按路径判断会把正常音频当成
/// 「格式暂不支持」。格式是内容属性，这里以文件头为准。
Future<String?> detectAudioExtension(File file) async {
  final handle = await file.open();
  try {
    final header = await handle.read(64);
    if (header.length < 12) return null;
    String text(int offset, int length) => ascii.decode(
      header.sublist(offset, offset + length),
      allowInvalid: true,
    );
    if (text(0, 4) == 'RIFF' && text(8, 4) == 'WAVE') return '.wav';
    if (text(0, 4) == 'fLaC') return '.flac';
    if (text(0, 4) == 'OggS') return '.ogg';
    if (text(4, 4) == 'ftyp') return '.m4a';
    // ADTS 与 MP3 帧同步都以 0xFF 0xF? 开头，先认 ADTS 的层字段再落回 MP3。
    if (_hasAdts(header)) return '.aac';
    if (text(0, 3) == 'ID3' ||
        (header[0] == 0xff && header[1] & 0xe0 == 0xe0)) {
      return '.mp3';
    }
    return null;
  } on FormatException {
    return null;
  } finally {
    await handle.close();
  }
}

/// 按文件头识别封面图片格式，返回带点的扩展名；识别不出返回 null。
/// 同样不依赖选择器给的临时文件名。
Future<String?> detectImageExtension(File file) async {
  final handle = await file.open();
  try {
    final header = await handle.read(12);
    if (header.length < 12) return null;
    if (header[0] == 0xff && header[1] == 0xd8 && header[2] == 0xff) {
      return '.jpg';
    }
    if (header[0] == 0x89 &&
        header[1] == 0x50 &&
        header[2] == 0x4e &&
        header[3] == 0x47) {
      return '.png';
    }
    if (ascii.decode(header.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(header.sublist(8, 12), allowInvalid: true) == 'WEBP') {
      return '.webp';
    }
    return null;
  } on FormatException {
    return null;
  } finally {
    await handle.close();
  }
}

Future<void> validateAudioFile(File file, String extension) async {
  final size = await file.length();
  if (size < 4) throw const MusicFailure('音频文件过短或格式不完整');
  final handle = await file.open();
  try {
    final header = await handle.read(16);
    switch (extension) {
      case '.wav':
        await _validateWave(handle, size, header);
      case '.flac':
        await _validateFlac(handle, size, header);
      case '.ogg':
      case '.opus':
        await _validateOgg(handle, size, extension);
      case '.m4a':
      case '.alac':
        await _validateM4a(handle, size);
      case '.aac':
        if (!_hasAdts(header)) {
          throw const MusicFailure('AAC 文件缺少有效的 ADTS 帧头');
        }
      case '.mp3':
        await _validateMp3(handle, size, header);
    }
  } finally {
    await handle.close();
  }
}

Future<void> _validateWave(
  RandomAccessFile handle,
  int length,
  List<int> header,
) async {
  if (header.length < 12 ||
      ascii.decode(header.sublist(0, 4), allowInvalid: true) != 'RIFF' ||
      ascii.decode(header.sublist(8, 12), allowInvalid: true) != 'WAVE') {
    throw const MusicFailure('WAV 文件头损坏');
  }
  final declared =
      ByteData.sublistView(
        Uint8List.fromList(header),
      ).getUint32(4, Endian.little) +
      8;
  if (declared > length || declared < 44) {
    throw const MusicFailure('WAV 文件不完整');
  }
  var offset = 12;
  var hasFormat = false;
  var hasAudio = false;
  while (offset + 8 <= declared) {
    await handle.setPosition(offset);
    final chunk = await handle.read(8);
    if (chunk.length != 8) throw const MusicFailure('WAV 音频块不完整');
    final bytes = Uint8List.fromList(chunk);
    final chunkSize = ByteData.sublistView(bytes).getUint32(4, Endian.little);
    final type = ascii.decode(chunk.sublist(0, 4), allowInvalid: true);
    if (offset + 8 + chunkSize > declared) {
      throw const MusicFailure('WAV 音频块不完整');
    }
    if (type == 'fmt ' && chunkSize >= 16) hasFormat = true;
    if (type == 'data' && chunkSize > 0) hasAudio = true;
    offset += 8 + chunkSize + chunkSize % 2;
  }
  if (!hasFormat || !hasAudio) {
    throw const MusicFailure('WAV 缺少有效的格式或音频数据');
  }
}

Future<void> _validateFlac(
  RandomAccessFile handle,
  int length,
  List<int> header,
) async {
  if (header.length < 4 || ascii.decode(header.sublist(0, 4)) != 'fLaC') {
    throw const MusicFailure('FLAC 文件头损坏');
  }
  var offset = 4;
  var hasStreamInfo = false;
  var last = false;
  while (!last) {
    if (offset + 4 > length) throw const MusicFailure('FLAC 元数据不完整');
    await handle.setPosition(offset);
    final block = await handle.read(4);
    final blockSize = (block[1] << 16) | (block[2] << 8) | block[3];
    last = block[0] & 0x80 != 0;
    if ((block[0] & 0x7f) == 0 && blockSize < 34) {
      throw const MusicFailure('FLAC 缺少有效的 STREAMINFO');
    }
    if ((block[0] & 0x7f) == 0) hasStreamInfo = true;
    offset += 4 + blockSize;
    if (offset > length) throw const MusicFailure('FLAC 元数据或音频数据不完整');
  }
  if (!hasStreamInfo) throw const MusicFailure('FLAC 缺少有效的 STREAMINFO');
  if (offset >= length) throw const MusicFailure('FLAC 缺少音频数据');
}

Future<void> _validateOgg(
  RandomAccessFile handle,
  int length,
  String extension,
) async {
  await handle.setPosition(0);
  final header = await handle.read(27);
  if (header.length != 27 || ascii.decode(header.sublist(0, 4)) != 'OggS') {
    throw const MusicFailure('Ogg 文件头损坏');
  }
  final pageSegments = header[26];
  final segmentTable = await handle.read(pageSegments);
  if (segmentTable.length != pageSegments) {
    throw const MusicFailure('Ogg 页面不完整');
  }
  final pageLength =
      27 + pageSegments + segmentTable.fold<int>(0, (sum, size) => sum + size);
  if (pageLength > length) throw const MusicFailure('Ogg 音频页不完整');
  await handle.setPosition(0);
  final sample = await handle.read(length.clamp(0, 1024 * 1024));
  final text = latin1.decode(sample, allowInvalid: true);
  if (extension == '.opus' && !text.contains('OpusHead')) {
    throw const MusicFailure('Opus 文件缺少 OpusHead');
  }
  if (extension == '.ogg' &&
      !text.contains('vorbis') &&
      !text.contains('OpusHead')) {
    throw const MusicFailure('Ogg 文件缺少已识别的音频头');
  }
}

Future<void> _validateM4a(RandomAccessFile handle, int length) async {
  await handle.setPosition(0);
  final sample = await handle.read(length.clamp(0, 1024 * 1024));
  if (sample.length < 12 ||
      ascii.decode(sample.sublist(4, 8), allowInvalid: true) != 'ftyp') {
    throw const MusicFailure('M4A 文件缺少有效的 ftyp 容器头');
  }
}

Future<void> _validateMp3(
  RandomAccessFile handle,
  int length,
  List<int> header,
) async {
  var offset = 0;
  if (header.length >= 10 &&
      ascii.decode(header.sublist(0, 3), allowInvalid: true) == 'ID3') {
    final tagSize = _syncSafe(header.sublist(6, 10));
    offset = 10 + tagSize + ((header[5] & 0x10) != 0 ? 10 : 0);
    if (offset > length) throw const MusicFailure('MP3 ID3 标签不完整');
  }
  final limit = length.clamp(offset, 1024 * 1024);
  await handle.setPosition(offset);
  final bytes = await handle.read(limit - offset);
  for (var index = 0; index + 3 < bytes.length; index++) {
    if (bytes[index] != 0xff || bytes[index + 1] & 0xe0 != 0xe0) continue;
    final headerWord =
        (bytes[index] << 24) |
        (bytes[index + 1] << 16) |
        (bytes[index + 2] << 8) |
        bytes[index + 3];
    final layer = (headerWord >> 17) & 3;
    final bitrate = (headerWord >> 12) & 15;
    final sampleRate = (headerWord >> 10) & 3;
    if (layer != 0 && bitrate != 0 && bitrate != 15 && sampleRate != 3) return;
  }
  throw const MusicFailure('MP3 文件缺少有效的音频帧');
}

bool _hasAdts(List<int> bytes) =>
    bytes.length >= 2 && bytes[0] == 0xff && (bytes[1] & 0xf6) == 0xf0;

int _syncSafe(List<int> bytes) =>
    (bytes[0] << 21) | (bytes[1] << 14) | (bytes[2] << 7) | bytes[3];
