import 'song.dart';

abstract interface class MusicRecordingPause {
  SongReference? get song;
  Future<void> release({bool resumeIfUnchanged = true});
}
