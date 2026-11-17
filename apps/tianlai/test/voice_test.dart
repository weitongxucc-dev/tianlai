import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/media/attachment_device.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/voice/voice_screen.dart';
import 'package:tianlai/voice/voice_service.dart';
import 'package:tianlai/voice/voice_store.dart';

Uint8List wavBytes({int samples = 160, int sampleRate = 16000}) {
  final header = ByteData(44);
  void ascii(int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      header.setUint8(offset + index, value.codeUnitAt(index));
    }
  }

  final data = samples * 2;
  ascii(0, 'RIFF');
  header.setUint32(4, 36 + data, Endian.little);
  ascii(8, 'WAVEfmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, data, Endian.little);
  return Uint8List.fromList([
    ...header.buffer.asUint8List(),
    ...List<int>.filled(data, 7),
  ]);
}

void main() {
  sqfliteFfiInit();
  // flutter_test 默认拦截所有 HTTP 请求并返回 400；本文件的请求都发往
  // 本机临时服务器，需要恢复真实网络。
  setUpAll(() => HttpOverrides.global = null);
  late Directory temporary;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-voice-');
  });
  tearDown(() async {
    if (await temporary.exists()) await temporary.delete(recursive: true);
  });

  test('schema version 12 creates voice tables without touching entries', () async {
    final repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repository.close);
    expect(RecordRepository.schemaVersion, 12);
    final tables = await repository.database.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final names = tables.map((row) => row['name']).toSet();
    expect(names, containsAll(['voice_profiles', 'voice_settings']));
    expect(await repository.voices.cloned(), isEmpty);
  });

  test('voice store keeps default selection and removes local audio', () async {
    final repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repository.close);
    final now = DateTime(2026, 11, 17);
    await repository.voices.save(
      VoiceProfile(
        id: 'tl1',
        name: '小桐',
        kind: 'cloned',
        provider: 'MiniMax',
        providerVoiceId: 'tl1',
        model: 'speech-02-hd',
        status: 'ready',
        createdAt: now,
        updatedAt: now,
      ),
    );
    expect((await repository.voices.cloned()).single.name, '小桐');
    await repository.voices.setDefaultSelection('tl1');
    expect(await repository.voices.defaultSelection(), 'tl1');
    final file = await repository.voices.audioFile('tl1', 'mp3');
    await file.writeAsBytes([1, 2, 3]);
    await repository.voices.remove('tl1');
    expect(await repository.voices.cloned(), isEmpty);
    expect(await repository.voices.defaultSelection(), isNull);
    expect(await file.exists(), isFalse);
  });

  test('hex and base64 audio payloads both decode', () {
    expect(decodeAudioPayload('00ff10'), [0, 255, 16]);
    expect(decodeAudioPayload(base64Encode([9, 8, 7])), [9, 8, 7]);
  });

  test('mergeWavSegments joins PCM and rewrites sizes', () async {
    final first = File(path.join(temporary.path, 'a.wav'));
    final second = File(path.join(temporary.path, 'b.wav'));
    await first.writeAsBytes(wavBytes(samples: 4));
    await second.writeAsBytes(wavBytes(samples: 6));
    final target = File(path.join(temporary.path, 'out.wav'));
    await mergeWavSegments([first.path, second.path], target);
    final bytes = await target.readAsBytes();
    expect(bytes.length, 44 + 20);
    final header = ByteData.sublistView(bytes.sublist(0, 44));
    expect(header.getUint32(40, Endian.little), 20);
    expect(header.getUint32(4, Endian.little), 36 + 20);
    expect(bytes.sublist(44), List<int>.filled(20, 7));
  });

  test('clone key falls back to the main key and prefers its own', () {
    const fallback = AiProviderConfig(minimaxApiKey: 'main');
    expect(fallback.minimaxCloneConfigured, isFalse);
    expect(fallback.effectiveCloneApiKey, 'main');
    expect(fallback.effectiveTtsApiKey(clonedVoice: true), 'main');
    const separate = AiProviderConfig(
      minimaxApiKey: 'main',
      minimaxCloneApiKey: 'clone',
    );
    expect(separate.minimaxCloneConfigured, isTrue);
    expect(separate.effectiveCloneApiKey, 'clone');
    // 克隆音色在建立它的 key 上合成；标准音色仍用主 key。
    expect(separate.effectiveTtsApiKey(clonedVoice: true), 'clone');
    expect(separate.effectiveTtsApiKey(), 'main');
  });

  test('clone upload and request use the clone key', () async {
    final headers = <String, String>{};
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      headers[request.uri.path] =
          request.headers.value(HttpHeaders.authorizationHeader) ?? '';
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/files/upload')) {
        request.response.write(
          jsonEncode({
            'file': {'file_id': 7},
            'base_resp': {'status_code': 0, 'status_msg': 'success'},
          }),
        );
      } else {
        request.response.write(
          jsonEncode({
            'voice_id': 'tl1',
            'base_resp': {'status_code': 0, 'status_msg': 'success'},
          }),
        );
      }
      await request.response.close();
    });
    final source = File(path.join(temporary.path, 'clone.wav'));
    await source.writeAsBytes(wavBytes());
    final service = VoiceService(
      apiKey: 'main-key',
      cloneApiKey: 'clone-key',
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
    );
    expect(
      await service.cloneVoice(sourcePath: source.path, voiceId: 'tl1'),
      'tl1',
    );
    expect(headers['/v1/files/upload'], 'Bearer clone-key');
    expect(headers['/v1/voice_clone'], 'Bearer clone-key');
  });

  test('imported audio result maps path, duration and name', () async {
    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickAudio');
      return {
        'path': '/data/user/0/app.yanzhen.tianlai/files/voice/imports/a.m4a',
        'durationMs': 53100,
        'displayName': 'xiaotong.m4a',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final imported = await AttachmentDevice.importVoiceAudio();
    expect(imported!.durationMs, 53100);
    expect(imported.displayName, 'xiaotong.m4a');
    expect(imported.path, endsWith('a.m4a'));
  });

  test('plan failures are explained per action and in user terms', () {
    final clone = describeVoiceCode(
      2061,
      'not support model, voice_clone',
      cloning: true,
    );
    expect(clone, contains('语音克隆'));
    expect(clone, contains('按量付费'));
    final synthesis = describeVoiceCode(2061, 'not support model, speech-02-hd');
    expect(synthesis, contains('语音合成模型'));
    expect(describeVoiceCode(1004, null), contains('鉴权'));
  });

  test('synthesize retries the other key only on insufficient balance', () async {
    final calls = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      final auth =
          request.headers.value(HttpHeaders.authorizationHeader) ?? '';
      calls.add(auth);
      request.response.headers.contentType = ContentType.json;
      if (auth == 'Bearer clone') {
        request.response.write(
          jsonEncode({
            'base_resp': {
              'status_code': 1008,
              'status_msg': 'insufficient balance',
            },
          }),
        );
      } else if (auth == 'Bearer rejected') {
        request.response.write(
          jsonEncode({
            'base_resp': {'status_code': 1004, 'status_msg': 'not authorized'},
          }),
        );
      } else {
        request.response.write(
          jsonEncode({
            'data': {'audio': '00ff'},
            'base_resp': {'status_code': 0, 'status_msg': 'success'},
          }),
        );
      }
      await request.response.close();
    });
    final service = VoiceService(
      apiKey: 'clone',
      fallbackSynthesisKey: 'main',
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
    );
    expect(
      await service.synthesize(text: '你好', voiceId: 'tl1'),
      [0, 255],
    );
    expect(calls, ['Bearer clone', 'Bearer main']);

    calls.clear();
    final rejected = VoiceService(
      apiKey: 'rejected',
      fallbackSynthesisKey: 'main',
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
    );
    await expectLater(
      rejected.synthesize(text: '你好', voiceId: 'tl1'),
      throwsA(
        isA<VoiceFailure>().having((error) => error.code, 'code', 1004),
      ),
    );
    expect(calls, ['Bearer rejected']);
  });

  test('synthesize posts MiniMax payload and decodes hex audio', () async {
    late String body;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      body = await utf8.decoder.bind(request).join();
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'data': {'audio': '0aff00'},
            'base_resp': {'status_code': 0, 'status_msg': 'success'},
          }),
        );
      await request.response.close();
    });
    final service = VoiceService(
      apiKey: 'test-key',
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      model: 'speech-02-hd',
    );
    final audio = await service.synthesize(
      text: '你好',
      voiceId: 'female-shaonv',
      speed: 0.9,
      pitch: 2,
      pronunciation: const {'今天': 'jin1 qian1'},
    );
    expect(audio, [10, 255, 0]);
    final payload = jsonDecode(body) as Map<String, dynamic>;
    expect(payload['model'], 'speech-02-hd');
    expect(payload['text'], '你好');
    final voiceSetting = payload['voice_setting'] as Map;
    expect(voiceSetting['voice_id'], 'female-shaonv');
    expect(voiceSetting['speed'], 0.9);
    expect(voiceSetting['pitch'], 2);
    expect((payload['pronunciation_dict'] as Map)['tone'], [
      '今天/(jin1)(qian1)',
    ]);
  });

  test('pronunciation entries wrap syllables and keep explicit phones', () {
    expect(pronunciationEntries(const {'今天': 'jin1  qian1'}), [
      '今天/(jin1)(qian1)',
    ]);
    expect(pronunciationEntries(const {'live': '(lɪv)'}), ['live/(lɪv)']);
    expect(pronunciationEntries(const {'': 'jin1', '好': ' '}), isEmpty);
  });

  test('voice tuning and pronunciation persist per selection', () async {
    final repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repository.close);
    expect((await repository.voices.tuning('tl1')).adjusted, isFalse);
    await repository.voices.setTuning(
      'tl1',
      const VoiceTuning(speed: 0.9, pitch: 3),
    );
    final saved = await repository.voices.tuning('tl1');
    expect(saved.speed, 0.9);
    expect(saved.pitch, 3);
    expect((await repository.voices.tuning('tl2')).speed, 1);
    await repository.database.insert('voice_settings', {
      'key': 'tuning:tl1',
      'value': '{"speed": 5, "pitch": -20}',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    final clamped = await repository.voices.tuning('tl1');
    expect(clamped.speed, 1.2);
    expect(clamped.pitch, -6);
    expect(await repository.voices.pronunciation('tl1'), isEmpty);
    await repository.voices.setPronunciation('tl1', const {'今天': 'jin1 qian1'});
    expect(await repository.voices.pronunciation('tl1'), {
      '今天': 'jin1 qian1',
    });
    expect(await repository.voices.pronunciation('tl2'), isEmpty);
  });

  test('synthesize reports provider status code', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'base_resp': {
              'status_code': 1008,
              'status_msg': 'insufficient balance',
            },
          }),
        );
      await request.response.close();
    });
    final service = VoiceService(
      apiKey: 'test-key',
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
    );
    await expectLater(
      service.synthesize(text: '你好', voiceId: 'female-shaonv'),
      throwsA(
        isA<VoiceFailure>().having((error) => error.code, 'code', 1008),
      ),
    );
  });

  testWidgets('voice screen lists standard voices and stores default', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final opened = await tester.runAsync(
      () => RecordRepository.open(
        path.join(temporary.path, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      ),
    );
    final repository = opened!;
    addTearDown(repository.close);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(), home: VoiceScreen(repository: repository)),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(find.text('声音管理'), findsOneWidget);
    expect(find.text('少女'), findsOneWidget);
    expect(find.text('添加我的音色'), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('voice-default-standard:female-tianmei')),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(
      await tester.runAsync(() => repository.voices.defaultSelection()),
      'standard:female-tianmei',
    );
  });
}
