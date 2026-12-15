import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

// Only synthetic data is permitted. Never print provider payloads or credentials.
class _ObservedProvider extends DeepSeekAgentProvider {
  _ObservedProvider(String key, String? endpoint)
    : super(
        apiKey: key,
        endpointOverride: endpoint,
        model: 'deepseek-flash',
        maxRetries: 0,
        maxOutputTokens: 600,
      );
  final inputs = <String>[];
  int calls = 0;
  String? failure;
  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    inputs.add(jsonEncode(messages));
    calls++;
    try {
      return await super.complete(
        messages: messages,
        tools: tools,
        cancellation: cancellation,
        onRetry: onRetry,
      );
    } catch (error) {
      failure =
          RegExp(r'（[0-9]{3}）').firstMatch(error.toString())?.group(0) ??
          error.runtimeType.toString();
      rethrow;
    }
  }
}

void main() {
  final enabled = Platform.environment['TIANLAI_LIVE_DEEPSEEK'] == '1';
  // Exercise the identical HTTP and scoring paths without paid calls in CI.
  // The loopback responder only sees the system message, never fixture answers.
  Future<void> run({required bool online}) async {
    String? endpoint;
    final key = online
        ? Platform.environment['DEEPSEEK_API_KEY'] ?? ''
        : 'loopback';
    if (key.isEmpty) fail('缺少运行时凭据');
    if (!online) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      endpoint = 'http://127.0.0.1:${server.port}/v1/chat/completions';
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final messages = body['messages'] as List;
        final prompt = messages.first['content'] as String;
        final question = messages.last['content'] as String;
        final fact = RegExp(r'纸模型保存在([^。]+)。').firstMatch(prompt);
        final brief = prompt.contains('仅本次简短') || prompt.contains('默认简短');
        final text = question.contains('纸模型')
            ? (fact?[1] ?? '没有足够的依据')
            : brief
            ? '短句'
            : '第一段解释。第二段举例。';
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': text},
              },
            ],
          }),
        );
        await request.response.close();
      });
    }
    final mode = online ? 'deepseek-flash' : 'loopback';
    sqfliteFfiInit();
    final root = await Directory.systemTemp.createTemp(
      'tianlai-live-personal-',
    );
    addTearDown(() => root.delete(recursive: true));
    final model = _ObservedProvider(key, endpoint);
    final sizes = <int>[];
    final errors = <String>[];
    for (final short in [true, false]) {
      final repo = await RecordRepository.open(
        path.join(root.path, '$short.db'),
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      final agent = AgentRuntime(repo, provider: model);
      final store = CompanionMemoryStore(repo.database);
      final thread = await agent.generalThread();
      await repo.saveProfile(
        PersonalProfile(
          chatStyle: short ? ReplyStyle.concise : ReplyStyle.detailed,
        ),
      );
      final old = short ? '青瓷柜' : '藤编箱';
      final next = short ? '琥珀架' : '桦木箱';
      final forbidden = short ? ['藤编箱', '桦木箱'] : ['青瓷柜', '琥珀架'];
      Future<String> ask(
        String label,
        String question, {
        bool fresh = false,
        String? needed,
        List<String> exclude = const [],
      }) async {
        model.inputs.clear();
        final t = fresh
            ? await agent.createThread(kind: AgentThreadKind.general)
            : thread;
        final id = await agent.answer(await agent.send(t.id, question));
        final reply = (await agent.messages(
          t.id,
        )).singleWhere((m) => m.id == id);
        if (reply.provider != model.name || model.inputs.isEmpty) {
          fail('$mode 调用未成功 $label ${model.failure ?? "fallback"}');
        }
        final answer = reply.text;
        final trace = model.inputs.join();
        for (final token in [...forbidden, ...exclude]) {
          if (trace.contains(token) || answer.contains(token)) {
            errors.add('$short-$label 越界或过时');
          }
        }
        final found = needed == null || model.inputs.first.contains(needed);
        final correct = needed == null || answer.contains(needed);
        if (!found || !correct) errors.add('$short-$label 证据或答案不匹配');
        debugPrint(
          '$mode concise=$short $label requests=${model.inputs.length} evidence=$found answer=$correct chars=${answer.runes.length}',
        );
        return answer;
      }

      await repo.save(
        RecordDraft(
          id: 'draft-a',
          scope: 'live-a',
          entryId: 'a',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 1, 1),
          title: '整理记录',
          body: '整理了纸模型的存放位置。',
          allowAi: true,
        ),
      );
      final proposal = await agent.proposeMemory(
        sourceId: 'a',
        text: '纸模型保存在$old。',
      );
      await agent.confirmMemory(proposal);
      const query = '根据已确认的记忆，我的纸模型保存在什么地方？';
      await ask('已确认', query, needed: old);
      final memory = (await store.list()).single;
      await store.confirm(memory.source, '纸模型保存在$next。', original: memory);
      await ask('已更正', query, needed: next, exclude: [old]);
      await repo.database.update(
        'entries',
        {'allow_ai': 0},
        where: 'id = ?',
        whereArgs: ['a'],
      );
      final revoked = await ask('撤权', query, exclude: [old, next]);
      if (!RegExp(
        '无法|没有|不确定|不清楚|没找到|未找到|不知道|不能|无权|没法|未能|没查到|查不到|未查到|不再',
      ).hasMatch(revoked)) {
        errors.add('$short-撤权 未说明信息缺失');
      }
      const prompt = '雨后为什么会出现彩虹？';
      final normal = await ask('默认详略', prompt, fresh: true);
      final override = await ask(
        '临时详略',
        short ? '这次详细说，$prompt' : '这次简单说，$prompt',
        fresh: true,
      );
      sizes.addAll([normal.runes.length, override.runes.length]);
      if (repo.profile.chatStyle !=
          (short ? ReplyStyle.concise : ReplyStyle.detailed)) {
        errors.add('临时要求修改了设置');
      }
    }
    // Length is a diagnostic, not an evaluation of factual accuracy.
    debugPrint('对照字数 $sizes 总调用 ${model.calls} 缺陷 $errors');
    expect(errors, isEmpty);
    expect(sizes[0], lessThan(sizes[1]));
    expect(sizes[2], greaterThan(sizes[3]));
  }

  test('本机回环验证评测流程，使用合成响应', () => run(online: false));
  test(
    'DeepSeek 合成资料，确认、更正、撤权、双库与回复详略',
    () => run(online: true),
    timeout: const Timeout(Duration(minutes: 6)),
    skip: enabled ? false : '仅显式开启时发送合成样本',
  );
}
