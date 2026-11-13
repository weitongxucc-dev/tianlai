import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/media/audio_stop_recovery.dart';

void main() {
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
