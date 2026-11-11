import 'package:audio_session/audio_session.dart';

abstract interface class MusicAudioFocus {
  Stream<AudioInterruptionEvent> get interruptions;
  Stream<void> get becomingNoisy;
  Future<bool> activate();
  Future<bool> deactivate();
}

class SessionMusicAudioFocus implements MusicAudioFocus {
  SessionMusicAudioFocus(this.session);

  final AudioSession session;

  static Future<MusicAudioFocus> create() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    return SessionMusicAudioFocus(session);
  }

  @override
  Stream<AudioInterruptionEvent> get interruptions =>
      session.interruptionEventStream;

  @override
  Stream<void> get becomingNoisy => session.becomingNoisyEventStream;

  @override
  Future<bool> activate() async {
    await session.configure(const AudioSessionConfiguration.music());
    return session.setActive(true);
  }

  @override
  Future<bool> deactivate() => session.setActive(false);
}
