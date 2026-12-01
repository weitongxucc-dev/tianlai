import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

Future<void> writeWav(File file) async {
  final header = ByteData(44);
  void ascii(int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      header.setUint8(offset + index, value.codeUnitAt(index));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 68, Endian.little);
  ascii(8, 'WAVEfmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 16000, Endian.little);
  header.setUint32(28, 32000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, 32, Endian.little);
  await file.writeAsBytes([
    ...header.buffer.asUint8List(),
    ...List<int>.filled(32, 0),
  ]);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-ai-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test('AI permission denial never creates a request', () async {
    await repository.save(
      RecordDraft(
        id: 'ai-denied-operation',
        scope: 'ai-denied',
        kind: DraftKind.create,
        entryId: 'ai-denied-entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: '私密记录',
        allowAi: false,
      ),
    );
    await expectLater(
      AiCoordinator(
        repository,
        services: AiServices(
          transcription: const FakeTranscriptionService('不应返回'),
          polish: const FakePolishService('不应返回'),
        ),
      ).requestTranscription('ai-denied-entry'),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repository.ai.get('ai-denied-entry'), isNull);
  });

  test(
    'fake transcription preserves original, accepts correction and confirms polish once',
    () async {
      final draft = RecordDraft(
        id: 'ai-operation',
        scope: 'ai-entry',
        kind: DraftKind.create,
        entryId: 'ai-entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: '原始正文',
        recordingIds: ['ai-recording'],
      );
      await repository.recordings.create('ai-recording', draft);
      await writeWav(
        File(
          path.join(
            repository.recordings.sessionPath('ai-recording'),
            'segment-000000.wav',
          ),
        ),
      );
      await repository.recordings.setStatus('ai-recording', 'ready');
      await repository.recordings.reconcile('ai-recording');
      await repository.save(draft);
      final coordinator = AiCoordinator(
        repository,
        services: AiServices(
          transcription: const FakeTranscriptionService('机器原文'),
          polish: const FakePolishService('确认后的润色'),
        ),
      );
      final first = await coordinator.requestTranscription('ai-entry');
      expect(first!.originalText, '机器原文');
      await coordinator.requestTranscription('ai-entry');
      expect((await repository.database.query('ai_jobs')).length, 1);
      await coordinator.saveCorrection('ai-entry', '用户修正原文');
      final pending = await coordinator.requestPolish('ai-entry');
      expect(pending!.pendingPolish, '确认后的润色');
      expect(pending.confirmedPolish, isNull);
      final revised = await coordinator.saveCorrection('ai-entry', '更新修正');
      expect(revised!.pendingPolish, isNull);
      await expectLater(
        coordinator.confirmPolish('ai-entry'),
        throwsA(isA<RecordConflict>()),
      );
      await expectLater(
        repository.ai.saveText(
          'ai-entry',
          pending: '较旧的响应',
          expectedSource: '用户修正原文',
        ),
        throwsA(isA<RecordConflict>()),
      );
      await coordinator.requestPolish('ai-entry');
      final confirmed = await coordinator.confirmPolish('ai-entry');
      expect(confirmed!.confirmedPolish, '确认后的润色');
      expect(confirmed.pendingPolish, isNull);
      expect(confirmed.originalText, '机器原文');
    },
  );

  test(
    'unconfigured provider stores visible state without a model request',
    () async {
      final draft = RecordDraft(
        id: 'ai-unconfigured-operation',
        scope: 'ai-unconfigured',
        kind: DraftKind.create,
        entryId: 'ai-unconfigured-entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: '有原音但没有凭据',
        recordingIds: ['ai-unconfigured-recording'],
      );
      await repository.recordings.create('ai-unconfigured-recording', draft);
      await writeWav(
        File(
          path.join(
            repository.recordings.sessionPath('ai-unconfigured-recording'),
            'segment-000000.wav',
          ),
        ),
      );
      await repository.recordings.setStatus(
        'ai-unconfigured-recording',
        'ready',
      );
      await repository.recordings.reconcile('ai-unconfigured-recording');
      await repository.save(draft);
      final state = await AiCoordinator(
        repository,
      ).requestTranscription('ai-unconfigured-entry');
      expect(state!.jobs.single.status, 'not_configured');
      expect(state.originalText, isNull);
    },
  );

  test('baseUrl 按 OpenAI 兼容协议派生端点，显式覆盖优先', () {
    const config = AiProviderConfig(
      minimaxBaseUrl: 'https://api.example.com/v1/',
      deepseekBaseUrl: 'https://api.other.com/v1',
    );
    expect(
      config.minimaxPolishUrl,
      'https://api.example.com/v1/chat/completions',
    );
    expect(
      config.minimaxTranscriptionUrl,
      'https://api.example.com/v1/speech_to_text',
    );
    expect(
      config.deepseekPolishUrl,
      'https://api.other.com/v1/chat/completions',
    );
    const overridden = AiProviderConfig(
      minimaxEndpoint: 'http://127.0.0.1:9/custom-transcribe',
    );
    expect(
      overridden.minimaxTranscriptionUrl,
      'http://127.0.0.1:9/custom-transcribe',
    );
  });

  test('剥离推理模型的 think 标签，只保留正文', () {
    expect(cleanModelText('<think>先想</think>\n\n润色后的正文'), '润色后的正文');
    expect(cleanModelText('正文\n<THINK>多段</THINK>尾部'), '正文\n尾部');
    // 未闭合说明响应被截断，不能把半截当成正文。
    expect(cleanModelText('<think>没写完的思考'), '');
    expect(cleanModelText('  普通文本  '), '普通文本');
  });

  test('模型只返回思考过程时视为失败而不是空润色', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': '<think>想了很久</think>',
                },
              },
            ],
          }),
        );
      await request.response.close();
    });
    try {
      final service = DeepSeekPolishService(
        apiKey: 'test-key',
        endpoint: 'http://${server.address.host}:${server.port}/chat',
      );
      await expectLater(
        service.polish(entryId: 'entry', sourceText: '原话'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('思考过程'),
          ),
        ),
      );
    } finally {
      await server.close(force: true);
    }
  });

  test('转写结果为空时不保存空原文', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'text': '', 'duration': 1.0}));
      await request.response.close();
    });
    try {
      final audio = File(path.join(temporary.path, 'silent.wav'));
      await writeWav(audio);
      final service = MiniMaxTranscriptionService(
        apiKey: 'test-key',
        endpoint: 'http://${server.address.host}:${server.port}/transcribe',
      );
      await expectLater(
        service.transcribe(entryId: 'entry', audioPaths: [audio.path]),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('没有识别到语音'),
          ),
        ),
      );
    } finally {
      await server.close(force: true);
    }
  });

  test('HTTP adapters send their configured model names', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <String>[];
    server.listen((request) async {
      final bytes = await request.fold<List<int>>(
        <int>[],
        (all, chunk) => all..addAll(chunk),
      );
      requests.add(String.fromCharCodes(bytes));
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'text': '收到'}));
      await request.response.close();
    });
    try {
      final audio = File(path.join(temporary.path, 'model.wav'));
      await writeWav(audio);
      final transcribe = MiniMaxTranscriptionService(
        apiKey: 'test-key',
        endpoint: 'http://${server.address.host}:${server.port}/transcribe',
        modelName: 'custom-transcription',
      );
      expect(
        await transcribe.transcribe(
          entryId: 'model-entry',
          audioPaths: [audio.path],
        ),
        '收到',
      );
      expect(requests.single, contains('custom-transcription'));
    } finally {
      await server.close(force: true);
    }
  });

  test(
    'configured primary errors remain visible when fallback is unavailable',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response
          ..statusCode = 401
          ..headers.contentType = ContentType.json
          ..write('{"error":"invalid api key"}');
        await request.response.close();
      });
      try {
        final audio = File(path.join(temporary.path, 'invalid-key.wav'));
        await writeWav(audio);
        final services = AiServices.fromConfig(
          AiProviderConfig(
            minimaxApiKey: 'configured',
            minimaxEndpoint:
                'http://${server.address.host}:${server.port}/transcribe',
          ),
        );
        await expectLater(
          services.transcription.transcribe(
            entryId: 'invalid-key-entry',
            audioPaths: [audio.path],
          ),
          throwsA(
            isA<HttpException>().having(
              (error) => error.message,
              'message',
              contains('401'),
            ),
          ),
        );
      } finally {
        await server.close(force: true);
      }
    },
  );
}
