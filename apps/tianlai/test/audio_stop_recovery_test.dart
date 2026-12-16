import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/media/audio_stop_recovery.dart';

void main() {
  testWidgets('停止失败后隐藏设备错误并保留再次确认入口', (tester) async {
    final owner = Object();
    addTearDown(() => AudioStopRecovery.clear(owner));
    var attempts = 0;
    AudioStopRecovery.block(owner, '正在确认麦克风停止', () async {
      if (++attempts == 1) throw StateError('/private/audio.wav');
      AudioStopRecovery.clear(owner);
    });
    await tester.pumpWidget(
      const MaterialApp(home: AudioStopRecoveryNotice(child: Scaffold())),
    );
    final stop = find.text('确认停止音频');
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.textContaining('音乐会保持暂停'), findsOneWidget);
    expect(find.textContaining('/private'), findsNothing);
    expect(AudioStopRecovery.pending.value!.owner, same(owner));
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(stop, findsNothing);
    expect(AudioStopRecovery.pending.value, isNull);
  });

  test('另一页面报告停止失败，不能覆盖仍占用音乐的恢复 owner', () async {
    final recordingOwner = Object();
    final playbackOwner = Object();
    var confirmed = 0;
    AudioStopRecovery.block(recordingOwner, '麦克风停止未确认', () async {
      confirmed++;
      AudioStopRecovery.clear(recordingOwner);
    });
    AudioStopRecovery.block(playbackOwner, '回听释放未确认', () async {
      confirmed++;
      AudioStopRecovery.clear(playbackOwner);
    });
    expect(AudioStopRecovery.pending.value!.owner, same(recordingOwner));
    await AudioStopRecovery.pending.value!.confirmStop();
    expect(AudioStopRecovery.pending.value!.owner, same(playbackOwner));
    await AudioStopRecovery.pending.value!.confirmStop();
    expect(confirmed, 2);
    expect(AudioStopRecovery.pending.value, isNull);
  });
}
