import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/audio_stop_recovery.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/voice/voice_screen.dart';
import 'package:tianlai/voice/voice_service.dart';

import 'recording_draft_review_test.dart' show waitFor;

class _SampleVoiceService extends VoiceService {
  _SampleVoiceService({this.failure}) : super(apiKey: null, baseUrl: '');

  final VoiceFailure? failure;

  @override
  bool get configured => true;

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String voiceId,
    double speed = 1,
    int pitch = 0,
    Map<String, String> pronunciation = const {},
  }) async {
    if (failure case final VoiceFailure failure) throw failure;
    return Uint8List.fromList([1, 2, 3]);
  }
}

void main() {
  sqfliteFfiInit();
  late Directory root;
  late RecordRepository repository;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('playback-notice64-');
    repository = await RecordRepository.open(
      '${root.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await root.delete(recursive: true);
  });

  Future<void> preview(WidgetTester tester, VoiceService service) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AudioStopRecoveryNotice(child: child!),
        home: VoiceScreen(repository: repository, service: service),
      ),
    );
    final button = find.byKey(
      const Key('voice-preview-standard:female-shaonv'),
    );
    await waitFor(tester, button);
    await tester.tap(button);
    final submit = find.widgetWithText(FilledButton, '试听');
    await waitFor(tester, submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
  }

  testWidgets('试听合成失败仅显示经确认的业务提示', (tester) async {
    await preview(
      tester,
      _SampleVoiceService(
        failure: const VoiceFailure(
          'status_code 1008 /fake/private.mp3',
          code: 1008,
        ),
      ),
    );
    await waitFor(tester, find.text('MiniMax 账户余额不足。补充余额后可以再试。'));
    expect(find.textContaining('status_code'), findsNothing);
    expect(find.textContaining('private.mp3'), findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('试听合成声音'), findsWidgets);
  });

  testWidgets('试听设备报错且未确认停止时保留恢复入口', (tester) async {
    const channel = MethodChannel('app.yanzhen.tianlai/original_audio');
    final messenger = tester.binding.defaultBinaryMessenger;
    var failed = false;
    var canStop = false;
    var stopAttempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      if (call.method == 'dispose') {
        stopAttempts++;
        if (!canStop) {
          throw PlatformException(
            code: 'MOCK_STOP',
            message: '/fake/private.mp3',
          );
        }
      }
      return {
        'id': args['id'],
        'state': switch (call.method) {
          'load' => 'ready',
          'play' => 'playing',
          'status' => failed ? 'error' : 'playing',
          _ => 'closed',
        },
        'playing': call.method == 'play' || call.method == 'status',
        if (failed) 'message': 'MOCK_STATUS /fake/private.mp3 (11/3)',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await preview(tester, _SampleVoiceService());
    await waitFor(tester, find.byTooltip('停止试听'));
    failed = true;
    await tester.pump(const Duration(milliseconds: 400));
    final retry = find.text('确认停止音频');
    await waitFor(tester, retry);
    expect(find.textContaining('试听可能还在播放'), findsWidgets);
    expect(find.textContaining('MOCK_STATUS'), findsNothing);
    await tester.tap(retry);
    await tester.pump();
    expect(stopAttempts, 2);
    expect(find.textContaining('MOCK_STOP'), findsNothing);
    expect(find.textContaining('private.mp3'), findsNothing);
    canStop = true;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(stopAttempts, 3);
    expect(retry, findsNothing);
    expect(find.byTooltip('试听合成声音'), findsWidgets);
    expect(AudioStopRecovery.pending.value, isNull);
  });
}
