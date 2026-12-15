import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import '../tool/semantic/followup_evidence.dart';

bool _canFollow(Map<String, dynamic> context) =>
    context['awaitClue'] == true || context['canRefine'] == true;

Future<void> _saveMemory(RecordRepository repo, String id, String text) async {
  await repo.save(
    RecordDraft(
      id: 'draft-$id',
      scope: 'semantic-followup-$id',
      entryId: id,
      kind: DraftKind.create,
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime(2026, 1, 1),
      title: id,
      body: text,
      allowAi: true,
    ),
  );
  await repo.agent.confirmMemory(
    await repo.agent.proposeMemory(sourceId: id, text: text),
  );
}

class _Outcome {
  int offered = 0;
  int right = 0;
  int wrong = 0;
  int mixed = 0;
  int empty = 0;
  int verified = 0;

  void add(AgentMessage reply, Map<String, dynamic> context, String? target) {
    if (_canFollow(context)) offered++;
    if (context['verifiedMemory'] != null) verified++;
    addSources(reply.citations.map((item) => item.sourceId).toSet(), target);
  }

  void addSources(Set<String> sources, String? target) {
    if (sources.isEmpty) {
      empty++;
    } else if (!sources.contains(target)) {
      wrong++;
    } else if (sources.length > 1) {
      mixed++;
    } else {
      right++;
    }
  }

  int get total => right + wrong + mixed + empty;

  @override
  String toString() =>
      'n=$total offered=$offered right=$right wrongOnly=$wrong mixed=$mixed '
      'noSource=$empty verified=$verified';
}

void main() {
  sqfliteFfiInit();
  final path = Platform.environment['TIANLAI_SEMANTIC_FOLLOWUP_VECTORS'];
  final scoresPath = Platform.environment['TIANLAI_FOLLOWUP_RERANK_SCORES'];
  final casesPath =
      Platform.environment['TIANLAI_FOLLOWUP_CASES'] ??
      'tool/semantic/followup_cases.json';
  test(
    '真实 BGE 向量回放两轮本机对话，记录追问、来源、误推与停止',
    () async {
      final dynamic casesJson = jsonDecode(
        await File(casesPath).readAsString(),
      );
      final cases = (casesJson as List).cast<Map<String, dynamic>>();
      expect(cases.length, greaterThanOrEqualTo(10));
      final raw = jsonDecode(await File(path!).readAsString()) as Map;
      final vectors = {
        for (final entry in raw.entries)
          entry.key as String: Float32List.fromList(
            (entry.value as List).cast<double>(),
          ),
      };
      expect(vectors.values.every((v) => v.length == 512), isTrue);
      final scoreMatrix = scoresPath == null
          ? null
          : jsonDecode(await File(scoresPath).readAsString()) as Map;
      double score(String query, String excerpt) {
        final value = (scoreMatrix![query] as Map?)?[excerpt] as num?;
        return value?.toDouble() ??
            (throw StateError(
              'Missing real MiniLM pair for "$query" and "$excerpt"',
            ));
      }

      final folder = await Directory.systemTemp.createTemp('followup-replay-');
      addTearDown(() => folder.delete(recursive: true));
      final repo = await RecordRepository.open(
        '${folder.path}/records.sqlite',
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      for (final row in cases) {
        final id = row['id'] as String;
        await _saveMemory(repo, '$id-target', row['fact'] as String);
        await _saveMemory(repo, '$id-decoy', row['decoy'] as String);
      }
      var encoderCalls = 0;
      final agent = AgentRuntime(
        repo,
        memoryEncoder: (texts) async {
          encoderCalls++;
          expect(texts.length, inInclusiveRange(1, 16));
          return [
            for (final text in texts)
              vectors[text] ??
                  (throw StateError('Missing real BGE vector for "$text"')),
          ];
        },
      );

      for (final absent in [false, true]) {
        final initial = _Outcome(), refined = _Outcome();
        final filtered = {
          for (final check in FollowupEvidenceCheck.values) check: _Outcome(),
        };
        final byGroup =
            <String, ({_Outcome first, _Outcome follow, _Outcome checked})>{};
        for (final row in cases) {
          final id = row['id'] as String;
          final thread = await agent.createThread(
            kind: AgentThreadKind.general,
          );
          final target = absent ? null : '$id-target';
          final groupName = row['group'] as String?;
          final group = groupName == null
              ? null
              : byGroup.putIfAbsent(
                  groupName,
                  () => (
                    first: _Outcome(),
                    follow: _Outcome(),
                    checked: _Outcome(),
                  ),
                );

          Future<AgentMessage> ask(String text, {String? clueFor}) async {
            final userId = await agent.send(thread.id, text, clueFor: clueFor);
            final replyId = await agent.answerLocally(userId);
            return (await agent.messages(
              thread.id,
            )).singleWhere((item) => item.id == replyId);
          }

          final question = row[absent ? 'absent' : 'question'] as String;
          final clue = row[absent ? 'absentClue' : 'clue'] as String;
          final first = await ask(question);
          final context = jsonDecode(first.contextJson) as Map<String, dynamic>;
          initial.add(first, context, target);
          group?.first.add(first, context, target);
          if (!_canFollow(context)) continue;
          final second = await ask(clue, clueFor: first.id);
          final detail = jsonDecode(second.contextJson) as Map<String, dynamic>;
          refined.add(second, detail, target);
          group?.follow.add(second, detail, target);
          if (scoreMatrix != null) {
            // Only filter the application's existing suggestions. An exact
            // verification from the application is outside this experiment.
            final candidates = [
              for (final citation in second.citations)
                (
                  sourceId: citation.sourceId,
                  original: score(question, citation.excerpt),
                  withClue: score('$question\n$clue', citation.excerpt),
                ),
            ];
            for (final MapEntry(key: check, value: output)
                in filtered.entries) {
              final sources = {
                for (final candidate in candidates)
                  if (detail['verifiedMemory'] != null ||
                      supportsFollowupLead(
                        original: candidate.original,
                        withClue: candidate.withClue,
                        check: check,
                      ))
                    candidate.sourceId,
              };
              output.addSources(sources, target);
              if (check == FollowupEvidenceCheck.withClue) {
                group?.checked.addSources(sources, target);
              }
            }
          }
          if (detail['verifiedMemory'] != null) {
            expect(second.citations.map((item) => item.sourceId), [target]);
          }
          debugPrint(
            '$id ${absent ? "absent" : "positive"} origins '
            '${first.citations.map((item) => item.sourceId).join(",")} -> '
            '${second.citations.map((item) => item.sourceId).join(",")}',
          );
        }
        expect(refined.total, initial.offered);
        expect(refined.offered, 0, reason: 'Only one clue per conversation');
        if (absent) {
          expect(initial.verified + refined.verified, 0);
        }
        debugPrint(
          '${absent ? "absent" : "positive"} first: $initial | '
          'follow-up: $refined | no follow-up button: ${cases.length - initial.offered}',
        );
        if (scoreMatrix != null) {
          for (final MapEntry(key: check, value: result) in filtered.entries) {
            expect(result.total, refined.total);
            debugPrint(
              '${absent ? "absent" : "positive"} MiniLM ${check.name}: $result',
            );
          }
        }
        for (final MapEntry(key: group, value: result) in byGroup.entries) {
          final label = absent ? 'absent' : 'positive';
          debugPrint(
            '$label $group first: ${result.first} | follow-up: ${result.follow}'
            '${scoreMatrix == null ? "" : " | MiniLM withClue: ${result.checked}"}',
          );
        }
      }
      expect(encoderCalls, greaterThan(0));
    },
    skip: path == null ? 'Set TIANLAI_SEMANTIC_FOLLOWUP_VECTORS.' : false,
  );
}
