import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-growth-');
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });

  test('AI 整理建议先保存在草稿，确认后写入成长片段并支持关键词检索', () async {
    const song = SongSnapshot(id: 'song-1', title: '夜航星', artist: '女儿');
    const suggestion = GrowthFragmentSuggestion(
      title: '第一次自己唱完整首歌',
      summary: '她在睡前把熟悉的旋律完整唱完了。',
      keywords: ['唱歌', '睡前', '第一次'],
    );
    final draft = RecordDraft(
      id: 'growth-operation',
      scope: 'growth:song-1',
      kind: DraftKind.create,
      entryId: 'growth-entry',
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime(2026, 12, 4, 20),
      body: '今晚她跟着这首歌唱完了整段，自己还要求再来一次。',
      song: song,
      growthSuggestion: suggestion,
    );
    await repository.saveDraft(draft);
    final recovered = await repository.readDraft('growth:song-1');
    expect(recovered?.growthSuggestion?.keywords, suggestion.keywords);
    expect(recovered?.growthSuggestionConfirmed, isFalse);

    final confirmed = recovered!
        .withContent(
          title: suggestion.title,
          body: recovered.body,
          forXiaotong: true,
          allowAi: true,
          occurredAt: recovered.occurredAt,
        )
        .withGrowthSuggestion(suggestion, confirmed: true);
    final entry = await repository.save(confirmed);

    expect(entry.title, suggestion.title);
    expect(entry.song?.id, song.id);
    expect(entry.growthSummary, suggestion.summary);
    expect(entry.growthKeywords, suggestion.keywords);
    expect((await repository.list(search: '睡前')).single.id, entry.id);
    expect((await repository.list(songId: song.id)).single.id, entry.id);
    expect(await repository.readDraft('growth:song-1'), isNull);

    await repository.close();
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    final restored = await repository.get(entry.id);
    expect(restored.growthSummary, suggestion.summary);
    expect(restored.growthKeywords, suggestion.keywords);
  });

  test('旧歌曲快照维持原载荷，开头与未知位置可区分', () {
    final old = {'id': 'song', 'title': '回声', 'artist': ''};
    expect(SongSnapshot.fromJson(old).toJson(), old);
    final start = SongSnapshot.fromJson({...old, 'positionMs': 0});
    expect(start.label, '回声 · 00:00');
    expect(start.toJson()['positionMs'], 0);
  });

  test('未配置 AI 时保留原文并返回可见状态', () async {
    final coordinator = AiCoordinator(repository);
    await expectLater(
      coordinator.requestGrowthSuggestion(
        sourceText: '今天一起散步。',
        song: null,
        occurredAt: DateTime(2026, 12, 4),
      ),
      throwsA(isA<AiNotConfigured>()),
    );
  });

  test('结构化 Provider 能解析 OpenAI-compatible JSON 响应', () async {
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
                  'content': '''```json
{"title":"雨后的脚印","summary":"她在门口发现了雨后的脚印。","keywords":["雨后","发现"]}
```''',
                },
              },
            ],
          }),
        );
      await request.response.close();
    });
    try {
      final result =
          await DeepSeekGrowthService(
            apiKey: 'test-key',
            endpoint: 'http://${server.address.host}:${server.port}/chat',
          ).generate(
            sourceText: '她在门口发现了雨后的脚印。',
            song: null,
            occurredAt: DateTime(2026, 12, 4),
          );
      expect(result.title, '雨后的脚印');
      expect(result.keywords, ['雨后', '发现']);
    } finally {
      await server.close(force: true);
    }
  });

  test('Fake 成长片段服务返回结构化建议', () async {
    const suggestion = GrowthFragmentSuggestion(
      title: '雨后的脚印',
      summary: '她在门口发现了雨后的脚印。',
      keywords: ['雨后', '发现'],
    );
    final coordinator = AiCoordinator(
      repository,
      services: AiServices(
        transcription: const FakeTranscriptionService(''),
        polish: const FakePolishService(''),
        growth: const FakeGrowthService(suggestion),
      ),
    );
    final result = await coordinator.requestGrowthSuggestion(
      sourceText: '她在门口发现了雨后的脚印。',
      song: null,
      occurredAt: DateTime(2026, 12, 4),
    );
    expect(result.toJson(), suggestion.toJson());
  });
}
