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
    Future<T> nativeStep<T>(String name, Future<T> operation) async {
      try {
        return await operation.timeout(const Duration(seconds: 20));
      } catch (error, stack) {
        debugPrint('NATIVE_AUDIO_STEP_FAILED: $name: $error\n$stack');
        rethrow;
      }
    }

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

    await nativeStep(
      'original-load-first',
      device.load([first.path, second.path]),
    );
    await nativeStep('original-play-first', device.play());
    await waitFor(() => status!.playing && status!.positionMs > 200);
    await nativeStep('original-pause-first', device.pause());
    await waitFor(() => status!.state == 'paused' && !status!.playing);
    final pausedPosition = status!.positionMs;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(
      status!.positionMs,
      inInclusiveRange(pausedPosition, pausedPosition + 30),
    );
    await nativeStep(
      'original-reload-after-pause',
      device.load([first.path, second.path]),
    );
    expect(status!.positionMs, pausedPosition);
    await nativeStep('original-play-second', device.play());
    await waitFor(
      () => status!.index == 1 && status!.playing && status!.positionMs > 200,
    );
    await waitFor(() => status!.state == 'completed' && !status!.playing);
    await nativeStep(
      'original-reload-for-owner-check',
      device.load([first.path, second.path]),
    );
    await nativeStep('original-play-owner-check', device.play());
    await nativeStep('original-pause-owner-check', device.pause());

    final next = AndroidOriginalAudioDevice();
    await nativeStep('second-owner-load', next.load([second.path]));
    await nativeStep('second-owner-play', next.play());
    await nativeStep('first-owner-dispose', device.dispose());
    expect(status!.state, 'absent');
    await nativeStep('second-owner-pause', next.pause());
    await nativeStep('second-owner-dispose', next.dispose());
    await nativeStep(
      'original-state-subscription-cancel',
      subscription.cancel(),
    );

    final recording = AndroidRecordingDevice();
    final permitted =
        await nativeStep(
          'recording-permission-check',
          recording.permission(),
        ) ||
        await nativeStep(
          'recording-permission-request',
          recording.permission(request: true),
        );
    expect(permitted, isTrue);
    final id = const Uuid().v4();
    final captureDirectory = '${support.path}/recordings/$id';
    final started = await nativeStep(
      'recording-start',
      recording.command('start', id, captureDirectory),
    );
    expect(started['state'], 'recording');
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final stopped = await nativeStep(
      'recording-stop',
      recording.command('stop', id, captureDirectory),
    );
    expect(stopped['id'], id);
    expect(stopped['state'], 'ready');
    final ended = await nativeStep(
      'recording-final-status',
      recording.status(),
    );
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
