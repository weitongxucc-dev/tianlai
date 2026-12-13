import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/media/original_audio_device.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.yanzhen.tianlai/original_audio');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('片段与偏移传给原生层，错段回执不能开始播放', () async {
    var confirmed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      if (call.method == 'load') {
        expect(args['index'], 1);
        expect(args['positionMs'], 1750);
      }
      return {
        'id': args['id'],
        'state': call.method == 'dispose' ? 'closed' : 'ready',
        'playing': false,
        'index': confirmed ? 1 : 0,
        'positionMs': 1750,
      };
    });
    final device = AndroidOriginalAudioDevice();
    Future<void> cue() => device.load(['a', 'b'], index: 1, positionMs: 1750);
    await expectLater(cue(), throwsStateError);
    confirmed = true;
    await cue();
    await device.dispose();
  });

  test('暂停失败后再次确认仍调用原生，并拒绝仍在播放的暂停回执', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pause') calls++;
      if (calls == 1) throw PlatformException(code: 'pause_failed');
      return {
        'id': (call.arguments as Map)['id'],
        'state': call.method == 'dispose' ? 'closed' : 'paused',
        'playing': calls == 2,
      };
    });
    final device = AndroidOriginalAudioDevice();
    await expectLater(device.pause(), throwsA(isA<PlatformException>()));
    await expectLater(device.pause(), throwsStateError);
    await device.pause();
    expect(calls, 3);
    await device.dispose();
  });

  test('非终态、错误 owner 和仍播放的释放回执都不能确认释放', () async {
    var response = 'playing';
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'id': response == 'wrong-owner'
            ? 'other'
            : (call.arguments as Map)['id'],
        'state': response == 'playing' ? 'closed' : response,
        'playing': response == 'playing',
      },
    );
    final device = AndroidOriginalAudioDevice();
    await expectLater(device.dispose(), throwsStateError);
    response = 'loading';
    await expectLater(device.dispose(), throwsStateError);
    response = 'wrong-owner';
    await expectLater(device.dispose(), throwsFormatException);
    response = 'closed';
    await device.dispose();
  });
}
