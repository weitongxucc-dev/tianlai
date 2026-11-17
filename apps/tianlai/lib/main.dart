import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai_music/tianlai_music.dart';

import 'album/album_screen.dart';
import 'companion/companion_screen.dart';
import 'life/life_screen.dart';
import 'records/record.dart';
import 'records/record_detail.dart';
import 'records/record_editor.dart';
import 'records/record_repository.dart';
import 'records/records_screen.dart';
import 'recording/recording_controller.dart';
import 'share/share_inbox.dart';
import 'sync/cloud_sync.dart';
import 'ui/app_theme.dart';
import 'ui/mini_player.dart';
import 'media/audio_stop_recovery.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TianlaiBootstrap());
}

class TianlaiBootstrap extends StatefulWidget {
  const TianlaiBootstrap({super.key});
  @override
  State<TianlaiBootstrap> createState() => _TianlaiBootstrapState();
}

class _TianlaiBootstrapState extends State<TianlaiBootstrap> {
  late Future<(RecordRepository, Directory)> _startup;
  @override
  void initState() {
    super.initState();
    _startup = _open();
  }

  Future<(RecordRepository, Directory)> _open() async {
    final directory = await getApplicationSupportDirectory();
    final repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
    );
    await repository.recordings.recover(activeId: await _activeRecordingId());
    // Best-effort cloud sync on launch. It needs a signed-in session and a
    // configured project; offline or not signed in simply keeps everything
    // local, and failures never block opening the app.
    unawaited(
      CloudSync(
        repository,
      ).syncNow().then<void>((_) {}).catchError((Object _) {}),
    );
    return (repository, directory);
  }

  /// 原生录音状态；启动时通道偶发还没注册（小米 8 首启真机复现
  /// `MissingPluginException`），短暂重试后按「没有进行中的录音」继续。
  /// 恢复流程会把上次未收尾的草稿标为中断，不影响打开应用。
  Future<String?> _activeRecordingId() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final native = await AndroidRecordingDevice().status();
        return ['starting', 'recording', 'paused'].contains(native['state'])
            ? native['id'] as String?
            : null;
      } on MissingPluginException {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: AudioStopRecoveryNotice(child: child ?? const SizedBox()),
    ),
    title: '天籁之声',
    debugShowCheckedModeBanner: false,
    // 浅色外壳是产品主视觉；播放器路由单独使用暗色主题。
    theme: buildTheme(),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: FutureBuilder<(RecordRepository, Directory)>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('天籁之声')),
            body: LoadFailure(
              error: snapshot.error!,
              onRetry: () => setState(() {
                _startup = _open();
              }),
            ),
          );
        }
        if (!snapshot.hasData) {
          return Scaffold(
            body: Center(
              child: TianlaiSurface(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '正在打开你的声音空间',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final (repository, directory) = snapshot.data!;
        return TianlaiHome(repository: repository, storageDirectory: directory);
      },
    ),
  );
}

class TianlaiHome extends StatefulWidget {
  const TianlaiHome({
    super.key,
    required this.repository,
    required this.storageDirectory,
  });
  final RecordRepository repository;
  final Directory storageDirectory;
  @override
  State<TianlaiHome> createState() => _TianlaiHomeState();
}

class _TianlaiHomeState extends State<TianlaiHome> {
  int _selected = 0;
  late Future<void> _musicStartup;
  late final ShareInboxController _shareInbox;
  MusicSession? _musicSession;

  @override
  void initState() {
    super.initState();
    _musicStartup = initializeMusicPlayback();
    _shareInbox = ShareInboxController(
      repository: widget.repository,
      source: const MethodChannelShareInboxSource(),
      onDraft: _showShareDraft,
      onFailure: _showShareFailure,
    )..start();
  }

  @override
  void dispose() {
    _shareInbox.dispose();
    super.dispose();
  }

  /// 系统分享只进入本机草稿；这里切到记录页并给出一个可继续编辑的入口。
  void _showShareDraft(RecordDraft draft) {
    if (!mounted) return;
    setState(() => _selected = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: const Text('已存为草稿'),
          duration: const Duration(seconds: 8),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          action: SnackBarAction(
            label: '继续编辑',
            onPressed: () => unawaited(
              openRecordEditor(
                context,
                widget.repository,
                recoveredDraft: draft,
              ),
            ),
          ),
        ),
      );
    });
  }

  void _showShareFailure(String message) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 8),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        ),
      );
    });
  }

  SongSnapshot _snapshot(SongReference song) =>
      SongSnapshot(id: song.id, title: song.title, artist: song.artist);

  /// 「我的音乐」里「留下过记录的歌」：按歌聚合主记录条数与最近一次时间。
  Future<List<SongRecordLink>> _loadRecordLinks() async {
    final counts = <String, ({int count, DateTime? lastAt})>{};
    for (final entry in await widget.repository.list()) {
      final song = entry.song;
      if (song == null) continue;
      final previous = counts[song.id];
      final lastAt = previous?.lastAt;
      final createdAt = entry.createdAt;
      counts[song.id] = (
        count: (previous?.count ?? 0) + 1,
        lastAt: lastAt == null || createdAt.isAfter(lastAt)
            ? createdAt
            : lastAt,
      );
    }
    return [
      for (final item in counts.entries)
        SongRecordLink(
          songId: item.key,
          noteCount: item.value.count,
          lastAt: item.value.lastAt,
        ),
    ];
  }

  Future<void> _fromSong(SongReference song) async {
    final captured = _snapshot(song);
    final result = await openRecordEditor(
      context,
      widget.repository,
      song: captured,
    );
    if (result != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              RecordDetail(repository: widget.repository, entryId: result.id),
        ),
      );
    }
  }

  void _showAll() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => RecordsScreen(repository: widget.repository),
    ),
  );

  /// 全局迷你播放条与各处入口共用同一条播放器路由。
  void _openPlayer() {
    final session = _musicSession;
    if (session == null) return;
    Navigator.of(context).push(
      musicPlayerRoute(
        context,
        (_) => Theme(
          data: buildTheme(brightness: Brightness.dark),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            ),
            child: MusicPlayerScreen(
              session: session,
              onCreateRecord: _fromSong,
              recordsBuilder: (context, song) => RecordsScreen(
                repository: widget.repository,
                song: _snapshot(song),
                onShowAll: _showAll,
                embedded: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      FutureBuilder<void>(
        future: _musicStartup,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Scaffold(
              appBar: AppBar(title: const Text('音乐')),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('音乐暂时无法启动，请重新打开应用后重试。记录仍可使用。'),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => setState(() => _selected = 1),
                        child: const Text('打开记录'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return MusicScreen(
            storageDirectory: widget.storageDirectory,
            onCreateRecord: _fromSong,
            loadRecordLinks: _loadRecordLinks,
            onSessionReady: (session) {
              if (!mounted || identical(_musicSession, session)) return;
              setState(() => _musicSession = session);
            },
            showPlayerBar: false,
            playerTheme: buildTheme(brightness: Brightness.dark),
            recordsBuilder: (context, song) => Theme(
              data: Theme.of(context),
              child: RecordsScreen(
                repository: widget.repository,
                song: _snapshot(song),
                onShowAll: _showAll,
                embedded: true,
              ),
            ),
          );
        },
      ),
      RecordsScreen(repository: widget.repository),
      LifeScreen(repository: widget.repository),
      AlbumScreen(repository: widget.repository),
      CompanionScreen(repository: widget.repository),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final body = IndexedStack(index: _selected, children: pages);
        if (constraints.maxWidth >= 700) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _selected,
                  onDestinationSelected: (value) =>
                      setState(() => _selected = value),
                  labelType: NavigationRailLabelType.all,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.music_note_outlined),
                      label: Text('音乐'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.notes_outlined),
                      label: Text('记录'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.insights_outlined),
                      label: Text('生活'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.photo_library_outlined),
                      label: Text('相册'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.auto_awesome_outlined),
                      label: Text('陪伴'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          );
        }
        final session = _musicSession;
        return Scaffold(
          body: body,
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              color: context.tianlai.surfaceRaised,
              border: Border(
                top: BorderSide(
                  color: context.tianlai.line.withValues(alpha: .5),
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (session != null && session.current != null)
                  MiniPlayerBar(session: session, onOpen: _openPlayer),
                NavigationBar(
                  selectedIndex: _selected,
                  onDestinationSelected: (value) =>
                      setState(() => _selected = value),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.music_note_outlined),
                      selectedIcon: Icon(Icons.music_note),
                      label: '音乐',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.notes_outlined),
                      selectedIcon: Icon(Icons.notes),
                      label: '记录',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.insights_outlined),
                      selectedIcon: Icon(Icons.insights),
                      label: '生活',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.photo_library_outlined),
                      selectedIcon: Icon(Icons.photo_library),
                      label: '相册',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.auto_awesome_outlined),
                      selectedIcon: Icon(Icons.auto_awesome),
                      label: '陪伴',
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
