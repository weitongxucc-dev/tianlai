import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:uuid/uuid.dart';

const _recordingChannel = MethodChannel('app.yanzhen.tianlai/recording');

Future<T> nativeStep<T>(String name, Future<T> operation) async {
  try {
    return await operation.timeout(const Duration(seconds: 30));
  } catch (error, stack) {
    debugPrint('NATIVE_AUDIO_STEP_FAILED: $name: $error\n$stack');
    rethrow;
  }
}

Future<void> waitForState(
  AndroidRecordingDevice device,
  String expected,
) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    final status = await nativeStep('status-$expected', device.status());
    if (status['state'] == expected) return;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  fail('录音未进入 $expected 状态，当前为 ${await device.status()}');
}

Future<({AndroidRecordingDevice device, String id, String directory})>
    startRecording() async {
  final support = await getApplicationSupportDirectory();
  final id = const Uuid().v4();
  final directory = '${support.path}/recordings/$id';
  final device = AndroidRecordingDevice();
  expect(await nativeStep('permission-check', device.permission()), isTrue);
  final started = await nativeStep(
    'recording-start',
    device.command('start', id, directory),
  );
  expect(started['id'], id);
  expect(started['state'], 'recording');
  return (device: device, id: id, directory: directory);
}

Future<List<File>> wavFiles(String directory) async =>
    (await Directory(directory).list().toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('.wav'))
        .toList();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android 小米 8 长录音分片与收尾', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('长录音可靠性验收'))),
    );
    final capture = await startRecording();
    await Future<void>.delayed(const Duration(seconds: 62));
    final beforeStop = await nativeStep('long-recording-status', capture.device.status());
    expect(beforeStop['state'], 'recording');
    final stopped = await nativeStep(
      'long-recording-stop',
      capture.device.command('stop', capture.id, capture.directory),
    );
    expect(stopped['state'], 'ready');
    final files = await wavFiles(capture.directory);
    expect(files.length, greaterThanOrEqualTo(2));
    for (final file in files) {
      expect(await file.length(), greaterThan(44));
    }
    debugPrint(
      'NATIVE_AUDIO_LONG_CONFIRMED: segments=${files.length} '
      'durationMs=${stopped['durationMs']} state=${stopped['state']}',
    );
  });

  testWidgets('Android 小米 8 音频焦点中断', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('音频焦点中断验收'))),
    );
    final capture = await startRecording();
    final requested = await nativeStep(
      'test-audio-focus-loss',
      _recordingChannel.invokeMethod<bool>('testAudioFocusLoss'),
    );
    expect(requested, isTrue);
    await waitForState(capture.device, 'interrupted');
    final files = await wavFiles(capture.directory);
    expect(files, isNotEmpty);
    await nativeStep(
      'test-audio-focus-release',
      _recordingChannel.invokeMethod<bool>('testAudioFocusRelease'),
    );
    debugPrint(
      'NATIVE_AUDIO_FOCUS_CONFIRMED: state=interrupted '
      'files=${files.length} message=${(await capture.device.status())['message']}',
    );
  });

  testWidgets('Android 小米 8 锁屏后台录音窗口', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('锁屏后台录音验收'))),
    );
    final capture = await startRecording();
    debugPrint('NATIVE_AUDIO_LOCK_SCREEN_WINDOW_OPEN: 15s');
    await Future<void>.delayed(const Duration(seconds: 15));
    final duringLock = await nativeStep('lock-screen-status', capture.device.status());
    expect(duringLock['state'], anyOf('recording', 'interrupted'));
    final stopped = await nativeStep(
      'lock-screen-stop',
      capture.device.command('stop', capture.id, capture.directory),
    );
    expect(stopped['state'], anyOf('ready', 'interrupted'));
    debugPrint(
      'NATIVE_AUDIO_LOCK_SCREEN_CONFIRMED: state=${stopped['state']} '
      'durationMs=${stopped['durationMs']}',
    );
  });
}
