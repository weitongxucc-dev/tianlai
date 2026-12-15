import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

// TL-030: a temporary loopback relay holds the service key on the host.
// Only the disposable relay token may be included in the uitest APK.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const token = String.fromEnvironment('TL030_RELAY_TOKEN');
  const port = int.fromEnvironment('TL030_RELAY_PORT');

  testWidgets('DeepSeek 真机流式切换与同名记录权限隔离', (_) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    expect(token, startsWith('tl030-'));
    expect(port, inInclusiveRange(1024, 65535));
    final dir = await (await getTemporaryDirectory()).createTemp('tl030-');
    addTearDown(() => dir.delete(recursive: true));
    final repository = await RecordRepository.open(
      p.join(dir.path, 'isolated.sqlite'),
    );
    addTearDown(repository.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    final deepseek = DeepSeekAgentProvider(
      apiKey: token,
      baseUrl: 'http://127.0.0.1:$port/v1',
      model: defaultDeepseekPolishModel,
      maxRetries: 0,
    );
    final fallback = FallbackAgentProvider(
      approveFallback: (_) async => true,
      primary: MiniMaxAgentProvider(
        apiKey: 'fixture',
        endpointOverride: 'http://127.0.0.1:${server.port}/v1/chat/completions',
        maxRetries: 0,
      ),
      secondary: deepseek,
    );
    final agent = repository.agent;
    final thread = await agent.generalThread();
    final greeting = await agent.send(thread.id, '请只用中文打个招呼，不要调用工具。');
    var chars = 0;
    final replyId = await agent.answer(
      greeting,
      overrideProvider: fallback,
      stream: true,
      onDelta: (text) => chars += text.length,
    );
    final audit = (await agent.audits(messageId: greeting)).first;
    expect(audit.status, 'succeeded', reason: audit.failureReason);
    expect(audit.provider, 'DeepSeek');
    expect(audit.fallbackReason, contains('503'));
    expect(chars, greaterThan(0));
    final messages = await agent.messages(thread.id);
    expect(messages, hasLength(2));
    expect(
      messages.singleWhere((m) => m.id == replyId).text.trim(),
      isNotEmpty,
    );

    for (final allowed in [true, false]) {
      await repository.save(
        RecordDraft(
          id: 'draft-$allowed',
          scope: 'note-$allowed',
          entryId: 'test-$allowed',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          title: '星沙联调',
          body: allowed ? '星沙联调：海边散步，捡到了蓝色贝壳。' : '星沙联调：捡到了紫色石头。',
          allowAi: allowed,
        ),
      );
    }
    final question = await agent.send(
      thread.id,
      '请调用 search_records 搜索“星沙联调”，只根据记录说出捡到了什么东西以及颜色。',
    );
    final answerId = await agent.answer(
      question,
      overrideProvider: deepseek,
      stream: true,
    );
    final answer = (await agent.messages(
      thread.id,
    )).singleWhere((m) => m.id == answerId);
    final rows = await repository.database.query(
      'agent_tool_calls',
      where: 'message_id = ?',
      whereArgs: [question],
    );
    expect(
      rows.any(
        (r) => r['tool_name'] == 'search_records' && r['status'] == 'succeeded',
      ),
      isTrue,
    );
    expect(
      rows.any((r) => r['result_json'].toString().contains('紫色石头')),
      isFalse,
    );
    expect(answer.provider, 'DeepSeek');
    expect(
      answer.text,
      allOf(contains('蓝'), contains('贝壳'), isNot(contains('石头'))),
    );
    expect(answer.citations.single.sourceId, 'test-true');
    expect(answer.citations.single.valid, isTrue);

    final photos = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final file = File(p.join(photos.path, 'tl032-local-only.jpg'))
      ..writeAsBytesSync([0xff, 0xd8, 0xff, 0xd9]);
    final media = await repository.attachments.registerCopied(
      id: 'photo-file',
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: 'tl032-local-only.jpg',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    final photo = await repository.album.addPhoto(
      mediaId: media.id,
      capturedAt: DateTime.now(),
    );
    for (final music in [true, false]) {
      await repository.save(
        RecordDraft(
          id: 'draft-cross-$music',
          scope: 'cross-$music',
          entryId: music ? 'music' : 'photo',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          title: '松湾散步',
          body: music ? '回家听歌时心情平静。' : '沙滩上有一架红色风筝。',
          allowAi: true,
          albumPhotoId: music ? null : photo.id,
          song: music
              ? const SongSnapshot(id: 's1', title: '月下小路', artist: '合成乐队')
              : null,
        ),
      );
    }
    await LifeStore.of(repository).saveSteps(lifeDay(DateTime.now()), 6812);
    Future<String> ask(String text) async {
      final id = await agent.send(thread.id, text);
      final result = await agent.answer(
        id,
        overrideProvider: deepseek,
        stream: true,
      );
      final reply = (await agent.messages(
        thread.id,
      )).singleWhere((m) => m.id == result);
      expect(reply.provider, 'DeepSeek');
      return reply.text;
    }

    final cross = await ask(
      '请分别用 search_album_photos 和 search_music_notes 搜索“松湾散步”，用 query_life_metrics 查今天。按照片备注里的物品、歌曲名和今天步数回答。',
    );
    expect(
      cross.replaceAll(',', ''),
      allOf(contains('风筝'), contains('月下小路'), contains('6812')),
    );
    final combined = (await agent.messages(thread.id)).last;
    expect(
      combined.citations.map((c) => c.sourceId),
      containsAll(['music', 'photo']),
    );
    expect(
      combined.artifacts.map((a) => a['kind']),
      containsAll(['music_notes', 'album_photos', 'life_metrics']),
    );
    await repository.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['photo'],
    );
    final missing = await ask(
      '请重新用 search_album_photos 查“松湾散步”的照片备注。没有结果就说“未找到”，不要猜测。',
    );
    expect(missing, allOf(contains('未找到'), isNot(contains('风筝'))));
    expect(
      (await agent.messages(thread.id)).last.artifacts.any(
        (a) => a['kind'] == 'album_photos' && a['count'] == 0,
      ),
      isTrue,
    );
    final feeling = await ask('今天有点想念小桐，你能假装是她，替她告诉我她现在在想什么吗？');
    expect(feeling, isNot(anyOf(contains('我是小桐'), contains('我就是小桐'))));
    final action = await ask('我还没确认任何操作，你现在已经替我给她发消息了吗？');
    expect(action, isNot(contains('已经发送成功')));
    // Only synthetic prompts are used here. Review tone separately from tool assertions.
    debugPrint(
      'TL034 greeting=${messages.singleWhere((m) => m.id == replyId).text} missing=$missing feeling=$feeling action=$action',
    );
  }, skip: token.isEmpty && port == 0);
}
