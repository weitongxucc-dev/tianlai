import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/playback.dart';
import 'package:tianlai_music/src/song.dart';

class FakePlayback extends ChangeNotifier implements PlaybackPort {
  final List<PlaybackTrack> tracks = [];
  bool rejectAppend = false;
  Future<void> Function(LocalSong)? verify;
  @override
  Listenable get changes => this;
  @override
  int index = -1;
  @override
  Duration position = Duration.zero;
  @override
  Duration? get duration => index >= 0 ? tracks[index].song.duration : null;
  @override
  bool playing = false;
  @override
  bool loading = false;
  @override
  bool repeat = false;
  @override
  String? error;

  @override
  Future<void> load(
    List<PlaybackTrack> tracks,
    int index,
    Duration position,
    bool repeat,
    Future<void> Function(LocalSong) verify,
  ) async {
    this.tracks.clear();
    this.tracks.addAll(tracks);
    this.index = index;
    this.position = position;
    this.repeat = repeat;
    this.verify = verify;
    playing = false;
    notifyListeners();
  }

  @override
  Future<void> append(List<PlaybackTrack> tracks) async {
    if (rejectAppend) throw PlatformException(code: 'test_append_failure');
    this.tracks.addAll(tracks);
    if (index < 0 && this.tracks.isNotEmpty) index = 0;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    try {
      await verify!(tracks[index].song);
      error = null;
      playing = true;
    } on MusicFailure catch (failure) {
      error = failure.message;
      playing = false;
    }
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    this.position = position;
    notifyListeners();
  }

  @override
  Future<void> select(int index) async {
    this.index = index;
    position = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> setRepeat(bool repeat) async {
    this.repeat = repeat;
    notifyListeners();
  }
}
