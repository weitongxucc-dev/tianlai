import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/agent/task_revision.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record_repository.dart';

// Opt-in. Only synthetic prompts and a temporary synthetic library are used.
// Never log the credential, conversation, or provider response.
class _Probe extends DeepSeekAgentProvider {
  _Probe(String key)
    : super(
        apiKey: key,
        model: defaultDeepseekPolishModel,
        maxRetries: 0,
        maxOutputTokens: 700,
      );
  int calls = 0;
  int? httpError;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    if (++calls > 5) throw const AgentProviderFailure('已达到本次验证的请求上限。');
    if (messages.toString().contains('藏青色') ||
        messages.toString().contains('水杉')) {
      throw StateError('本机素材越过了规划边界');
    }
    try {
      return await super.complete(
        messages: messages,
        tools: tools,
        cancellation: cancellation,
        onRetry: onRetry,
      );
    } on AgentProviderFailure catch (e) {
      httpError = e.statusCode;
      rethrow;
    }
  }
}

void main() {
  for (final linked in [false, true]) {
    test(
      linked ? '真实模型以查到的手札为准规划当天的资料' : '真实模型先询问缺失主题，补充后再提出两步本机计划',
      () async {
        sqfliteFfiInit();
        final key = Platform.environment['DEEPSEEK_API_KEY'] ?? '';
        if (key.isEmpty) fail('缺少运行时凭据');
        final root = await Directory.systemTemp.createTemp('task-planning-');
        final repo = await RecordRepository.open(
          '${root.path}/synthetic.sqlite',
          factory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(() async {
          await repo.close();
          await root.delete(recursive: true);
        });
        final model = _Probe(key);
        await repo.save(
          RecordDraft(
            id: 'diary',
            scope: 'synthetic',
            kind: DraftKind.create,
            entryId: 'river',
            targetId: null,
            baseRevision: null,
            occurredAt: DateTime.now(),
            title: '江堤',
            body: '江堤上有一排水杉。',
            allowAi: true,
          ),
        );
        await CompanionMemoryStore(repo.database).confirm(
          await CompanionMemoryStore.sourceOn(repo.database, 'river'),
          '去江堤会戴藏青色的帽子。',
        );
        final runtime = AgentRuntime(repo, provider: model);
        final thread = await runtime.generalThread();
        Future<AgentMessage> ask(String text, {String? planFor}) async {
          final id = await runtime.send(
            thread.id,
            text,
            planOnly: true,
            planFor: planFor,
          );
          try {
            await runtime.answer(id, stream: true);
          } catch (_) {
            fail('在线规划未完成，HTTP ${model.httpError ?? "未知"}');
          }
          final reply = (await runtime.messages(thread.id)).last;
          if (model.httpError != null) fail('DeepSeek HTTP ${model.httpError}');
          expect(reply.provider, model.name, reason: '本机降级不能计为在线结果');
          return reply;
        }

        if (linked) {
          await ask('帮我找写江堤的手札，再分别看看写这篇手札那天拍的照片、音乐随感和生活指标。');
          final proposal = (await runtime.toolConfirmations(
            pendingOnly: true,
          )).single;
          final preview = (await TaskReadPreview.load(
            repo.database,
            proposal,
          ))!;
          final inputs = proposal.parsedArguments['stepInputs'] as List;
          expect(inputs.map((s) => s['tool']), [
            'search_records',
            'search_album_photos',
            'search_music_notes',
            'query_life_metrics',
          ]);
          expect(inputs.first['query'], '江堤');
          for (final step in inputs.skip(1)) {
            expect(step['fromStep'], 1);
            expect(step['query'] ?? '', '');
          }
          expect(preview.labels.skip(1), everyElement(contains('当天')));
          final before = model.calls;
          final task = await runtime.confirmLocalPlan(preview);
          expect(
            (await AgentTaskRunner(runtime).run(task)).status,
            AgentTaskStatus.succeeded,
          );
          expect(model.calls, before);
          // Repeat the same plan, then change direction after the first read.
          final next = await runtime.createTask(
            threadId: thread.id,
            title: '再次整理',
            steps: preview.labels,
            stepInputs: inputs.cast<Map<String, Object?>>(),
          );
          final runner = AgentTaskRunner(runtime);
          final step = (await runner.progress(thread.id, next))!.next!;
          await runner.run(next, onlyStep: step);
          final receipt = (await runtime.taskSteps(next)).first;
          final edit = await TaskRevision.load(runtime, thread.id, next);
          final change = await edit.propose(
            await edit.initial(),
            '剩下的只看第 1 步那篇手札前一天的生活指标，最后再看看这篇手札确认过的记忆。',
            AgentCancellationToken(),
          );
          expect(change.inputs.map((v) => v['tool']), [
            'query_life_metrics',
            'list_active_memories',
          ]);
          expect(change.inputs.first['dayOffset'], -1);
          expect(change.inputs.map((v) => v['fromStep']), everyElement(1));
          expect((await runtime.taskSteps(next)).length, 4);
          await edit.save(change);
          expect((await runner.run(next)).status, AgentTaskStatus.succeeded);
          expect((await runtime.taskSteps(next)).first, receipt);
          expect(
            (await runner.review(thread.id, next)).last.data.toString(),
            contains('藏青色'),
          );
          expect(model.calls, before + 1);
          return;
        }
        final question = await ask('我想把某个地方的往事整理一下，先翻翻手札，再找找我确认过的记忆。');
        expect(question.text, contains(RegExp('[？?]')));
        expect(await runtime.toolConfirmations(), isEmpty);
        expect(await repo.database.query('agent_tool_calls'), isEmpty);
        await ask('就是江堤。', planFor: question.id);
        final proposal = (await runtime.toolConfirmations(
          pendingOnly: true,
        )).single;
        expect(await runtime.tasks(), isEmpty);
        final calls = await repo.database.query(
          'agent_tool_calls',
          columns: ['tool_name'],
        );
        expect(calls.map((c) => c['tool_name']), everyElement('create_task'));
        final preview = (await TaskReadPreview.load(repo.database, proposal))!;
        expect(preview.labels, hasLength(2));
        expect(preview.labels, everyElement(contains('江堤')));
        final inputs = proposal.parsedArguments['stepInputs'] as List;
        expect(inputs.map((s) => s['tool']), [
          'search_records',
          'list_active_memories',
        ]);
        final before = model.calls;
        final task = await runtime.confirmLocalPlan(preview);
        expect(
          (await AgentTaskRunner(runtime).run(task)).status,
          AgentTaskStatus.succeeded,
        );
        expect(model.calls, before);
        final results = await AgentTaskRunner(runtime).review(thread.id, task);
        expect(results.first.sources.single.id, 'river');
        expect(results.last.data.toString(), contains('藏青色'));
        debugPrint('规划成功，在线请求 ${model.calls} 次，确认后本机执行 2 步');
      },
      skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
