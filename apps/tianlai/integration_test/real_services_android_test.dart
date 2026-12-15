import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';
import 'package:tianlai/connectors/connector_registry.dart';
import 'package:tianlai/connectors/feishu_connector.dart';
import 'package:tianlai/media/original_audio_device.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/voice/voice_service.dart';
import 'package:uuid/uuid.dart';

// Build only as --flavor uitest. Defines are compiled into the test APK:
// use short-lived test credentials and keep that artifact private.
const _minimaxKey = String.fromEnvironment('MINIMAX_API_KEY');
const _deepseekKey = String.fromEnvironment('DEEPSEEK_API_KEY');
const _minimaxModel = String.fromEnvironment(
  'MINIMAX_MODEL',
  defaultValue: defaultMinimaxPolishModel,
);
const _deepseekModel = String.fromEnvironment(
  'DEEPSEEK_MODEL',
  defaultValue: defaultDeepseekPolishModel,
);
const _userToken = String.fromEnvironment('FEISHU_USER_TOKEN');
const _appId = String.fromEnvironment('FEISHU_APP_ID');
const _appSecret = String.fromEnvironment('FEISHU_APP_SECRET');
const _folder = String.fromEnvironment('FEISHU_FOLDER_ID');

bool _skipMissing(String testName, Map<String, String> defines) {
  final missing = defines.keys.where((key) => defines[key]!.trim().isEmpty);
  if (missing.isEmpty) return false;
  debugPrint('SKIP $testName 缺少 ${missing.join('、')}');
  return true;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory sandbox;
  late Directory temporary;
  late RecordRepository repository;
  setUp(() async {
    expect(Platform.isAndroid, isTrue);
    sandbox = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(sandbox.path), 'app.yanzhen.tianlai.uitest');
    temporary = await (await getTemporaryDirectory()).createTemp('tl028-');
    addTearDown(() => temporary.delete(recursive: true));
    repository = await RecordRepository.open(
      p.join(temporary.path, 'isolated.sqlite'),
    );
    addTearDown(repository.close);
  });

  testWidgets('Android Keystore 隔离读写、密文落盘与删除', (_) async {
    const store = DeviceConnectorCredentialStore();
    final id = const Uuid().v4();
    final other = const Uuid().v4();
    addTearDown(() => store.delete(id));
    addTearDown(() => store.delete(other));
    final marker = 'tl028-${const Uuid().v4()}';
    final secrets = {'userAccessToken': marker, 'empty': ''};
    final dir = Directory(
      p.join(sandbox.path, 'no_backup', 'connector_credentials'),
    );
    final file = File(p.join(dir.path, id));
    expect(await store.read(id), isNull);
    await store.write(id, secrets);
    await store.write(other, {'independent': other});
    expect(mapEquals(await store.read(id), secrets), isTrue);
    final ciphertext = await file.readAsString();
    expect(ciphertext.isNotEmpty, isTrue);
    expect(ciphertext.contains(marker), isFalse);
    expect(ciphertext.contains('userAccessToken'), isFalse);
    await store.write(id, secrets);
    expect((await file.readAsString()) != ciphertext, isTrue);
    await store.write(id, {});
    expect(await store.read(id), isEmpty);
    // A damaged entry must be reported as a storage failure, never as absent.
    await file.writeAsString('invalid', flush: true);
    await expectLater(store.read(id), throwsA(isA<ConnectorFailure>()));
    await store.delete(id);
    expect(await store.read(id), isNull);
    expect(await file.exists(), isFalse);
    expect(await File('${file.path}.tmp').exists(), isFalse);
    expect(await store.read(other), {'independent': other});
  });

  testWidgets('原生通道拒绝非法标识与非字符串凭据', (_) async {
    const channel = MethodChannel('app.yanzhen.tianlai/connector_credentials');
    final id = const Uuid().v4();
    addTearDown(() => const DeviceConnectorCredentialStore().delete(id));
    for (final invalid in ['', '../outside', 'a/b', 'a\\b']) {
      await expectLater(
        channel.invokeMethod<void>('read', {'connectorId': invalid}),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'invalid_connector_id',
          ),
        ),
      );
    }
    await expectLater(
      channel.invokeMethod<void>('write', {
        'connectorId': id,
        'secrets': {'key': 1},
      }),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          'invalid_secrets',
        ),
      ),
    );
    expect(await const DeviceConnectorCredentialStore().read(id), isNull);
  });

  final skipMiniMax = _skipMissing('MiniMax 模型与 TTS', {
    'MINIMAX_API_KEY': _minimaxKey,
  });
  testWidgets('MiniMax 流式回复并通过工具读取记录和生活模块', (_) async {
    final provider = MiniMaxAgentProvider(
      apiKey: _minimaxKey,
      model: _minimaxModel,
    );
    final agent = repository.agent;
    final thread = await agent.generalThread();
    final greeting = await agent.send(thread.id, '请直接用一句话回答今天好吗，无需查询工具。');
    var deltaChars = 0;
    final replyId = await agent.answer(
      greeting,
      overrideProvider: provider,
      stream: true,
      onDelta: (delta) => deltaChars += delta.length,
    );
    expect(deltaChars, greaterThan(0));
    final reply = (await agent.messages(
      thread.id,
    )).singleWhere((m) => m.id == replyId);
    expect(reply.provider, provider.name);
    expect(reply.text.trim().isNotEmpty, isTrue);

    await repository.save(
      RecordDraft(
        id: 'draft-tl028',
        scope: 'tl028',
        entryId: 'note-tl028',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        title: '星沙联调',
        body: '合成测试记录：海边散步。',
        allowAi: true,
      ),
    );
    final turn = await agent.send(
      thread.id,
      '请先调用 search_records 搜索“星沙联调”，再调用 query_life_metrics 查询最近 7 天，然后根据两项结果用一句话总结。',
    );
    final toolReplyId = await agent.answer(
      turn,
      overrideProvider: provider,
      stream: true,
    );
    final toolReply = (await agent.messages(
      thread.id,
    )).singleWhere((m) => m.id == toolReplyId);
    expect(toolReply.provider, provider.name);
    final rows = await repository.database.query(
      'agent_tool_calls',
      where: 'message_id = ? AND status = ?',
      whereArgs: [turn, 'succeeded'],
    );
    expect(
      rows.map((r) => r['tool_name']),
      containsAll(['search_records', 'query_life_metrics']),
    );
    expect(
      rows
          .where((r) => r['tool_name'] == 'search_records')
          .any((r) => (r['result_json'] as String).contains('note-tl028')),
      isTrue,
    );
  }, skip: skipMiniMax);

  testWidgets(
    '主用返回 503 后真实 DeepSeek 回复并持久化切换原因',
    (_) async {
      // Only the primary is fault-injected. No real key reaches this listener.
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var primaryAttempts = 0;
      server.listen((request) async {
        primaryAttempts++;
        await request.drain<void>();
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
      });
      final provider = FallbackAgentProvider(
        approveFallback: (_) async => true,
        primary: MiniMaxAgentProvider(
          apiKey: 'loopback-fixture',
          endpointOverride:
              'http://127.0.0.1:${server.port}/v1/chat/completions',
          maxRetries: 0,
        ),
        secondary: DeepSeekAgentProvider(
          apiKey: _deepseekKey,
          model: _deepseekModel,
        ),
      );
      final agent = repository.agent;
      final thread = await agent.generalThread();
      final turn = await agent.send(thread.id, '请只回复一句问候，无需查询工具。');
      final replyId = await agent.answer(
        turn,
        overrideProvider: provider,
        stream: true,
      );
      final reply = (await agent.messages(
        thread.id,
      )).singleWhere((m) => m.id == replyId);
      expect(primaryAttempts, greaterThan(0));
      expect(reply.provider, 'DeepSeek');
      expect(reply.text.trim().isNotEmpty, isTrue);
      final audit = (await agent.audits(
        messageId: turn,
      )).singleWhere((a) => a.scope == 'request');
      expect(audit.provider, 'DeepSeek');
      expect(audit.status, 'succeeded');
      expect(
        audit.fallbackReason,
        allOf(contains('MiniMax'), contains('503'), contains('DeepSeek')),
      );
    },
    skip: _skipMissing('DeepSeek 主备切换', {'DEEPSEEK_API_KEY': _deepseekKey}),
  );

  testWidgets('MiniMax 真实合成后 Android 播放进度前进并可打断', (_) async {
    final service = VoiceService(
      apiKey: _minimaxKey,
      baseUrl: defaultMinimaxBaseUrl,
      model: const String.fromEnvironment(
        'MINIMAX_TTS_MODEL',
        defaultValue: defaultTtsModel,
      ),
    );
    final Uint8List bytes;
    try {
      bytes = await service.synthesize(
        text: '这是一段用来检验播放中断的测试朗读。播放开始以后，我们会在这句话结束之前暂停。',
        voiceId: standardVoices.first.id,
      );
    } on VoiceFailure catch (error) {
      fail('MiniMax TTS 未返回音频，服务状态码 ${error.code ?? '未知'}');
    }
    expect(bytes.length, greaterThan(0));
    final audio = await File(
      p.join(temporary.path, 'reply.mp3'),
    ).writeAsBytes(bytes);
    final player = AndroidOriginalAudioDevice();
    addTearDown(player.dispose);
    await player.load([audio.path]);
    await player.play();
    await player.states
        .firstWhere((s) => s.playing && s.positionMs > 0)
        .timeout(const Duration(seconds: 5));
    await player.pause();
    final paused = await player.states.first.timeout(
      const Duration(seconds: 3),
    );
    expect(paused.state, 'paused');
    expect(paused.playing, isFalse);
  }, skip: skipMiniMax);

  for (final tenant in [false, true]) {
    final mode = tenant ? '租户令牌' : '用户令牌';
    testWidgets(
      '飞书$mode 白名单文件夹只读检索',
      (_) async {
        final registry = repository.connectors;
        final account = await registry.register(
          kind: ConnectorKind.feishu,
          displayName: 'TL028 $mode',
          configJson: jsonEncode({
            'folderIds': [_folder],
          }),
          secrets: tenant
              ? {'appId': _appId, 'appSecret': _appSecret}
              : {'userAccessToken': _userToken},
        );
        addTearDown(() => registry.revoke(account.id));
        final connector = FeishuReadOnlyConnector(
          connectorId: account.id,
          registry: registry,
        );
        addTearDown(connector.close);
        try {
          final items = await connector.search('天籁', limit: 3);
          final audit = (await registry.audits(account.id)).single;
          expect(audit.action, ConnectorAuditAction.search);
          expect(audit.status, 'succeeded');
          expect(audit.resultCount, items.length);
          debugPrint('飞书$mode 检索成功，命中 ${items.length} 条。');
        } on ConnectorFailure catch (error) {
          // This adapter sanitizes all upstream messages. Never print tokens,
          // folder IDs, document titles, excerpts or response bodies.
          final audit = (await registry.audits(account.id)).single;
          expect(audit.status, 'failed');
          fail('飞书$mode 检索失败，${audit.error}，${error.message}');
        }
      },
      skip: _skipMissing('飞书$mode', {
        'FEISHU_FOLDER_ID': _folder,
        if (tenant) ...{
          'FEISHU_APP_ID': _appId,
          'FEISHU_APP_SECRET': _appSecret,
        } else
          'FEISHU_USER_TOKEN': _userToken,
      }),
    );
  }
}
