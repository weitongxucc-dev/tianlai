import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

Future<File> writeSyntheticWave(
  Directory directory,
  String name, {
  int frequency = 440,
  int milliseconds = 2000,
}) async {
  const sampleRate = 8000;
  final samples = sampleRate * milliseconds ~/ 1000;
  final data = ByteData(44 + samples * 2);
  void ascii(int offset, String text) {
    for (var index = 0; index < text.length; index++) {
      data.setUint8(offset + index, text.codeUnitAt(index));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, data.lengthInBytes - 8, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, samples * 2, Endian.little);
  for (var index = 0; index < samples; index++) {
    data.setInt16(
      44 + index * 2,
      (math.sin(2 * math.pi * frequency * index / sampleRate) * 3000).round(),
      Endian.little,
    );
  }
  return File('${directory.path}/$name.wav')
    ..writeAsBytesSync(data.buffer.asUint8List(), flush: true);
}
