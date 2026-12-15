import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  test('相同事实使用原词和换说法各问一次，单独报告召回与耗时', () async {
    final dir = await Directory.systemTemp.createTemp(
      'tianlai-recall-baseline-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final repo = await RecordRepository.open(
      path.join(dir.path, 'synthetic.db'),
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    await repo.save(
      RecordDraft(
        id: 'seed',
        scope: 'synthetic',
        entryId: 'source',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 1, 1),
        title: '样本',
        body: '合成记录',
        allowAi: true,
      ),
    );
    final store = CompanionMemoryStore(repo.database);
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'source');
    const pairs = [
      ('通勤时乘地铁到公司。', '通勤怎么去公司？', '平时上班坐什么车？'),
      ('家门钥匙放在玄关蓝碗里。', '家门钥匙放在哪里？', '开门用的那串东西搁哪儿了？'),
      ('早餐喜欢小米粥。', '早餐喜欢吃什么？', '早上第一顿爱吃啥？'),
      ('周末通常去郊外徒步。', '周末去哪里徒步？', '双休日我一般去哪儿走走？'),
      ('夜间阅读用暖色灯。', '夜间阅读用什么灯？', '晚上看书开什么颜色的灯？'),
      ('雨伞收在阳台藤篮。', '雨伞收在哪里？', '下雨用的伞搁哪儿了？'),
      ('外婆生日是五月六日。', '外婆生日是哪天？', '姥姥哪一天过生日？'),
      ('搬家后住在荷塘里。', '搬家后住在哪里？', '现在的住址是什么？'),
    ];
    for (final (fact, _, _) in pairs) {
      await store.confirm(source, fact);
    }
    Future<void> measure(int count) async {
      await store.forQuestion('预热');
      final watch = Stopwatch();
      final hits = [0, 0];
      final missed = <int>[];
      for (final (index, (fact, direct, paraphrase)) in pairs.indexed) {
        for (final (i, question) in [direct, paraphrase].indexed) {
          watch.start();
          final selected = await store.forQuestion(question);
          watch.stop();
          expect(selected.length, lessThanOrEqualTo(5));
          if (selected.any((m) => m.text == fact)) {
            hits[i]++;
          } else if (i == 1) {
            missed.add(index + 1);
          }
        }
      }
      debugPrint(
        'baseline n=$count 原词=${hits[0]}/8 换说法=${hits[1]}/8 未命中题号=$missed 均值=${(watch.elapsedMicroseconds / 16000).toStringAsFixed(2)}ms',
      );
      expect(hits.first, pairs.length);
    }

    await measure(pairs.length);
    // Synthetic distractors, not a representative user distribution.
    final batch = repo.database.batch();
    for (var i = pairs.length; i < 1000; i++) {
      batch.insert('companion_memories', {
        'id': 'd$i',
        'source_id': source.id,
        'source_revision': source.revision,
        'parent_revision': source.parentRevision,
        'text': '编号 $i 的植物标本装进纸袋',
        'enabled': 1,
        'revision': 1,
        'updated_at': i,
      });
    }
    await batch.commit(noResult: true);
    await measure(1000);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: [source.id],
    );
    for (final (_, question, _) in pairs) {
      expect(await store.forQuestion(question), isEmpty);
    }
  });
}
