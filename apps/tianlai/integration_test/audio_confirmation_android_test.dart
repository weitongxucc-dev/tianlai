import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/media/original_audio_device.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:uuid/uuid.dart';

Future<File> makeSilence(
  Directory directory,
  String name,
  int milliseconds,
) async {
  final bytes = Uint8List(44 + milliseconds * 32);
  final header = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, 'RIFF'.codeUnits);
  header.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setRange(8, 16, 'WAVEfmt '.codeUnits);
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 16000, Endian.little);
  header.setUint32(28, 32000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, 'data'.codeUnits);
  header.setUint32(40, bytes.length - 44, Endian.little);
  return File('${directory.path}/$name').writeAsBytes(bytes, flush: true);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android 原生回执：分片、暂停继续、完成、释放、会话隔离与录音停止', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('原生音频确认验收'))),
    );
    final support = await getApplicationSupportDirectory();
    final directory = await Directory(
      '${support.path}/recordings/${const Uuid().v4()}',
    ).create(recursive: true);
    final first = await makeSilence(directory, 'first.wav', 1400);
    final second = await makeSilence(directory, 'second.wav', 1800);
    final device = AndroidOriginalAudioDevice();
    OriginalAudioStatus? status;
    final subscription = device.states.listen((value) => status = value);
    Future<void> waitFor(bool Function() ready) async {
      for (var attempt = 0; attempt < 70 && !ready(); attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(
        ready(),
        isTrue,
        reason:
            'native=${status?.state}, playing=${status?.playing}, index=${status?.index}, position=${status?.positionMs}',
      );
    }

    await device.load([first.path, second.path]);
    await device.play();
    await waitFor(() => status!.playing && status!.positionMs > 200);
    await device.pause();
    await waitFor(() => status!.state == 'paused' && !status!.playing);
    final pausedPosition = status!.positionMs;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(
      status!.positionMs,
      inInclusiveRange(pausedPosition, pausedPosition + 30),
    );
    await device.load([first.path, second.path]);
    expect(status!.positionMs, pausedPosition);
    await device.play();
    await waitFor(
      () => status!.index == 1 && status!.playing && status!.positionMs > 200,
    );
    await waitFor(() => status!.state == 'completed' && !status!.playing);
    await device.load([first.path, second.path]);
    await device.play();
    await device.pause();

    final next = AndroidOriginalAudioDevice();
    await next.load([second.path]);
    await next.play();
    await device.dispose();
    expect(status!.state, 'absent');
    await next.pause();
    await next.dispose();
    await subscription.cancel();

    final recording = AndroidRecordingDevice();
    final permitted =
        await recording.permission() ||
        await recording.permission(request: true);
    expect(permitted, isTrue);
    final id = const Uuid().v4();
    final captureDirectory = '${support.path}/recordings/$id';
    final started = await recording.command('start', id, captureDirectory);
    expect(started['state'], 'recording');
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final stopped = await recording.command('stop', id, captureDirectory);
    expect(stopped['id'], id);
    expect(stopped['state'], 'ready');
    final ended = await recording.status();
    expect(ended['state'], 'ready');
    expect(
      (await Directory(captureDirectory).list().toList()).whereType<File>().any(
        (file) => file.path.endsWith('.wav'),
      ),
      isTrue,
    );
    debugPrint(
      'NATIVE_AUDIO_CONFIRMED: ordered=2 pausePosition=$pausedPosition completion=true replay=true oldOwnerAbsent=true microphoneStopped=${ended['state']}',
    );
  });
}
