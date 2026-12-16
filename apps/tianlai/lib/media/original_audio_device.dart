import 'dart:async';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

class OriginalAudioStatus {
  const OriginalAudioStatus({
    required this.state,
    required this.playing,
    this.index = 0,
    this.positionMs = 0,
    this.message,
  });
  final String state;
  final bool playing;
  final int index;
  final int positionMs;
  final String? message;
}

abstract interface class OriginalAudioDevice {
  Stream<OriginalAudioStatus> get states;
  Future<void> load(List<String> paths, {int? index, int positionMs = 0});
  Future<void> play();
  Future<void> pause();
  Future<void> dispose();
}

class AndroidOriginalAudioDevice implements OriginalAudioDevice {
  static const _channel = MethodChannel('app.yanzhen.tianlai/original_audio');
  final String _id = const Uuid().v4();
  final _states = StreamController<OriginalAudioStatus>.broadcast();
  Timer? _timer;
  bool _polling = false;
  bool _closed = false;
  int _commandVersion = 0;

  @override
  Stream<OriginalAudioStatus> get states => _states.stream;

  Future<OriginalAudioStatus> _command(
    String action, [
    List<String>? paths,
    int? index,
    int positionMs = 0,
  ]) async {
    if (action != 'status') _commandVersion++;
    final result = await _channel.invokeMapMethod<String, dynamic>(action, {
      'id': _id,
      'paths': ?paths,
      'index': ?index,
      if (index != null) 'positionMs': positionMs,
    });
    if (result == null ||
        result['id'] != _id ||
        result['state'] is! String ||
        result['playing'] is! bool) {
      throw const FormatException('原音服务确认无效');
    }
    final status = OriginalAudioStatus(
      state: result['state'] as String,
      playing: result['playing'] as bool,
      index: (result['index'] as num?)?.toInt() ?? 0,
      positionMs: (result['positionMs'] as num?)?.toInt() ?? 0,
      message: result['message'] as String?,
    );
    if (!_closed && action != 'status') _states.add(status);
    return status;
  }

  @override
  Future<void> load(
    List<String> paths, {
    int? index,
    int positionMs = 0,
  }) async {
    final status = await _command('load', paths, index, positionMs);
    if (index != null && status.index != index) throw StateError('原音片段定位失败');
    if (status.playing || !['ready', 'paused'].contains(status.state)) {
      throw StateError('原音服务尚未确认准备完成');
    }
    _timer ??= Timer.periodic(
      const Duration(milliseconds: 350),
      (_) => _poll(),
    );
  }

  Future<void> _poll() async {
    if (_closed || _polling) return;
    _polling = true;
    final version = _commandVersion;
    try {
      final status = await _command('status');
      // 同一个播放器可以反复暂停和重播，旧查询不能打断新一轮回听。
      if (!_closed && version == _commandVersion) _states.add(status);
    } catch (error, stack) {
      if (!_closed && version == _commandVersion) {
        _states.addError(error, stack);
      }
    } finally {
      _polling = false;
    }
  }

  @override
  Future<void> play() async {
    final status = await _command('play');
    if (status.state != 'playing' || !status.playing) {
      throw StateError('原音服务尚未确认开始播放');
    }
  }

  @override
  Future<void> pause() async {
    final status = await _command('pause');
    if (status.playing ||
        !['paused', 'closed', 'absent', 'completed'].contains(status.state)) {
      throw StateError('原音服务尚未确认暂停');
    }
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    final status = await _command('dispose');
    if (status.playing || !['closed', 'absent'].contains(status.state)) {
      throw StateError('原音服务尚未确认释放');
    }
    _closed = true;
    _timer?.cancel();
    await _states.close();
  }
}
