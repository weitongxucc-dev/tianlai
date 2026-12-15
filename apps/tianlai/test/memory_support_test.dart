import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../tool/semantic/memory_support.dart';

void main() {
  test('低覆盖候选被过滤，高覆盖候选保留', () async {
    final whole = Float32List.fromList([1, 0]);
    final similar = Float32List.fromList([0.6, 0.8]);
    const question = '到了合适的季节出门，我会到哪里观察迁徙的候鸟？';
    const fact = '观鸟在湿地';
    Future<bool> decide(Float32List parts) =>
        supportsMemoryLead(question, fact, (texts) async {
          expect(texts.length, inInclusiveRange(4, 16));
          expect(texts.toSet(), hasLength(texts.length));
          return [
            for (final text in texts)
              if (text == question)
                whole
              else if (text == fact)
                similar
              else
                parts,
          ];
        });
    expect(await decide(similar), isTrue);
    expect(await decide(Float32List.fromList([0.8, -0.6])), isFalse);
  });

  test('空白或无效向量无法通过筛选', () async {
    expect(
      await supportsMemoryLead(
        ' ',
        '内容',
        (_) async => throw StateError('empty'),
      ),
      isFalse,
    );
    expect(await supportsMemoryLead('问句', '内容', (_) async => []), isFalse);
    expect(
      await supportsMemoryLead(
        '问句',
        '内容',
        (_) async => [Float32List(2), Float32List(2)],
      ),
      isFalse,
    );
  });

  final replayPath = Platform.environment['TIANLAI_MEMORY_SUPPORT_REPLAY'];
  test(
    '用离线 BGE 向量验证 Dart 筛选与评测脚本的一致性',
    () async {
      final replay = jsonDecode(await File(replayPath!).readAsString()) as Map;
      final vectors = (replay['vectors'] as Map).map(
        (text, v) => MapEntry(
          text as String,
          Float32List.fromList((v as List).cast<double>()),
        ),
      );
      for (final row in replay['pairs'] as List) {
        expect(
          await supportsMemoryLead(row[2] as String, row[3] as String, (
            texts,
          ) async {
            expect(texts.length, lessThanOrEqualTo(16));
            return [for (final text in texts) vectors[text]!];
          }),
          row[4],
          reason: row[2] as String,
        );
      }
    },
    skip: replayPath == null
        ? 'Set TIANLAI_MEMORY_SUPPORT_REPLAY to the local JSON file.'
        : false,
  );
}
