import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_memory_governance.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repo;
  late AgentRuntime runtime;
  late AgentMemoryGovernance governance;

  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    runtime = repo.agent;
    governance = AgentMemoryGovernance(runtime);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'tianlai-memory-governance-',
    );
    await open();
    await AgentMemoryGovernance.createSchema(repo.database);
  });

  tearDown(() async {
    await repo.close();
    await directory.delete(recursive: true);
  });

  Future<void> save(String id) => repo.save(
    RecordDraft(
      id: 'draft-$id',
      scope: 'fixture-$id',
      entryId: id,
      kind: DraftKind.create,
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime(2026, 12, 1),
      title: id,
      body: '隔离测试素材',
      allowAi: true,
    ),
  );

  Future<String> propose(String source, String text) =>
      runtime.proposeMemory(sourceId: source, text: text);

  Future<String> confirm(String source, String text) async {
    final id = await propose(source, text);
    await runtime.confirmMemory(id);
    return id;
  }

  Future<List<CompanionMemory>> active() =>
      CompanionMemoryStore(repo.database).list(forModel: true);

  Future<AgentMemoryProposalStatus> status(String id) async =>
      (await runtime.memoryProposals()).singleWhere((p) => p.id == id).status;

  test('确认前改写按最终内容核对，冲突先留待本人处理', () async {
    await save('a');
    await save('b');
    final original = await confirm('a', '我喜欢喝咖啡');
    final change = await propose('b', '准备整理书架');
    expect(
      await runtime.confirmMemoryIfConsistent(change, editedText: ' 我不喜欢喝咖啡。 '),
      isFalse,
    );
    expect((await active()).single.id, original);
    expect(await status(change), AgentMemoryProposalStatus.pending);
    final conflict = (await governance.openConflicts()).single;
    expect(conflict.existingMemoryId, original);
    expect(
      (await runtime.memoryProposals()).singleWhere((p) => p.id == change).text,
      '我不喜欢喝咖啡。',
    );
    await governance.resolveConflict(
      conflict.id,
      resolution: MemoryConflictResolution.replaceWithNew,
    );
    expect((await active()).single.text, '我不喜欢喝咖啡。');
  });

  test('并发确认相互矛盾的提议只允许一条直接生效', () async {
    await save('a');
    await save('b');
    final yes = await propose('a', '我喜欢骑自行车');
    final no = await propose('b', '我不喜欢骑自行车');
    final results = await Future.wait([
      runtime.confirmMemoryIfConsistent(yes),
      runtime.confirmMemoryIfConsistent(no),
    ]);
    expect(results, unorderedEquals([true, false]));
    expect(await active(), hasLength(1));
    expect(await governance.openConflicts(), hasLength(1));
  });

  test('幂等建表及检测；保留旧记忆不触碰原件，拒绝的提议可重新检测', () async {
    await AgentMemoryGovernance.createSchema(repo.database);
    await save('old');
    await save('new');
    final old = await confirm('old', '我喜欢喝咖啡。');
    final proposal = await propose('new', '本人不喜欢喝咖啡');
    Future<List<AgentMemoryConflict>> detect() => governance.detectConflicts(
      proposalId: proposal,
      text: '本人不喜欢喝咖啡',
      category: AgentMemoryCategory.preference,
      topicKey: ' Coffee ',
    );
    final results = await Future.wait([detect(), detect()]);
    final conflict = results.first.single;
    expect(results.last.single.id, conflict.id);
    expect(conflict.reason, contains('否定'));
    expect(conflict.existingMemoryId, old);
    expect(conflict.topicKey, 'coffee');
    expect((await governance.openConflicts()).single.id, conflict.id);
    expect(await governance.metadataFor(proposal), isNull);

    await governance.resolveConflict(
      conflict.id,
      resolution: MemoryConflictResolution.keepExisting,
    );
    expect(await status(proposal), AgentMemoryProposalStatus.rejected);
    expect((await active()).single.id, old);
    expect(await governance.openConflicts(), isEmpty);
    await runtime.restoreMemoryProposal(proposal);
    expect((await detect()).single.id, conflict.id);
  });

  test('重复、作息与结构化主题冲突；替换保留旧历史并允许常规撤回', () async {
    await save('old');
    await save('candidate');
    await save('new');
    final old = await confirm('old', '我习惯早起。');
    final duplicate = await propose('candidate', '我习惯早起');
    expect(
      (await governance.detectConflicts(
        proposalId: duplicate,
        text: '我习惯早起',
      )).single.reason,
      contains('重复'),
    );
    final late = await propose('new', '我经常晚睡');
    final conflict = (await governance.detectConflicts(
      proposalId: late,
      text: '我经常晚睡',
      category: AgentMemoryCategory.habit,
      topicKey: '作息',
    )).single;
    expect(conflict.reason, contains('作息'));
    await repo.close();
    await open();
    await governance.resolveConflict(
      conflict.id,
      resolution: MemoryConflictResolution.replaceWithNew,
    );
    expect(await status(late), AgentMemoryProposalStatus.confirmed);
    expect((await active()).single.id, late);
    final history = await CompanionMemoryStore(repo.database).list();
    expect(history.singleWhere((m) => m.id == old).enabled, isFalse);
    final metadata = (await governance.metadataFor(late))!;
    expect(metadata.category, AgentMemoryCategory.habit);
    expect(metadata.confidence, 1.0);
    expect(metadata.topicKey, '作息');
    final changed = await propose('candidate', '睡眠通常在凌晨三点结束');
    expect(
      (await governance.detectConflicts(
        proposalId: changed,
        text: '睡眠通常在凌晨三点结束',
        topicKey: '作息',
      )).single.existingMemoryId,
      late,
    );
    await runtime.withdrawMemory(late);
    expect(await active(), isEmpty);
  });

  test('撤回新提议来源后确认失败，已尝试的停用随事务回滚', () async {
    await save('old');
    await save('new');
    final old = await confirm('old', '我喜欢绿茶');
    final proposal = await propose('new', '我不喜欢绿茶');
    final conflict = (await governance.detectConflicts(
      proposalId: proposal,
      text: '我不喜欢绿茶',
    )).single;
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['new'],
    );
    await expectLater(
      governance.resolveConflict(
        conflict.id,
        resolution: MemoryConflictResolution.replaceWithNew,
      ),
      throwsA(isA<RecordConflict>()),
    );
    expect((await active()).single.id, old);
    expect(await status(proposal), AgentMemoryProposalStatus.pending);
    expect(await governance.metadataFor(proposal), isNull);
    expect(
      (await repo.database.query('agent_memory_conflicts')).single['status'],
      'open',
    );
  });

  test('合并文本非空；跨来源合并后撤回旧来源会停用整条合并链', () async {
    await save('original');
    await save('second');
    await save('third');
    await confirm('original', '我喜欢甜豆浆');
    final second = await propose('second', '我不喜欢甜豆浆');
    final a = (await governance.detectConflicts(
      proposalId: second,
      text: '我不喜欢甜豆浆',
    )).single;
    await expectLater(
      governance.resolveConflict(
        a.id,
        resolution: MemoryConflictResolution.merge,
        mergedText: '  ',
      ),
      throwsA(isA<RecordConflict>()),
    );
    await governance.resolveConflict(
      a.id,
      resolution: MemoryConflictResolution.merge,
      mergedText: ' 我喜欢少糖豆浆 ',
      category: AgentMemoryCategory.preference,
    );
    expect((await active()).single.text, '我喜欢少糖豆浆');
    expect(
      (await governance.metadataFor(second))!.category,
      AgentMemoryCategory.preference,
    );
    final third = await propose('third', '我不喜欢少糖豆浆');
    final b = (await governance.detectConflicts(
      proposalId: third,
      text: '我不喜欢少糖豆浆',
    )).single;
    await governance.resolveConflict(
      b.id,
      resolution: MemoryConflictResolution.merge,
      mergedText: '我改喝无糖豆浆',
    );
    expect((await active()).single.id, third);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['original'],
    );
    expect(await active(), isEmpty);
    expect((await CompanionMemoryStore(repo.database).list()).length, 3);
    await repo.database.update(
      'entries',
      {'allow_ai': 1},
      where: 'id = ?',
      whereArgs: ['original'],
    );
    expect(await active(), isEmpty);
  });

  test('冲突检测不读取已撤回授权的旧记忆', () async {
    await save('private');
    await save('public');
    await confirm('private', '我喜欢游泳');
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['private'],
    );
    final proposal = await propose('public', '我不喜欢游泳');
    expect(
      await governance.detectConflicts(proposalId: proposal, text: '我不喜欢游泳'),
      isEmpty,
    );
  });
}
