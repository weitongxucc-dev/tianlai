import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  test('本机副本默认不带对话、任务或记忆，分开选取后还能预览和恢复', () async {
    final dir = await Directory.systemTemp.createTemp('backup-scope-');
    addTearDown(() => dir.delete(recursive: true));
    Future<RecordRepository> open(String name) async {
      final repo = await RecordRepository.open(
        '${dir.path}/$name/data.db',
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      return repo;
    }

    final source = await open('source');
    await source.save(
      RecordDraft(
        id: 'draft',
        scope: 'abc',
        entryId: 'seed',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 5, 6),
        title: '清晨',
        body: '湖边散步',
        allowAi: true,
      ),
    );
    const fact = '样本记忆茶杯', question = '样本对话白云', task = '样本任务整理';
    final thread = (await source.agent.generalThread()).id;
    await source.agent.send(thread, question);
    await source.agent.createTask(
      title: task,
      threadId: thread,
      steps: ['记录完成'],
    );
    await CompanionMemoryStore(source.database).confirm(
      await CompanionMemoryStore.sourceOn(source.database, 'seed'),
      fact,
    );
    for (final (index, pair) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ].indexed) {
      final (history, memories) = pair;
      final archive = File('${dir.path}/$index.zip');
      final store = LocalBackupStore(source);
      if (index == 0) {
        await store.exportTo(archive);
      } else {
        await store.exportTo(
          archive,
          includeHistory: history,
          includeMemories: memories,
        );
      }
      final data = utf8.decode(
        ZipDecoder()
            .decodeBytes(await archive.readAsBytes())
            .findFile('data.json')!
            .content,
      );
      expect(data.contains(question), history);
      expect(data.contains(task), history);
      expect(data.contains(fact), memories);
      expect(data.contains('湖边散步'), isTrue);
      final target = await open('target$index');
      final into = LocalBackupStore(target);
      final preview = await into.reviewImport(archive);
      expect(preview.summary, contains('待办和任务 ${history ? 1 : 0} 项'));
      expect(preview.summary, contains('陪伴记忆 ${memories ? 1 : 0} 条'));
      expect(await target.list(), isEmpty);
      expect((await into.importFrom(archive)).skipped, isFalse);
      expect(await target.list(), hasLength(1));
      expect(await target.agent.tasks(), hasLength(history ? 1 : 0));
      expect(
        await target.database.query('agent_messages'),
        hasLength(history ? 1 : 0),
      );
      expect(
        await target.database.query('companion_memories'),
        hasLength(memories ? 1 : 0),
      );
    }
  });
}
