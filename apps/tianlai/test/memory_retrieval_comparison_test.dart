import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/memory_evidence.dart';
import 'package:tianlai/companion/memory_ranker.dart';
import 'package:tianlai/records/record_repository.dart';

import 'companion_test_support.dart';
import 'fixtures/memory_paraphrases.dart';
import 'fixtures/personal_memory_cases.dart';

// Opt in with TIANLAI_MARIAN=1 only on a host with these cached revisions,
// Python, numpy, sentencepiece and safetensors. No downloads or model service.
// Marian is an EN→ZH translation model. Its shared *token embeddings* are
// real trained weights, but the pooling below is not a trained sentence encoder.
const _localEvaluation = r'''
import json, sys
from pathlib import Path
import numpy as np, sentencepiece as sp
from safetensors import safe_open

root = Path.home()/'.cache/huggingface/hub/models--Helsinki-NLP--opus-mt-en-zh/snapshots'
tokenizer = root/'408d9bc410a388e1d9aef112a2daba955b945255'
weights = root/'68e1208cb5c05563fa24b83785b660c65ba7b047/model.safetensors'
pieces = sp.SentencePieceProcessor(model_file=str(tokenizer/'target.spm'))
vocab = json.loads((tokenizer/'vocab.json').read_text(encoding='utf8'))
with safe_open(weights, framework='np') as model:
    table = model.get_tensor('model.shared.weight')
assert table.shape == (65001,512)
docs, queries = json.load(sys.stdin)
def tokens(text):
    return [vocab[s] for s in pieces.encode(text,out_type=str)
            if s in vocab and any(c.isalnum() for c in s)]
def unit(x):
    return x / np.maximum(np.linalg.norm(x,axis=-1,keepdims=True),1e-9)
# Estimate frequency and common direction using only this candidate pool.
ids = [tokens(text) for text in docs]
df = np.zeros(len(table))
for row in ids:
    df[list(set(row))] += 1
idf = np.log((1+len(docs))/(df+1))+1
def pool(row):
    if not row: return np.zeros(512)
    return np.average(unit(table[row]),axis=0,weights=idf[row])
vectors = np.stack([pool(row) for row in ids])
center = vectors.mean(axis=0)
vectors = unit(vectors-center)
out = []
for question in queries:
    row = tokens(question)
    if not row:
        out.append([])
        continue
    cosine = vectors @ unit(pool(row)-center)
    # Fixed exploratory cutoff, never calibrated on the held-out questions.
    out.append([int(i) for i in np.argsort(-cosine,kind='stable')[:5] if cosine[i]>=0.35])
print(json.dumps(out))
''';

typedef _Ranking = ({List<int> ids, List<int>? gated});

Future<List<_Ranking>> _localRanks(
  List<String> docs,
  List<String> questions, {
  bool bge = false,
}) async {
  final child = await Process.start('python', [
    '-I',
    '-B',
    '-X',
    'utf8',
    if (bge) 'test/fixtures/evaluate_bge.py' else ...['-c', _localEvaluation],
  ]);
  final output = child.stdout.transform(utf8.decoder).join();
  final errors = child.stderr.transform(utf8.decoder).join();
  child.stdin.add(utf8.encode(jsonEncode([docs, questions])));
  await child.stdin.close();
  expect(await child.exitCode, 0, reason: await errors);
  final decoded = jsonDecode(await output);
  if (bge) {
    final report = decoded as Map<String, dynamic>;
    final rows = report.remove('ranks') as List;
    expect(rows, hasLength(questions.length));
    debugPrint('BGE CPU n=${docs.length} $report');
    // Return both raw and thresholded lists from the exact same forward pass.
    return [
      for (final row in rows.cast<List>())
        (
          ids: [for (final pair in row) pair[0] as int],
          gated: [
            for (final pair in row)
              if (pair[1] >= 0.60) pair[0] as int,
          ],
        ),
    ];
  }
  final rankings = (decoded as List).cast<List>();
  expect(rankings, hasLength(questions.length));
  return [
    for (final ranking in rankings) (ids: ranking.cast<int>(), gated: null),
  ];
}

typedef _Probe = ({String group, String question, String? fact});

class _Score {
  int total = 0;
  int top1 = 0;
  int top5 = 0;
  int empty = 0;
  final misses = <int>[];

  void record(String? fact, List<String> matches) {
    total++;
    if (matches.isEmpty) empty++;
    if (fact == null) {
      if (matches.isNotEmpty) misses.add(total);
      return;
    }
    if (matches.firstOrNull == fact) top1++;
    if (matches.contains(fact)) {
      top5++;
    } else {
      misses.add(total);
    }
  }

  String summary(bool negative) => negative
      ? '误召回=${total - empty}/$total 误召题号=$misses'
      : '首条=$top1/$total 前五=$top5/$total 空=$empty 漏题=$misses';
}

Future<void> _compare(List<String> facts, List<_Probe> probes) async {
  final repo = await RecordRepository.open(
    inMemoryDatabasePath,
    factory: databaseFactoryFfiNoIsolate,
  );
  addTearDown(repo.close);
  final db = repo.database;
  final store = CompanionMemoryStore(db);
  // One source per fact, deterministic recency. Distractors are newest.
  await db.transaction((txn) async {
    for (final (i, text) in facts.indexed) {
      final id = 'source-$i';
      await txn.insert('entries', {
        'id': id,
        'created_at': i,
        'occurred_at': i,
        'updated_at': i,
        'revision': 1,
        'title': id,
        'body': text,
        'for_xiaotong': 0,
        'allow_ai': 1,
      });
      await CompanionMemoryStore.confirmOn(
        database: txn,
        source: await CompanionMemoryStore.sourceOn(txn, id),
        text: text,
        newId: 'fact-$i',
      );
      await txn.update(
        'companion_memories',
        {'updated_at': i},
        where: 'id=?',
        whereArgs: ['fact-$i'],
      );
    }
  });
  // Highly relevant decoys must be excluded before the index or the
  // local embedding process can see them, even when their source version
  // hasn't changed.
  for (final id in ['revoked', 'stopped', 'expired', 'pending']) {
    final text = '${probes.first.question} · $id';
    await insertRecord(repo, id: id, body: text, createdAt: DateTime(2026));
    if (id == 'pending') {
      await repo.agent.proposeMemory(sourceId: id, text: text);
      continue;
    }
    await store.confirm(
      await CompanionMemoryStore.sourceOn(db, id),
      text,
      expiresAt: id == 'expired' ? DateTime(2000) : null,
    );
  }
  await db.update(
    'entries',
    {'allow_ai': 0},
    where: 'id=?',
    whereArgs: ['revoked'],
  );
  await store.stop((await store.list(entryId: 'stopped')).single);
  final candidates = await store.list(forModel: true);
  final docs = [for (final m in candidates) m.text];
  expect(docs, facts.reversed.toList());
  expect(docs.toSet(), hasLength(docs.length));
  final terms = CompanionMemoryStore.retrievalTerms;
  final ranker = MemoryRanker(docs.map(terms).toList());
  final questions = probes.map((p) => p.question).toList();
  final bge = Platform.environment.containsKey('TIANLAI_BGE_DIR')
      ? await _localRanks(docs, questions, bge: true)
      : null;
  final local = Platform.environment['TIANLAI_MARIAN'] == '1'
      ? await _localRanks(docs, questions)
      : null;
  if (bge == null) debugPrint('未指定本地 BGE 目录 (TIANLAI_BGE_DIR)。');
  if (local == null) debugPrint('未启用本地 Marian 词向量实验 (TIANLAI_MARIAN=1)。');
  final scores = <String, Map<String, _Score>>{};
  for (final (i, probe) in probes.indexed) {
    final original = await store.forQuestion(probe.question);
    final lexical = ranker.bm25(terms(probe.question));
    final gated = bge?[i].gated;
    // Evaluate the decision independently of the conversation's intent
    // detector. Each question has already entered the recall flow here.
    List<int> supported(Iterable<CompanionMemory> rows) {
      final decision = assessMemoryEvidence(
        probe.question,
        rows,
        recallRequested: true,
      );
      return [if (decision.match case final m?) docs.indexOf(m.text)];
    }

    final runs = {
      '原算法': [for (final m in original) docs.indexOf(m.text)],
      '原算法+核对': supported(original),
      'BM25': lexical,
      if (bge != null && gated != null) ...{
        'BGE原始': bge[i].ids,
        'BGE+核对': supported(bge[i].ids.map((id) => candidates[id])),
        'BGE0.60': gated,
        'BM25+BGE0.60': MemoryRanker.fuse(lexical, gated),
      },
      if (local != null) ...{
        'Marian': local[i].ids,
        'BM25+Marian': MemoryRanker.fuse(lexical, local[i].ids),
      },
    };
    for (final run in runs.entries) {
      expect(run.value.length, lessThanOrEqualTo(5));
      expect(run.value.toSet(), hasLength(run.value.length));
      final matches = [for (final id in run.value) docs[id]];
      final groups = scores.putIfAbsent(run.key, () => {});
      for (final group in [
        probe.group,
        if (memoryParaphrases.containsKey(probe.group)) '改写总计',
      ]) {
        groups.putIfAbsent(group, _Score.new).record(probe.fact, matches);
      }
    }
  }
  for (final method in scores.entries) {
    for (final group in method.value.entries) {
      debugPrint(
        'n=${facts.length} ${method.key} ${group.key} ${group.value.summary(group.key.startsWith('无答案'))}',
      );
    }
  }
  if (scores['原算法']!.containsKey('改写总计')) {
    for (final groups in scores.values) {
      expect(groups['改写总计']!.total, 100);
    }
  } else {
    expect(scores['原算法']!['既有30问']!.top5, greaterThanOrEqualTo(27));
  }
}

void main() {
  sqfliteFfiInit();
  test(
    '同一合格候选集对照，分组题号从 1 开始，空结果和误召回单独计数',
    () async {
      final cases = memoryParaphrases.values.expand((items) => items).toList();
      expect(cases, hasLength(100));
      expect(memoryDistractors, hasLength(40));
      final probes = <_Probe>[
        for (final (fact, direct, _) in cases)
          (group: '原词', question: direct, fact: fact),
        for (final group in memoryParaphrases.entries)
          for (final (fact, _, question) in group.value)
            (group: group.key, question: question, fact: fact),
        for (final (i, question) in unrelatedQuestions.indexed)
          (group: i < 10 ? '无答案·无关' : '无答案·相近', question: question, fact: null),
      ];
      expect(probes.map((p) => p.question).toSet(), hasLength(220));
      await _compare([
        for (final row in cases) row.$1,
        ...memoryDistractors,
      ], probes);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
  test('复用原 30 题及其干扰项，独立量化效果', () async {
    await _compare(
      [
        for (final (_, fact) in personalMemoryCases) fact,
        ...personalMemoryDistractors,
      ],
      [
        for (final (question, fact) in personalMemoryCases)
          (group: '既有30问', question: question, fact: fact),
      ],
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
