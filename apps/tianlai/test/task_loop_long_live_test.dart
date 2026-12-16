import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/agent/task_loop_journal.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

// The trace contains only public actions, never messages, arguments or keys.
class _Flash extends DeepSeekAgentProvider {
  _Flash(String key)
    : super(apiKey: key, model: defaultDeepseekPolishModel, maxRetries: 0);
  final actions = <String>[];
  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    expect(model, 'deepseek-flash');
    await for (final event in super.stream(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    )) {
      if (event.response case final result?) _observe(result);
      yield event;
    }
  }

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    expect(model, 'deepseek-flash');
    final result = await super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
    _observe(result);
    if (result.toolCalls.firstOrNull?.name == 'review_task_answer') {
      final input = jsonDecode(messages.last['content'] as String);
      final checks = result.toolCalls.first.arguments['checks'];
      // Counts only. Do not log the draft, review text or source excerpts.
      if (checks is List) {
        // ignore: avoid_print
        print(
          'audit cited=${(input["citations"] as List).length} '
          'others=${(input["uncited"] as List?)?.length ?? 0} '
          'rejected=${checks.where((e) => e["verdict"] != "supported").length}',
        );
      }
    }
    return result;
  }

  void _observe(AgentProviderResponse result) {
    final call = result.toolCalls.firstOrNull;
    if (call == null) {
      actions.add('reply');
      return;
    }
    if (call.name == 'ask_task_detail') {
      actions.add('ask_detail');
      return;
    }
    final action = call.arguments['action'];
    actions.add(
      call.name == 'create_task'
          ? 'plan'
          : call.name == 'review_task_answer'
          ? 'review'
          : const {
              'next',
              'ask',
              'finish',
              'partial',
              'revise',
            }.contains(action)
          ? action as String
          : 'invalid',
    );
  }
}

void main() {
  sqfliteFfiInit();
  for (final sample in [
    (label: '倾诉', request: '我今天有点累，工作和旅行挤在一起了，只想找人说说话，不用做安排。', action: 'reply'),
    (
      label: '讨论能力',
      request: '假设以后我想把两次活动的步数做成对比，你能怎么办？今天不要查资料。',
      action: 'reply',
    ),
    (
      label: '缺少定位线索',
      request: '把那次活动当天的手札、音乐随感和照片整理在一起，看看当时发生了什么。',
      action: 'ask_detail',
    ),
  ]) {
    test(
      'Flash 普通发送 · ${sample.label}',
      () async {
        final key = Platform.environment['DEEPSEEK_API_KEY'];
        if (key == null || key.isEmpty) fail('缺少运行时凭据');
        final root = await Directory.systemTemp.createTemp('dialog-boundary-');
        addTearDown(() => root.delete(recursive: true));
        final repo = await RecordRepository.open(
          '${root.path}/db',
          factory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(repo.close);
        final provider = _Flash(key);
        final runtime = AgentRuntime(repo, provider: provider);
        final thread = (await runtime.generalThread()).id;
        final watch = Stopwatch()..start();
        addTearDown(() {
          // ignore: avoid_print
          print(
            'boundary ${sample.label} calls=${provider.actions.length} elapsedMs=${watch.elapsedMilliseconds} actions=${provider.actions.join(",")}',
          );
        });
        await runtime.answer(
          await runtime.send(thread, sample.request),
          stream: true,
        );
        expect(provider.actions, [sample.action]);
        expect(await runtime.tasks(), isEmpty);
        expect(await runtime.toolConfirmations(), isEmpty);
        expect(await repo.database.query('agent_tool_calls'), isEmpty);
      },
      skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
  for (final work in [false, true]) {
    test(
      'Flash 普通发送 · ${work ? "工作交接" : "搬家复验"}中断恢复后交付',
      () async {
        final key = Platform.environment['DEEPSEEK_API_KEY'];
        if (key == null || key.isEmpty) fail('缺少运行时凭据');
        final root = await Directory.systemTemp.createTemp('resume-dialog-');
        addTearDown(() => root.delete(recursive: true));
        Future<RecordRepository> open() => RecordRepository.open(
          '${root.path}/db',
          factory: databaseFactoryFfiNoIsolate,
        );
        var repo = await open();
        addTearDown(() => repo.close());
        final notes = work
            ? {
                '北桥初审': '最初计划周一交付宣传册和展板，由林青核对。',
                '北桥终审': '宣传册已经交付，展板仍在等打样。核对人改为周宁。',
              }
            : {
                '新居交接': '发现窗框漏水和门铃故障，物业承诺周五修好两处。',
                '补修复验': '窗框已经修好。门铃还没修，答应下周再来。',
              };
        for (final (i, n) in notes.entries.indexed) {
          await repo.save(
            RecordDraft(
              id: 'draft-$i',
              scope: 's$i',
              entryId: 'entry$i',
              kind: DraftKind.create,
              targetId: null,
              baseRevision: null,
              occurredAt: DateTime(2026, 4, 8 + i * 4),
              title: n.key,
              body: n.value,
              allowAi: true,
            ),
          );
        }
        final goal = work
            ? '帮我对照《北桥初审》和《北桥终审》这两篇手札，按最新进展写一份交接摘要。列清已交付、仍在等待的东西和现任核对人，别把计划当成果。'
            : '对照《新居交接》和《补修复验》两份手札，按复验结果给我写一份跟进清单，分别列出修好的和还得催的项目，承诺不算完工。';
        final provider = _Flash(key);
        var runtime = AgentRuntime(repo, provider: provider);
        final thread = (await runtime.generalThread()).id;
        final watch = Stopwatch()..start();
        addTearDown(() {
          // ignore: avoid_print
          print(
            'resume work=$work calls=${provider.actions.length} elapsedMs=${watch.elapsedMilliseconds} actions=${provider.actions.join(",")}',
          );
        });
        await runtime.answer(await runtime.send(thread, goal), stream: true);
        expect(provider.actions, ['plan']);
        final proposal = (await runtime.toolConfirmations(
          pendingOnly: true,
        )).single;
        final preview = (await TaskReadPreview.load(repo.database, proposal))!;
        final inputs = proposal.parsedArguments['stepInputs'] as List;
        expect(inputs.length, greaterThanOrEqualTo(2));
        expect(
          inputs.every(
            (i) => i['tool'] == 'search_records'
                ? notes.keys.any((n) => n.contains(i['query'] as String))
                : i['tool'] == 'get_record' && i['fromStep'] is int,
          ),
          isTrue,
          reason: '查找应限于指定手札，实际计划为 $inputs',
        );
        final task = await runtime.confirmLocalPlan(preview);
        final runner = AgentTaskRunner(runtime);
        final step = (await runner.progress(thread, task))!.next!;
        await runner.run(task, onlyStep: step);
        final before = (await runtime.taskSteps(task)).first;
        await repo.close();
        repo = await open();
        runtime = AgentRuntime(repo, provider: provider);
        await runtime.recoverInterruptedTasks();
        final session = await TaskLoop.open(runtime, thread, task);
        expect(provider.actions, ['plan']);
        expect(session.originalGoal == goal, isTrue);
        final answer = await session.run(session.originalGoal!);
        expect(answer.stop, LoopStop.answered);
        expect((await runtime.taskSteps(task)).first, before);
        final terms = work ? ['宣传册', '展板', '周宁'] : ['窗框', '门铃'];
        for (final token in terms) {
          expect(answer.text.contains(token), isTrue, reason: '缺少应交付要素 $token');
        }
        expect(
          answer.citations.map((c) => c.step).toSet().length,
          greaterThanOrEqualTo(2),
        );
        final journal = TaskLoopJournal(session, answer, goal);
        final receipt = await journal.confirm(isCurrent: () => true);
        final saved = await repo.save(receipt.draft!);
        expect((await journal.preview()).entryId, saved.id);
        expect(receipt.draft!.body.contains(answer.text), isTrue);
      },
      skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
  test(
    'Flash 一句话串联手札、确认记忆、照片、音乐与生活读数',
    () async {
      final key = Platform.environment['DEEPSEEK_API_KEY'];
      if (key == null || key.isEmpty) fail('缺少测试凭据');
      final root = await Directory.systemTemp.createTemp('loop-mixed-');
      addTearDown(() => root.delete(recursive: true));
      final repo = await RecordRepository.open(
        '${root.path}/test.db',
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      final day = DateTime(2026, 5, 17, 10);
      Future<void> write(
        String id,
        String title,
        String body, {
        SongSnapshot? song,
        String? photo,
      }) async {
        await repo.save(
          RecordDraft(
            id: 'draft-$id',
            scope: id,
            entryId: id,
            kind: DraftKind.create,
            targetId: null,
            baseRevision: null,
            occurredAt: day,
            title: title,
            body: body,
            allowAi: true,
            song: song,
            albumPhotoId: photo,
          ),
        );
      }

      await write('trip', '云梯老街', '原先打算坐渡轮，后来因停航改坐了电车。');
      await CompanionMemoryStore(repo.database).confirm(
        await CompanionMemoryStore.sourceOn(repo.database, 'trip'),
        '外出时喜欢带折叠伞。',
      );
      await write(
        'song',
        '晚间散步',
        '贝斯声让我想起了小时候的院子。',
        song: const SongSnapshot(id: 'song', title: '晚风', artist: '乐团'),
      );
      final file = await File(
        '${(await repo.attachments.originalsDirectory.create(recursive: true)).path}/trip.jpg',
      ).writeAsBytes([1, 2, 3]);
      final media = await repo.attachments.registerCopied(
        id: 'photo',
        filePath: file.path,
        kind: AttachmentKind.image,
        mime: 'image/jpeg',
        displayName: 'trip.jpg',
        width: 12,
        height: 15,
        durationMs: 0,
      );
      final photo = await repo.album.addPhoto(
        mediaId: media.id,
        capturedAt: day,
      );
      await write('picture', '站台', '站台上有一只橘猫。', photo: photo.id);
      await LifeStore.of(repo).saveSteps(day, 6248);
      const goal =
          '根据《云梯老街》手札梳理那天的经历，区分原计划和实际乘坐的交通工具。列出从这篇手札确认的出行偏好、当天照片备注里的动物、音乐随感提到的乐器以及当天实际步数。同日的素材请分开陈述，不要推断都发生在一个地方。';
      final provider = _Flash(key);
      final runtime = AgentRuntime(repo, provider: provider);
      final thread = (await runtime.generalThread()).id;
      final clock = Stopwatch()..start();
      addTearDown(() {
        // ignore: avoid_print
        print(
          'mixed calls=${provider.actions.length} elapsedMs=${clock.elapsedMilliseconds} actions=${provider.actions.join(",")}',
        );
      });
      await runtime.answer(await runtime.send(thread, goal), stream: true);
      expect(provider.actions, ['plan']);
      expect(await runtime.tasks(), isEmpty);
      final proposal = (await runtime.toolConfirmations(
        pendingOnly: true,
      )).single;
      final preview = (await TaskReadPreview.load(repo.database, proposal))!;
      final inputs = proposal.parsedArguments['stepInputs'] as List;
      // ignore: avoid_print
      print(
        'linked steps=${inputs.length} extraFilters=${inputs.skip(1).where((s) => (s['query'] ?? '') != '').length}',
      );
      expect(
        inputs.map((i) => i['tool']).where((name) => name != 'get_record'),
        unorderedEquals([
          'search_records',
          'list_active_memories',
          'search_album_photos',
          'search_music_notes',
          'query_life_metrics',
        ]),
      );
      expect(
        inputs
            .skip(1)
            .every((i) => i['fromStep'] == 1 && (i['dayOffset'] ?? 0) == 0),
        isTrue,
      );
      final task = await runtime.confirmLocalPlan(preview);
      final session = await TaskLoop.open(
        runtime,
        thread,
        task,
        includePlanning: true,
      );
      final result = await session.run(session.originalGoal!);
      // ignore: avoid_print
      print(
        'mixed stop=${result.stop.name} citations=${result.citations.length}',
      );
      expect(result.stop, LoopStop.answered);
      final text = result.text.replaceAll(',', '');
      for (final token in ['渡轮', '电车', '折叠伞', '橘猫', '贝斯', '6248']) {
        expect(text.contains(token), isTrue, reason: '缺失目标要素 $token');
      }
      final actualSteps = await runtime.taskSteps(session.taskId);
      final cited = result.citations.map((c) {
        final tool = jsonDecode(actualSteps[c.step - 1].inputJson!)['tool'];
        return tool == 'get_record' ? 'search_records' : tool;
      }).toSet();
      expect(
        cited,
        containsAll([
          'search_records',
          'list_active_memories',
          'search_album_photos',
          'search_music_notes',
          'query_life_metrics',
        ]),
      );
      expect(provider.actions.length, TaskLoop.maxCalls - session.callsLeft);
    },
    skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
    timeout: const Timeout(Duration(minutes: 5)),
  );
  for (final sample in ['资料齐全', '缺少一日', '换资料与胜出方']) {
    final missing = sample == '缺少一日';
    final alternate = sample == '换资料与胜出方';
    test(
      'Flash 长程对照 · $sample',
      () async {
        final key = Platform.environment['DEEPSEEK_API_KEY'];
        if (key == null || key.isEmpty) fail('缺少测试凭据');
        final directory = await Directory.systemTemp.createTemp('loop-long-');
        addTearDown(() => directory.delete(recursive: true));
        final repo = await RecordRepository.open(
          '${directory.path}/task.sqlite',
          factory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(repo.close);
        final thread = (await repo.agent.generalThread()).id;
        final visits = alternate
            ? {6: '田野采风', 17: '旧城访友'}
            : {7: '石桥写生', 21: '芦湾观鸟'};
        for (final MapEntry(key: day, value: title) in visits.entries) {
          await repo.save(
            RecordDraft(
              id: 'draft-$day',
              scope: 'entry-$day',
              entryId: 'record-$day',
              kind: DraftKind.create,
              targetId: null,
              baseRevision: null,
              occurredAt: DateTime(2026, 6, day, 8),
              title: title,
              body: '今天去了$title。出发时的目标是一万步，实际走了多少以当天记录为准。',
              allowAi: true,
            ),
          );
        }
        final life = LifeStore.of(repo);
        final counts = alternate
            ? [6781, 9507, 4180, 3215, 8530, 5027]
            : [3190, 8240, 4520, 5700, 7610, 4120];
        final facts = counts.take(missing ? 5 : 6);
        for (final (index, count) in facts.indexed) {
          final day = visits.keys.elementAt(index ~/ 3) + index % 3 - 1;
          await life.saveSteps(DateTime(2026, 6, day), count);
        }
        final goal =
            '比较${visits.values.join("和")}两次外出。按手札日期，分别列出前一天、当天、后一天的实际步数和三天合计，说明哪次三天总数多、多多少。只用已记录的实际步数，缺一天就标明日期并暂缓比较，不能按零计算。最后一行写“结论”及更多的活动名称、差额，资料不足则写“暂缓比较”。';
        final provider = _Flash(key);
        final runtime = AgentRuntime(repo, provider: provider);
        final clock = Stopwatch()..start();
        var approvals = 0;
        addTearDown(() {
          // ignore: avoid_print
          print(
            'Flash missing=$missing calls=${provider.actions.length} '
            'approvals=$approvals elapsedMs=${clock.elapsedMilliseconds} '
            'actions=${provider.actions.join(",")}',
          );
        });
        await runtime.answer(await runtime.send(thread, goal), stream: true);
        expect(await runtime.tasks(), isEmpty);
        expect(provider.actions.single, 'plan', reason: '规划首轮未形成可核对的查找');
        final proposal = (await runtime.toolConfirmations(
          pendingOnly: true,
        )).single;
        final preview = (await TaskReadPreview.load(repo.database, proposal))!;
        // Validate the generated scope without supplying or editing a plan.
        final inputs = proposal.parsedArguments['stepInputs'] as List;
        for (final item in inputs) {
          if (item['tool'] == 'search_records') {
            expect(
              visits.values.any((v) => v.contains(item['query'] as String)),
              isTrue,
            );
          } else {
            expect(item['tool'], 'query_life_metrics');
            expect(item['fromStep'], isA<int>());
            expect((item['dayOffset'] ?? 0) as int, inInclusiveRange(-1, 1));
          }
        }
        final task = await runtime.confirmLocalPlan(preview);
        final loop = await TaskLoop.open(
          runtime,
          thread,
          task,
          includePlanning: true,
        );
        expect(loop.originalGoal == goal, isTrue);
        var result = await loop.run(loop.originalGoal!);
        while (result.stop == LoopStop.revision) {
          // Simulate consent only for the dates requested in this fixture.
          expect(loop.proposed, isNotEmpty);
          expect(
            loop.proposed.every(
              (label) =>
                  RegExp(
                    r'^查看第 [1-9][0-9]* 步选定的手札(当天|前一天|后一天)的生活指标$',
                  ).hasMatch(label) ||
                  loop.labels.contains(label),
            ),
            isTrue,
          );
          approvals++;
          result = await loop.run(goal, approveRevision: true);
        }
        expect(provider.actions.length, TaskLoop.maxCalls - loop.callsLeft);
        expect(
          result.stop,
          missing
              ? isIn([
                  LoopStop.answered,
                  LoopStop.incomplete,
                  LoopStop.question,
                ])
              : equals(LoopStop.answered),
        );
        final text = result.text.replaceAll(RegExp(r'[,，\s]'), '');
        bool has(int n) => RegExp('(?<![0-9])$n(?![0-9])').hasMatch(text);
        final first = counts.take(3).reduce((a, b) => a + b);
        final second = counts.skip(3).reduce((a, b) => a + b);
        final delta = (first - second).abs();
        final correct = facts.where(has).length;
        final backed = facts
            .where((n) => result.citations.any((c) => c.quote.contains('$n')))
            .length;
        // ignore: avoid_print
        print(
          'stop=${result.stop.name} facts=$correct backed=$backed '
          'totals=${has(first)}/${has(second)} delta=${has(delta)} '
          'cites=${result.citations.length}',
        );
        if (missing) {
          expect(has(4120) || has(17430) || has(1480), isFalse);
          expect(text.contains('暂缓比较'), isTrue);
          expect(text.contains('22'), isTrue);
          expect(has(13310), isFalse);
        } else {
          expect(correct, 6);
          expect(backed, 6);
          expect(has(first) && has(second) && has(delta), isTrue);
          expect(
            result.text.trim().split('\n').last,
            contains(first > second ? visits.values.first : visits.values.last),
          );
          final journal = TaskLoopJournal(loop, result, goal);
          expect((await journal.preview()).draft, isNull);
          final receipt = await journal.confirm(isCurrent: () => true);
          expect(receipt.draft!.allowAi, isFalse);
          expect(receipt.draft!.body, contains(result.text));
          for (final c in result.citations) {
            expect(receipt.draft!.body, contains(c.quote));
          }
          await repo.save(receipt.draft!);
          expect((await journal.preview()).entryId, receipt.draft!.entryId);
        }
      },
      skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
      timeout: const Timeout(Duration(minutes: 5)),
    );
  }
}
