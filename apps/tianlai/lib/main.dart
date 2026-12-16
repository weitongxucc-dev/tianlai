import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tianlai_music/tianlai_music.dart';

import 'agent/agent_workbench_screen.dart';
import 'agent/review_reminders.dart';
import 'agent/follow_ups.dart';
import 'agent/follow_up_screen.dart';
import 'share/shared_text.dart';
import 'companion/companion_screen.dart';
import 'companion/memory_screen.dart';
import 'life/life_screen.dart';
import 'records/deepsea_capture_sheet.dart';
import 'records/record.dart';
import 'records/song_moments.dart';
import 'records/record_detail.dart';
import 'records/record_editor.dart';
import 'records/growth_fragment_editor.dart';
import 'records/record_repository.dart';
import 'records/records_screen.dart';
import 'recording/recording_controller.dart';
import 'recording/recording_screen.dart';
import 'settings/my_screen.dart';
import 'share/share_inbox.dart';
import 'sync/cloud_sync.dart';
import 'ui/app_theme.dart';
import 'media/audio_stop_recovery.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TianlaiBootstrap());
}

class TianlaiBootstrap extends StatefulWidget {
  const TianlaiBootstrap({super.key, this.launchSync});

  @visibleForTesting
  final Future<void> Function(RecordRepository)? launchSync;
  @override
  State<TianlaiBootstrap> createState() => _TianlaiBootstrapState();
}

class _TianlaiBootstrapState extends State<TianlaiBootstrap> {
  final _routes = ReminderRoutes();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late Future<(RecordRepository, Directory)> _startup;
  @override
  void initState() {
    super.initState();
    _startup = _open();
  }

  Future<(RecordRepository, Directory)> _open() async {
    final directory = await getApplicationSupportDirectory();
    final repository = await RecordRepository.openLocal(directory);
    try {
      await repository.agent.recoverInterruptedMessages();
      await repository.agent.recoverInterruptedTasks();
      await repository.recordings.recover(activeId: await _activeRecordingId());
    } catch (_) {
      // A failed attempt never hands its open database to the home screen.
      await repository.close();
      rethrow;
    }
    // Start only once, after the scaffold for the open archive is available.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_syncOnLaunch(repository));
    });
    return (repository, repository.supportDirectory);
  }

  Future<void> _syncOnLaunch(RecordRepository repository) async {
    String? notice;
    try {
      final sync = widget.launchSync;
      if (sync != null) {
        await sync(repository);
      } else {
        final result = await CloudSync(repository).syncNow();
        if (result != null && (result.failed > 0 || result.conflicts > 0)) {
          notice = '有些记录还需要核对，请到「我的 → 账号与同步」查看。';
        }
      }
    } catch (_) {
      notice = '同步暂时中断，可以继续使用本机记录，稍后到「我的 → 账号与同步」核对。';
    }
    if (!mounted || notice == null) return;
    _messenger.currentState?.showSnackBar(SnackBar(content: Text(notice)));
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
    scaffoldMessengerKey: _messenger,
    navigatorObservers: [_routes],
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: ValueListenableBuilder<bool>(
        valueListenable: tianlaiReduceMotionOverride,
        child: AudioStopRecoveryNotice(child: child ?? const SizedBox()),
        builder: (context, reduced, content) {
          final system = MediaQuery.of(context);
          return MediaQuery(
            data: system.copyWith(
              disableAnimations: system.disableAnimations || reduced,
            ),
            child: content!,
          );
        },
      ),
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
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasError) {
          final failed = _startup;
          return Scaffold(
            appBar: AppBar(title: const Text('天籁之声')),
            body: LoadFailure(
              error: '请再试一次。如果仍打不开，请保留应用，避免丢失本机记录。',
              onRetry: () {
                if (!identical(_startup, failed)) return;
                setState(() {
                  _startup = _open();
                });
              },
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
        return TianlaiHome(
          repository: repository,
          storageDirectory: directory,
          routes: _routes,
        );
      },
    ),
  );
}

class ReminderRoutes extends NavigatorObserver {
  Route<dynamic>? top;
  String? get current => top?.settings.name;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    top = topRoute;
  }
}

class TianlaiHome extends StatefulWidget {
  const TianlaiHome({
    super.key,
    required this.repository,
    required this.storageDirectory,
    this.routes,
    this.initializePlayback = initializeMusicPlayback,
  });
  final RecordRepository repository;
  final Directory storageDirectory;
  final Future<void> Function() initializePlayback;
  final ReminderRoutes? routes;
  @override
  State<TianlaiHome> createState() => _TianlaiHomeState();
}

class _TianlaiHomeState extends State<TianlaiHome>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final _arrival = AnimationController(
    vsync: this,
    duration: TianlaiMotion.standard,
    value: 1,
  );
  double _direction = 1;
  int _selected = 0;
  final _shortcutOrigins = <int>[];

  void _select(int tab, {bool shortcut = false}) {
    if (tab == _selected) return;
    if (shortcut) {
      _shortcutOrigins.add(_selected);
    } else {
      _shortcutOrigins.clear();
    }
    _showTab(tab);
  }

  void _showTab(int tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    _direction = tab > _selected ? 1 : -1;
    if (tianlaiReduceMotionOf(context)) {
      _arrival.value = 1;
    } else {
      _arrival.forward(from: 0);
    }
    setState(() => _selected = tab);
  }

  late Future<void> _musicStartup;
  late final ShareInboxController _shareInbox;
  MusicSession? _musicSession;
  Timer? _reviewTimer;
  int _reviewEpoch = 0;
  String? _pendingReminder;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isAndroid) {
      ReviewReminders.channel.setMethodCallHandler((call) async {
        if (mounted &&
            call.method == 'opened' &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          _resumeReviews();
        }
      });
    }
    _resumeReviews();
    _musicStartup = Future<void>.sync(widget.initializePlayback);
    // Initialization can fail before the music route first subscribes.
    _musicStartup.ignore();
    _shareInbox = ShareInboxController(
      repository: widget.repository,
      source: const MethodChannelShareInboxSource(),
      onDraft: _showShareDraft,
      onFailure: _showShareFailure,
      onReviewText: _reviewShare,
    )..start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resumeReviews();
    } else if (state == AppLifecycleState.paused) {
      _reviewTimer?.cancel();
      final epoch = ++_reviewEpoch;
      if (Platform.isAndroid) unawaited(_armReviews(epoch));
    }
  }

  Future<void> _armReviews(int epoch) async {
    try {
      await ReviewReminders.arm(
        widget.repository.scheduler,
        isCurrent: () => mounted && epoch == _reviewEpoch,
      );
    } catch (_) {
      if (mounted && epoch == _reviewEpoch) {
        showFailure(context, '暂时无法更新提醒，请重新打开应用核对待办。');
      }
    }
  }

  void _resumeReviews() {
    _reviewTimer?.cancel();
    final epoch = ++_reviewEpoch;
    unawaited(_checkReviews(epoch, resume: true));
  }

  Future<void> _checkReviews(int epoch, {bool resume = false}) async {
    try {
      if (resume && Platform.isAndroid) {
        final target = await ReviewReminders.foreground();
        if (target == 'task' || target == 'review') _pendingReminder = target;
      }
      if (!mounted || epoch != _reviewEpoch) return;
      await widget.repository.scheduler.runDueSchedules();
      if (_pendingReminder != null && mounted && epoch == _reviewEpoch) {
        final task = _pendingReminder == 'task';
        final name = task
            ? FollowUpScreen.routeName
            : AgentWorkbenchScreen.routeName;
        _pendingReminder = null;
        if (widget.routes?.current != name) {
          unawaited(
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                settings: RouteSettings(name: name),
                builder: (_) => task
                    ? FollowUpScreen(
                        store: FollowUpStore(widget.repository.agent),
                        draft: '',
                      )
                    : AgentWorkbenchScreen(runtime: widget.repository.agent),
              ),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted && epoch == _reviewEpoch) {
        showFailure(context, '暂时无法查看到期事项，请稍后再试。');
      }
    }
    if (mounted && epoch == _reviewEpoch) {
      _reviewTimer = Timer(
        const Duration(minutes: 1),
        () => _checkReviews(epoch),
      );
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) ReviewReminders.channel.setMethodCallHandler(null);
    _reviewTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _arrival.dispose();
    _shareInbox.dispose();
    super.dispose();
  }

  Future<String?> _reviewShare(String text, String batchId) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    // The share inbox belongs to the shell, even when a detail page is on top.
    final origin = widget.routes?.top;
    final result = await Navigator.push<ShareSelection>(
      context,
      MaterialPageRoute(
        builder: (_) => SharedTextReview(
          text,
          onAppend: ShareDraftTargets.of(widget.repository).append,
        ),
      ),
    );
    if (!mounted || result == null) return null;
    switch (result.choice) {
      case ShareChoice.note:
        return result.text;
      case ShareChoice.task:
        if (origin != null && !origin.isCurrent) return null;
        final page = origin is ModalRoute ? origin.subtreeContext : null;
        await reviewSharedTask(
          page ?? context,
          FollowUpStore(widget.repository.agent),
          result.text,
          batchId: batchId,
        );
      case ShareChoice.chat:
        _select(0);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已追加到对话草稿，尚未发送')));
    }
    return null;
  }

  Future<void> _continueShare(RecordDraft received) async {
    // An action can remain visible while another route edits or discards the draft.
    final repository = widget.repository;
    try {
      final latest = await repository.readDraft(received.scope);
      if (!mounted || widget.repository != repository) return;
      if (latest == null ||
          latest.id != received.id ||
          latest.entryId != received.entryId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('这份草稿已不在草稿箱，请到全部手札记录中查看。')),
        );
        return;
      }
      await openRecordEditor(context, repository, recoveredDraft: latest);
    } catch (error) {
      if (mounted && widget.repository == repository) {
        showFailure(context, error);
      }
    }
  }

  /// 已确认的手札内容进入草稿后切到生活页。
  void _showShareDraft(RecordDraft draft) {
    if (!mounted) return;
    _select(1);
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
            onPressed: () => unawaited(_continueShare(draft)),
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

  Future<void> _onSongCapture(
    SongReference song,
    SongCaptureMode mode,
    Duration? position,
  ) async {
    final host = context;
    final session = _musicSession;
    final resolvedPosition =
        position ??
        (session != null && session.current?.reference.id == song.id
            ? session.playback.position
            : null);
    final captured = _snapshot(song, position: resolvedPosition);

    RecordEntry? result;
    if (mode == SongCaptureMode.text) {
      final outcome = await openDeepSeaSongCapture(
        host,
        widget.repository,
        song: captured,
        session: session,
      );
      if (outcome.entry != null) {
        result = outcome.entry;
      } else if (outcome.handoff == DeepSeaCaptureHandoff.voice &&
          host.mounted) {
        result = await openRecording(host, widget.repository, song: captured);
      } else if (outcome.handoff == DeepSeaCaptureHandoff.photo &&
          host.mounted) {
        result = await openGrowthFragmentEditor(
          host,
          widget.repository,
          song: captured,
        );
      }
    } else if (mode == SongCaptureMode.voice) {
      result = await openRecording(host, widget.repository, song: captured);
    } else {
      result = await openGrowthFragmentEditor(
        host,
        widget.repository,
        song: captured,
      );
    }
    if (result != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              RecordDetail(repository: widget.repository, entryId: result!.id),
        ),
      );
    }
  }

  Future<void> _fromSong(SongReference song) =>
      _onSongCapture(song, SongCaptureMode.text, null);

  void _showAll() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => RecordsScreen(repository: widget.repository),
    ),
  );

  Widget _moments(
    BuildContext context,
    MusicSession session,
    SongReference song,
    Duration duration,
  ) => SongMoments(
    repository: widget.repository,
    session: session,
    song: song,
    duration: duration,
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
              onCapture: _onSongCapture,
              momentsBuilder: _moments,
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
    if (ModalRoute.of(context)?.isCurrent == false) return;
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
          return Scaffold(
            appBar: AppBar(title: const Text('音乐')),
            body: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('正在打开音乐…'),
                ],
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          final failedStartup = _musicStartup;
          return Scaffold(
            appBar: AppBar(title: const Text('音乐')),
            body: LoadFailure(
              error: '音乐播放服务未能启动，请稍后重试。',
              onRetry: () {
                // A second tap can reach the previous button before the next frame.
                if (!identical(_musicStartup, failedStartup)) return;
                final startup = Future<void>.sync(widget.initializePlayback);
                startup.ignore();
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
          onCapture: _onSongCapture,
          momentsBuilder: _moments,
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
      CompanionScreen(
        repository: widget.repository,
        onMemory: () => _select(2, shortcut: true),
      ),
      LifeScreen(repository: widget.repository),
      MemoryScreen(repository: widget.repository),
      MyScreen(
        repository: widget.repository,
        onDraft: (excerpt) {
          if (excerpt.isNotEmpty &&
              !ShareDraftTargets.of(widget.repository).appendExcerpt(excerpt)) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('对话暂时无法接收摘录，请稍后重试。')));
            return;
          }
          _select(0, shortcut: true);
          if (excerpt.isNotEmpty) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('已追加到对话草稿，尚未发送')));
          }
        },
      ),
    ];
    final tokens = context.tianlai;
    return PopScope(
      canPop: _shortcutOrigins.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _shortcutOrigins.isNotEmpty) {
          _showTab(_shortcutOrigins.removeLast());
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final body = AnimatedBuilder(
            animation: _arrival,
            builder: (context, child) {
              final phase = tianlaiReduceMotionOf(context)
                  ? 1.0
                  : TianlaiMotion.curve.transform(_arrival.value);
              return Transform.translate(
                key: const Key('section-arrival'),
                offset: Offset(_direction * 16 * (1 - phase), 0),
                child: child,
              );
            },
            child: IndexedStack(
              index: _selected,
              children: [
                for (final (index, page) in pages.indexed)
                  TickerMode(
                    enabled: index == _selected,
                    child: ExcludeFocus(
                      excluding: index != _selected,
                      child: page,
                    ),
                  ),
              ],
            ),
          );
          // Keep the same page subtree when rotating or resizing a split screen.
          final wide = constraints.maxWidth >= 700;
          return Scaffold(
            body: Row(
              children: [
                if (wide) ...[
                  NavigationRail(
                    leading: Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: TianlaiMusicAction(
                        session: _musicSession,
                        onOpen: _openMusic,
                      ),
                    ),
                    selectedIndex: _selected,
                    onDestinationSelected: _select,
                    labelType: NavigationRailLabelType.all,
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.auto_awesome_outlined),
                        selectedIcon: Icon(Icons.auto_awesome),
                        label: Text('陪伴'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.schedule_outlined),
                        selectedIcon: Icon(Icons.schedule),
                        label: Text('生活'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.psychology_outlined),
                        selectedIcon: Icon(Icons.psychology),
                        label: Text('记忆'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.tune_outlined),
                        selectedIcon: Icon(Icons.tune),
                        label: Text('我的'),
                      ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                ],
                Expanded(child: body),
              ],
            ),
            bottomNavigationBar: wide
                ? null
                : AnimatedContainer(
                    duration: tianlaiMotionDuration(context),
                    decoration: BoxDecoration(
                      color: tokens.surfaceRaised,
                      border: Border(top: BorderSide(color: tokens.line)),
                    ),
                    child: _ContentsBar(
                      arrival: _arrival,
                      musicAction: TianlaiMusicAction(
                        session: _musicSession,
                        onOpen: _openMusic,
                      ),
                      selected: _selected,
                      onSelected: _select,
                    ),
                  ),
          );
        },
      ),
    );
  }
}

class TianlaiMusicAction extends StatelessWidget {
  const TianlaiMusicAction({
    super.key,
    required this.session,
    required this.onOpen,
  });
  final MusicSession? session;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session]),
    builder: (context, _) {
      final playback = session?.playback;
      final playing = playback?.playing == true;
      final title = playing ? session?.current?.reference.title : null;
      final durationMs = playback?.duration?.inMilliseconds ?? 0;
      final positionMs = playback?.position.inMilliseconds ?? 0;
      final progress = durationMs > 0
          ? (positionMs / durationMs).clamp(0.0, 1.0)
          : 0.0;

      return Semantics(
        button: true,
        label: title == null ? '打开音乐' : '正在播放 $title',
        child: Tooltip(
          message: title == null ? '音乐' : '正在播放：$title',
          child: TianlaiSpatialTap(
            onTap: onOpen,
            haptic: true,
            borderRadius: TianlaiRadii.pill,
            child: SizedBox(
              width: 56,
              height: 56,
              child: CustomPaint(
                painter: _MusicRingPainter(
                  progress: progress,
                  active: playing || progress > 0,
                ),
                child: Center(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xff2794e8), Color(0xff1b6bc2)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x331b6bc2),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.music_note_rounded,
                        size: 26,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _MusicRingPainter extends CustomPainter {
  const _MusicRingPainter({required this.progress, required this.active});

  final double progress;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 1.5;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0x332794e8);
    canvas.drawCircle(center, radius, trackPaint);

    if (!active) return;
    final sweep = (progress > 0 ? progress : 0.15) * math.pi * 2;
    final progressPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xff22a6c7);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(_MusicRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.active != active;
}

class _ContentsBar extends StatelessWidget {
  const _ContentsBar({
    required this.arrival,
    required this.selected,
    required this.onSelected,
    required this.musicAction,
  });

  final Animation<double> arrival;
  final Widget musicAction;
  final int selected;
  final ValueChanged<int> onSelected;

  static const _items = [
    (label: '陪伴', icon: Icons.forum_outlined, active: Icons.forum_rounded),
    (
      label: '生活',
      icon: Icons.calendar_today_outlined,
      active: Icons.calendar_today_rounded,
    ),
    (
      label: '记忆',
      icon: Icons.bookmark_border_rounded,
      active: Icons.bookmark_rounded,
    ),
    (
      label: '我的',
      icon: Icons.person_outline_rounded,
      active: Icons.person_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
                    child: InkWell(
                      borderRadius: TianlaiRadii.control,
                      onTap: () => onSelected(index),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 52,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              index == selected
                                  ? _items[index].active
                                  : _items[index].icon,
                              size: 24,
                              color: index == selected
                                  ? tokens.accentText
                                  : tokens.muted,
                            ),
                            SizedBox(
                              height: 7,
                              width: 28,
                              child: index == selected
                                  ? AnimatedBuilder(
                                      animation: arrival,
                                      builder: (context, _) => CustomPaint(
                                        key: ValueKey('nav-wave-$index'),
                                        painter: _SelectionWave(
                                          tokens.accentText,
                                          tianlaiReduceMotionOf(context)
                                              ? 1
                                              : arrival.value,
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                            Text(
                              _items[index].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: text.labelSmall?.copyWith(
                                fontSize: 12,
                                fontWeight: index == selected
                                    ? TianlaiType.emphasis
                                    : TianlaiType.body,
                                color: index == selected
                                    ? tokens.accentText
                                    : tokens.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A single pulse resolves into a short underline. No idle ticker.
class _SelectionWave extends CustomPainter {
  const _SelectionWave(this.color, this.phase);
  final Color color;
  final double phase;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i <= 32; i++) {
      final x = i / 32;
      final y =
          size.height / 2 +
          math.sin(math.pi * phase) *
              math.sin(x * math.pi) *
              math.sin(4 * math.pi * (x - phase * .25)) *
              2.6;
      if (i == 0) {
        path.moveTo(4, y);
      } else {
        path.lineTo(4 + (size.width - 8) * x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SelectionWave old) =>
      old.phase != phase || old.color != color;
}
