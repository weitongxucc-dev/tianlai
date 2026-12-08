import 'song.dart';

abstract interface class MusicRecordingPause {
  SongReference? get song;
  Duration? get position;
  Future<void> release({bool resumeIfUnchanged = true});
}
