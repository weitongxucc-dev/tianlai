library;

export 'src/music_screen.dart' show MusicScreen, SongRecordLink;
export 'src/music_session.dart' show MusicSession, withMusicArchiveAccess;
export 'src/music_widgets.dart' show MusicCover, showMusicQueue;
export 'src/player_screen.dart'
    show
        MusicPlayerScreen,
        SongMomentsBuilder,
        musicPlayerRoute,
        LyricsPane,
        SongCaptureMode,
        SongCaptureCallback;
export 'src/playback.dart' show initializeMusicPlayback, pauseMusicForRecording;
export 'src/recording_pause.dart' show MusicRecordingPause;
export 'src/song.dart' show SongReference;

export 'src/music_library.dart' show LibrarySnapshot;
