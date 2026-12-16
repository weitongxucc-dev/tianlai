import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tianlai_music/tianlai_music.dart';
import 'package:uuid/uuid.dart';

import '../media/recording_store.dart';
import '../media/audio_stop_recovery.dart';
import '../records/record.dart';

abstract interface class RecordingDevice {
  Future<bool> permission({bool request = false});
  Future<Map<String, dynamic>> status();
  Future<Map<String, dynamic>> command(
    String action,
    String id,
    String directory,
  );
}

class AndroidRecordingDevice implements RecordingDevice {
  static const channel = MethodChannel('app.yanzhen.tianlai/recording');
  @override
  Future<bool> permission({bool request = false}) async =>
      await channel.invokeMethod<bool>(
        request ? 'requestPermission' : 'permission',
      ) ??
      false;
  @override
  Future<Map<String, dynamic>> status() async => Map<String, dynamic>.from(
    await channel.invokeMapMethod<String, dynamic>('status') ?? {},
  );
  @override
  Future<Map<String, dynamic>> command(
    String action,
    String id,
    String directory,
  ) async => Map<String, dynamic>.from(
    await channel.invokeMapMethod<String, dynamic>(action, {
          'id': id,
          'directory': directory,
        }) ??
        {},
  );
}

class RecordingController extends ChangeNotifier {
  RecordingController({
    required this.store,
    this.parent,
    this.song,
    this.albumPhotoId,
    RecordingDevice? device,
    Future<MusicRecordingPause> Function()? pauseMusic,
  }) : device = device ?? AndroidRecordingDevice(),
       pauseMusic = pauseMusic ?? pauseMusicForRecording;

  final RecordingStore store;
  final RecordEntry? parent;
  final SongSnapshot? song;
  final String? albumPhotoId;
  final RecordingDevice device;
  final Future<MusicRecordingPause> Function() pauseMusic;
  MusicRecordingPause? _music;
  RecordingDraft? draft;
  String state = 'idle';
  String? message;
  int durationMs = 0;
  double level = 0;
  bool permissionGranted = false;
  bool busy = false;
  bool _polling = false;
  int _commandVersion = 0;
  bool _disposed = false;
  Timer? _timer;
  bool _captureStopped = true;
  bool _resumeAfterStop = true;
  bool _stopUnconfirmed = false;

  // Earlier versions stored platform messages in drafts. Never display these verbatim.
  static String? draftNotice(RecordingDraft draft) {
    if (draft.segments.isEmpty &&
        ['failed', 'interrupted'].contains(draft.status)) {
      return '暂时没找到可以回听的原音，请先保留草稿。';
    }
    if (draft.status == 'interrupted') return '录音曾中断，请回听确认内容是否完整。';
    if (draft.message != null) return '请回听确认原音是否完整。';
    return null;
  }

  bool get active =>
      _stopUnconfirmed ||
      ['starting', 'recording', 'paused', 'stopping'].contains(state);
  bool get stopUnconfirmed => _stopUnconfirmed;
  bool get hasOriginal => draft?.segments.isNotEmpty ?? false;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize({RecordingDraft? recovered}) async {
    permissionGranted = await device.permission();
    if (recovered != null) {
      draft = recovered;
      final native = await device.status();
      if (native['id'] == recovered.id &&
          [
            'starting',
            'recording',
            'paused',
            'stopping',
          ].contains(native['state'])) {
        _apply(native);
        _watch();
      } else {
        draft = await store.reconcile(recovered.id, processEnded: true);
        state = draft!.status;
        message = draftNotice(draft!);
        durationMs = draft!.durationMs;
      }
    }
    _changed();
  }

  Future<void> requestPermission() async {
    permissionGranted = await device.permission(request: true);
    message = permissionGranted ? null : '未获得麦克风权限。可在系统设置中允许；音乐没有暂停。';
    _changed();
  }

  Future<void> start() async {
    if (busy || state != 'idle') return;
    busy = true;
    _changed();
    try {
      if (AudioStopRecovery.pending.value != null) {
        throw const RecordConflict('请先确认停止当前音频，再开始录音。');
      }
      if (!await device.permission()) {
        throw const RecordConflict('请先允许麦克风，再按住开始。');
      }
      final native = await device.status();
      if ([
        'starting',
        'recording',
        'paused',
        'stopping',
      ].contains(native['state'])) {
        throw const RecordConflict('已有录音正在进行，请从本机原音草稿返回。');
      }
      _music = await pauseMusic();
      if (_disposed) throw const RecordConflict('录音页面已关闭，未启动麦克风。');
      final captured = _music!.song;
      // A recording opened for a specific song stays there even if the queue changes.
      final SongSnapshot? snapshot;
      if (parent != null) {
        snapshot = parent!.song;
      } else if (captured != null &&
          (song == null || captured.id == song!.id)) {
        snapshot = SongSnapshot(
          id: captured.id,
          title: captured.title,
          artist: captured.artist,
          positionMs: _music!.position?.inMilliseconds ?? song?.positionMs,
        );
      } else {
        snapshot = song;
      }
      final id = const Uuid().v4();
      final record = RecordDraft(
        id: 'audio-$id',
        scope: 'audio:$id',
        kind: parent == null ? DraftKind.create : DraftKind.append,
        entryId: const Uuid().v4(),
        targetId: parent?.id,
        baseRevision: null,
        occurredAt: DateTime.now(),
        song: snapshot,
        forXiaotong: parent?.forXiaotong ?? true,
        allowAi: parent?.allowAi ?? true,
        recordingIds: [id],
        albumPhotoId: albumPhotoId ?? parent?.albumPhotoId,
      );
      await store.create(id, record);
      draft = await store.get(id);
      if (_disposed) throw const RecordConflict('录音页面已关闭，未启动麦克风。');
      state = 'starting';
      _changed();
      _captureStopped = false;
      _apply(await device.command('start', id, store.sessionPath(id)));
      if (_disposed) {
        _retainUntilStopped('录音页面已关闭，尚未确认麦克风停止。');
      } else {
        _watch();
      }
    } catch (error) {
      message = '没能开始录音，请检查麦克风权限后重试。';
      var resume = true;
      if (error is PlatformException &&
          ['permission', 'background', 'start_rejected'].contains(error.code)) {
        _captureStopped = true;
      }
      try {
        if (draft != null) {
          if (!_captureStopped) {
            final native = await device.status();
            if (native['id'] == draft!.id &&
                ['ready', 'interrupted', 'failed'].contains(native['state'])) {
              _apply(native);
            } else {
              resume = false;
              _apply(
                await device.command(
                  'interrupt',
                  draft!.id,
                  store.sessionPath(draft!.id),
                ),
              );
            }
            if (!_captureStopped) throw const RecordConflict('暂时无法确认麦克风已停止。');
          }
          await store.setStatus(draft!.id, 'failed', message);
          draft = await store.reconcile(draft!.id, processEnded: true);
          state = draft!.segments.isEmpty ? 'failed' : 'interrupted';
        }
      } catch (_) {
        resume = false;
        if (!_captureStopped) {
          _retainUntilStopped('启动时出了问题，麦克风可能仍在采集。请先确认停止，音乐会保持暂停。');
        } else {
          state = 'interrupted';
          message = '录音未能正常开始，请打开原音草稿检查已录到的部分。';
        }
      } finally {
        if (_captureStopped) await _release(resume: resume && _resumeAfterStop);
      }
      rethrow;
    } finally {
      busy = false;
      _changed();
    }
  }

  void _apply(Map<String, dynamic> value) {
    if (draft != null && value['id'] != draft!.id) {
      throw const RecordConflict('当前录音已变化，请重新打开原音草稿。');
    }
    final next = value['state'];
    if (![
      'starting',
      'recording',
      'paused',
      'stopping',
      'ready',
      'interrupted',
      'failed',
    ].contains(next)) {
      throw const RecordConflict('暂时无法确认录音状态，请检查麦克风。');
    }
    _captureStopped = ['ready', 'interrupted', 'failed'].contains(next);
    durationMs = (value['durationMs'] as num?)?.toInt() ?? durationMs;
    level = (value['level'] as num?)?.toDouble() ?? 0;
    if (next == 'stopping') {
      _retainUntilStopped('正在停止录音，麦克风可能仍在采集。音乐会保持暂停。');
      return;
    }
    if (_stopUnconfirmed && !_captureStopped) return;
    _stopUnconfirmed = false;
    state = next as String;
    message = switch (state) {
      'failed' => '录音未完成，请查看原音草稿。',
      'interrupted' => '录音已中断，请查看原音草稿。',
      _ => null,
    };
  }

  void _retainUntilStopped(String reason) {
    _stopUnconfirmed = true;
    _resumeAfterStop = false;
    state = 'stopping';
    message = reason;
    AudioStopRecovery.block(this, reason, leave);
    if (!_disposed) _watch();
  }

  void _watch() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 350), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_polling || busy || _disposed || !active) return;
    _polling = true;
    final version = _commandVersion;
    try {
      final snapshot = await device.status();
      // 查询期间可能已暂停或结束录音，旧状态不能覆盖操作回执。
      if (_disposed || version != _commandVersion) return;
      _apply(snapshot);
      if (!active) await _finish(resume: state == 'ready');
    } catch (_) {
      if (_disposed || version != _commandVersion) return;
      message = '暂时无法确认麦克风是否已停止，请结束录音并检查原音草稿。';
    } finally {
      _polling = false;
      _changed();
    }
  }

  Future<void> change(String action) async {
    if (busy || draft == null || !active) return;
    if (_stopUnconfirmed && !['stop', 'interrupt'].contains(action)) {
      throw const RecordConflict('请先确认结束录音，音乐仍保持暂停。');
    }
    _commandVersion++;
    busy = true;
    _changed();
    try {
      _apply(
        await device.command(action, draft!.id, store.sessionPath(draft!.id)),
      );
      if (['stop', 'interrupt'].contains(action) && !_captureStopped) {
        throw const RecordConflict('暂时无法确认麦克风已停止。');
      }
      if (!active) await _finish(resume: action == 'stop' && state == 'ready');
    } catch (_) {
      if (['stop', 'interrupt'].contains(action) && !_captureStopped) {
        _retainUntilStopped('麦克风可能仍在采集，请再次确认停止。音乐会保持暂停。');
      }
      rethrow;
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> _finish({required bool resume}) async {
    if (!_captureStopped) throw const RecordConflict('尚未确认麦克风停止。');
    _timer?.cancel();
    var persisted = false;
    try {
      await store.setStatus(draft!.id, state, message);
      draft = await store.reconcile(draft!.id);
      state = draft!.status;
      message = draftNotice(draft!);
      durationMs = draft!.durationMs;
      level = 0;
      persisted = true;
    } finally {
      await _release(resume: resume && _resumeAfterStop && persisted);
    }
  }

  Future<void> _release({required bool resume}) async {
    if (!_captureStopped) throw const RecordConflict('尚未确认麦克风停止，不能解除音乐占用。');
    final lease = _music;
    await lease?.release(resumeIfUnchanged: resume);
    _music = null;
    AudioStopRecovery.clear(this);
  }

  Future<void> leave() async {
    if (busy) throw const RecordConflict('录音操作尚未确认，请稍后确认停止。');
    _resumeAfterStop = false;
    if (active) await change('interrupt');
    await _release(resume: false);
  }

  @override
  void dispose() {
    _disposed = true;
    _resumeAfterStop = false;
    _timer?.cancel();
    if (_music != null && !_captureStopped) {
      _retainUntilStopped('录音页面已关闭，麦克风尚未确认停止，音乐保持暂停。');
    }
    super.dispose();
  }
}
