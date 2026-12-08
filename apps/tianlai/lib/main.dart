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
import 'records/growth_fragment_editor.dart';
import 'records/record_repository.dart';
import 'records/records_screen.dart';
import 'recording/recording_controller.dart';
import 'recording/recording_screen.dart';
import 'share/share_inbox.dart';
import 'sync/cloud_sync.dart';
import 'ui/app_theme.dart';
import 'ui/mini_player.dart';
import 'ui/acoustic_icon.dart';
import 'media/audio_stop_recovery.dart';

const _blueHourNavSurface = Color(0xeaf1f3ff);
const _blueHourNavInk = Color(0xff131b2e);
const _blueHourNavMuted = Color(0xff45464f);
const _blueHourNavLine = Color(0xffc6c5d0);
const _blueHourNavPrimary = Color(0xff1e2a5a);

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
    await repository.agent.recoverInterruptedMessages();
    await repository.agent.recoverInterruptedTasks();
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
    this.initializePlayback = initializeMusicPlayback,
  });
  final RecordRepository repository;
  final Directory storageDirectory;
  final Future<void> Function() initializePlayback;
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
    _musicStartup = widget.initializePlayback();
    // Initialization can fail before the music route first subscribes.
    _musicStartup.ignore();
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

  SongSnapshot _snapshot(SongReference song, {Duration? position}) =>
      SongSnapshot(
        id: song.id,
        title: song.title,
        artist: song.artist,
        positionMs: position?.inMilliseconds,
      );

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
    final host = context;
    final session = _musicSession;
    final captured = _snapshot(
      song,
      position: session != null && session.current?.reference.id == song.id
          ? session.playback.position
          : null,
    );
    final voice = await showModalBottomSheet<bool>(
      context: host,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('写文字'),
              onTap: () => Navigator.pop(sheet, false),
            ),
            ListTile(
              leading: const Icon(Icons.mic_none),
              title: const Text('录原音'),
              onTap: () => Navigator.pop(sheet, true),
            ),
          ],
        ),
      ),
    );
    if (voice == null) return;
    if (!host.mounted) return;
    final editor = voice ? openRecording : openGrowthFragmentEditor;
    final result = await editor(host, widget.repository, song: captured);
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

  /// 音乐是跨内容页面的独立动作。没有正在播放的歌曲时进入音乐首页，
  /// 播放中直接打开完整播放器，避免把播放器状态伪装成第五个栏目。
  void _openMusic() {
    if (_musicSession?.playback.playing == true) {
      _openPlayer();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => Scaffold(body: _musicHome())),
    );
  }

  Widget _musicHome() => StatefulBuilder(
    builder: (context, updateRoute) => FutureBuilder<void>(
      future: _musicStartup,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('音乐')),
            body: LoadFailure(
              error: snapshot.error!,
              onRetry: () {
                final startup = widget.initializePlayback();
                updateRoute(() {
                  _musicStartup = startup;
                });
              },
            ),
          );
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
  );

  @override
  Widget build(BuildContext context) {
    final pages = [
      CompanionScreen(repository: widget.repository),
      RecordsScreen(repository: widget.repository),
      AlbumScreen(repository: widget.repository),
      LifeScreen(repository: widget.repository),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final body = IndexedStack(index: _selected, children: pages);
        if (constraints.maxWidth >= 700) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  leading: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _MusicAction(
                      session: _musicSession,
                      onOpen: _openMusic,
                    ),
                  ),
                  selectedIndex: _selected,
                  onDestinationSelected: (value) =>
                      setState(() => _selected = value),
                  labelType: NavigationRailLabelType.all,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.auto_awesome_outlined),
                      selectedIcon: Icon(Icons.auto_awesome),
                      label: Text('01 陪伴'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.notes_outlined),
                      selectedIcon: Icon(Icons.notes),
                      label: Text('02 记录'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.photo_library_outlined),
                      selectedIcon: Icon(Icons.photo_library),
                      label: Text('03 相册'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.insights_outlined),
                      selectedIcon: Icon(Icons.insights),
                      label: Text('04 生活'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          );
        }
        return Scaffold(
          body: body,
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              color: _blueHourNavSurface,
              border: Border(
                top: BorderSide(color: _blueHourNavLine.withValues(alpha: .72)),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_musicSession != null)
                  MiniPlayerBar(session: _musicSession!, onOpen: _openPlayer),
                _ContentsBar(
                  musicAction: _MusicAction(
                    session: _musicSession,
                    onOpen: _openMusic,
                  ),
                  selected: _selected,
                  onSelected: (value) => setState(() => _selected = value),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MusicAction extends StatelessWidget {
  const _MusicAction({required this.session, required this.onOpen});
  final MusicSession? session;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session]),
    builder: (context, _) {
      final title = session?.playback.playing == true
          ? session?.current?.reference.title
          : null;
      return FloatingActionButton(
        heroTag: 'music-action',
        shape: const CircleBorder(),
        backgroundColor: _blueHourNavPrimary,
        foregroundColor: _blueHourNavSurface,
        tooltip: title == null ? '音乐' : '正在播放：$title',
        onPressed: onOpen,
        child: Semantics(
          label: title == null ? '打开音乐' : '正在播放 $title',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AcousticIcon(
                AcousticGlyph.music,
                color: _blueHourNavSurface,
              ),
              if (title != null)
                const SizedBox(
                  width: 18,
                  height: 2,
                  child: ColoredBox(color: _blueHourNavSurface),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _ContentsBar extends StatelessWidget {
  const _ContentsBar({
    required this.selected,
    required this.onSelected,
    required this.musicAction,
  });

  final Widget musicAction;

  final int selected;
  final ValueChanged<int> onSelected;

  static const _items = ['陪伴', '记录', '相册', '生活'];

  @override
  Widget build(BuildContext context) {
    final selectedInk = _blueHourNavInk;
    final selectedMuted = _blueHourNavMuted;
    final selectedAccent = _blueHourNavPrimary;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Row(
          children: [
            for (var index = 0; index < _items.length; index++) ...[
              if (index == 2)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: musicAction,
                ),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: index == selected,
                  label: _items[index],
                  child: InkWell(
                    onTap: () => onSelected(index),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 58),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '0${index + 1}',
                              style: text.labelSmall?.copyWith(
                                fontSize: 9.5,
                                letterSpacing: 1.2,
                                color: index == selected
                                    ? selectedInk
                                    : selectedMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _items[index],
                              textAlign: TextAlign.center,
                              style: text.labelLarge?.copyWith(
                                fontSize: 11.5,
                                letterSpacing: .8,
                                fontWeight: index == selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: index == selected
                                    ? selectedInk
                                    : selectedMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            AnimatedContainer(
                              duration: tianlaiMotionDuration(context),
                              height: 2,
                              width: index == selected ? 24 : 0,
                              color: index == selected
                                  ? selectedAccent
                                  : Colors.transparent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
