import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import '../tool/semantic/structured_evidence.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;

  setUp(() async {
    final folder = await Directory.systemTemp.createTemp(
      'structured-evidence-',
    );
    addTearDown(() => folder.delete(recursive: true));
    repo = await RecordRepository.open(
      '${folder.path}/notes.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
  });

  Future<MemorySource> save(String id, String body, {String? parent}) async {
    await repo.save(
      RecordDraft(
        id: 'draft-$id',
        scope: 'structured-$id',
        entryId: id,
        kind: parent == null ? DraftKind.create : DraftKind.append,
        targetId: parent,
        baseRevision: null,
        occurredAt: DateTime(2026, 5, 9),
        title: '合成笔记',
        body: body,
        allowAi: true,
      ),
    );
    return CompanionMemoryStore.sourceOn(repo.database, id);
  }

  Map<String, Object?> proposed(
    MemorySource source,
    String body,
    String quote,
  ) {
    final start = body.indexOf(quote);
    return {
      'requestId': 'current',
      'sourceId': source.id,
      'revision': source.revision,
      'parentRevision': source.parentRevision,
      'start': start,
      'end': start + quote.length,
      'quote': quote,
      'conclusion': 'supports',
    };
  }

  Future<EvidenceResult> check(Map<String, Object?> json, MemorySource scope) =>
      checkEvidenceClaim(
        repo.database,
        requestId: 'current',
        inScope: {scope},
        claim: parseEvidenceClaim(json)!,
      );

  test('逐字引用绑定本次请求和来源；同一片段无法在别处冒用', () async {
    const body = '演出集合在前门。下次集合地还没公布。';
    final source = await save('scope', body);
    final other = await save('other', body);
    final claim = proposed(source, body, '前门');
    expect(await check(claim, source), (
      status: EvidenceStatus.leadOnly,
      literalQuote: '前门',
    ));
    expect(
      (await check({...claim, 'requestId': 'previous'}, source)).status,
      EvidenceStatus.outsideScope,
    );
    expect(
      (await check({...claim, 'sourceId': other.id}, source)).status,
      EvidenceStatus.outsideScope,
    );
    for (final altered in [
      {...claim, 'quote': '后门'},
      {...claim, 'start': 0, 'end': 2},
      {...claim, 'end': body.length + 1},
    ]) {
      expect(await check(altered, source), (
        status: EvidenceStatus.invalidSpan,
        literalQuote: null,
      ));
    }
    expect(parseEvidenceClaim({...claim, 'conclusion': 'verified'}), isNull);
    expect(parseEvidenceClaim({...claim, 'start': '4'}), isNull);
    expect(parseEvidenceClaim({...claim, 'parentRevision': '1'}), isNull);
  });

  test('UTF-16 跨度保留表情字符，截断代理对无效', () async {
    const body = '旧标记🎵在封面。';
    final source = await save('unicode', body);
    final claim = proposed(source, body, '🎵');
    expect((await check(claim, source)).literalQuote, '🎵');
    final start = claim['start'] as int;
    final truncated = {
      ...claim,
      'end': start + 1,
      'quote': body.substring(start, start + 1),
    };
    expect((await check(truncated, source)).status, EvidenceStatus.invalidSpan);
  });

  test('父记录撤权和版本变化后，即使引用仍在正文也不返回', () async {
    await save('parent', '父记录。');
    const body = '关门前换了新电池。';
    final source = await save('child', body, parent: 'parent');
    final claim = proposed(source, body, '新电池');
    expect((await check(claim, source)).status, EvidenceStatus.leadOnly);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['parent'],
    );
    expect((await check(claim, source)).status, EvidenceStatus.unavailable);
    await repo.database.update(
      'entries',
      {'allow_ai': 1, 'revision': source.parentRevision! + 1},
      where: 'id=?',
      whereArgs: ['parent'],
    );
    expect((await check(claim, source)).status, EvidenceStatus.unavailable);
  });

  final replayFile = Platform.environment['TIANLAI_SEMANTIC_SPAN_REPLAY'];
  test(
    '用实际 MiniLM 分数验证原文可定位和事实可回答的差异',
    () async {
      final fixture =
          (jsonDecode(
                    await File(
                      'test/fixtures/semantic_holdout.json',
                    ).readAsString(),
                  )
                  as List)
              .cast<Map<String, dynamic>>();
      final replay =
          (jsonDecode(await File(replayFile!).readAsString()) as List)
              .cast<Map<String, dynamic>>();
      expect(replay.length, fixture.length * 2);
      final offered = [0, 0];
      final valid = [0, 0];
      for (final (i, row) in fixture.indexed) {
        final source = await save('source-$i', row['fact'] as String);
        for (final (side, field) in ['question', 'absent'].indexed) {
          final position = i * 2 + side;
          final entry = replay[position];
          expect(entry['question'], row[field]);
          final raw = (entry['claim'] as Map).cast<String, Object?>();
          final claim = parseEvidenceClaim(raw)!;
          expect(
            claim.conclusion,
            (entry['score'] as num) >= 0
                ? EvidenceConclusion.supports
                : EvidenceConclusion.insufficient,
          );
          final result = await checkEvidenceClaim(
            repo.database,
            requestId: 'request-$position',
            inScope: {source},
            claim: claim,
          );
          if (result.status == EvidenceStatus.leadOnly) {
            expect(result.literalQuote, row['fact']);
            offered[side]++;
            valid[side]++;
          } else {
            expect(result.status, EvidenceStatus.insufficient);
            expect(result.literalQuote, isNull);
            valid[side]++;
          }
        }
      }
      expect(valid, [fixture.length, fixture.length]);
      debugPrint('完整原文范围 $valid，MiniLM 正例与无答案组分别建议 $offered。');
    },
    skip: replayFile == null ? 'Set TIANLAI_SEMANTIC_SPAN_REPLAY.' : false,
  );
}
