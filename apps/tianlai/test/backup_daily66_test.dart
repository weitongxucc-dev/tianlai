import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import 'local_backup_test.dart' show recordDraft, writeWav;

void main() {
  sqfliteFfiInit();
  test('重选已导入的副本只补回缺失照片，保留次日补充、任务进度和同名文件', () async {
    final dir = await Directory.systemTemp.createTemp('backup-daily66-');
    addTearDown(() => dir.delete(recursive: true));
    Future<RecordRepository> open(String folder) => RecordRepository.open(
      path.join(dir.path, folder, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    var repo = await open('first');
    addTearDown(() => repo.close());
    final media = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final original = await File(
      path.join(media.path, 'iris.png'),
    ).writeAsBytes(png);
    await repo.attachments.registerCopied(
      id: 'iris',
      filePath: original.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '花.png',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    final note = recordDraft(
      'first-note',
      'garden',
      body: '第一天开了一朵',
      attachmentIds: ['iris'],
    );
    await repo.save(note);
    final mealImage = await File(path.join(media.path, 'meal.png')).writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgCF0FAAFYAQDfZmccAAAAAElFTkSuQmCC',
      ),
    );
    await repo.attachments.registerCopied(
      id: 'meal',
      filePath: mealImage.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '早餐.png',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    final breakfast = await LifeStore.of(
      repo,
    ).addDiet(eatenAt: note.occurredAt, name: '花园早餐', mediaId: 'meal');
    await repo.recordings.create(
      'voice',
      recordDraft('draft', 'spoken', recordingIds: ['voice']),
    );
    await writeWav(
      File(
        path.join(repo.recordings.sessionPath('voice'), 'segment-000000.wav'),
      ),
    );
    await repo.recordings.reconcile('voice', processEnded: true);
    final task = await repo.agent.createTask(
      title: '核对花期',
      threadId: (await repo.agent.generalThread()).id,
      steps: ['看看昨天的照片'],
    );
    final first = File(path.join(dir.path, 'first.zip'));
    await LocalBackupStore(repo).exportTo(first, includeHistory: true);
    await repo.close();
    await Directory(
      path.join(dir.path, 'first'),
    ).rename(path.join(dir.path, 'offline'));
    expect(await original.exists(), isFalse);

    repo = await open('second');
    await repo.save(recordDraft('other-op', 'local', body: '这台设备原有的记录'));
    final store = LocalBackupStore(repo);
    expect((await store.reviewImport(first)).summary, contains('待办和任务 1 项'));
    expect((await store.importFrom(first)).skipped, isFalse);
    await repo.close();
    repo = await open('second');
    final dayTwo = LocalBackupStore(repo);
    final image = File(
      (await repo.attachments.forEntry(note.entryId)).single.path,
    );
    expect(await image.readAsBytes(), png);
    // 更换饮食照片后，旧副本只应补回目前仍在使用的照片。
    final life = LifeStore.of(repo);
    final previous = File((await life.getDiet(breakfast.id)).media!.path);
    await life.updateDiet(breakfast.id, replacementMediaId: 'iris');
    await previous.rename(path.join(dir.path, 'retired.png'));
    final recording = (await repo.recordings.pending()).single;
    final cancelled = File(recording.segments.single.path);
    await repo.recordings.setStatus(recording.id, 'discarded');
    await cancelled.rename(path.join(dir.path, 'cancelled.wav'));
    await repo.agent.pauseTask(task);
    final tasks = await repo.database.query('agent_tasks');
    final addition = RecordDraft(
      id: 'second-note',
      scope: 'append:garden',
      kind: DraftKind.append,
      entryId: 'flower',
      targetId: note.entryId,
      baseRevision: null,
      occurredAt: note.occurredAt.add(const Duration(days: 1)),
      body: '又开了一朵',
    );
    await repo.save(addition);
    await image.rename(path.join(dir.path, 'disconnected.png'));
    final next = File(path.join(dir.path, 'second.zip'));
    await expectLater(
      dayTwo.exportTo(next, includeHistory: true),
      throwsA(isA<RecordConflict>()),
    );
    expect(await next.exists(), isFalse);
    final review = await dayTwo.reviewImport(first);
    expect(review.alreadyRestored, isFalse);
    expect(review.summary, contains('1 份'));
    expect(await image.exists(), isFalse);

    // 核对之后出现了同名但内容不同的文件，确认恢复也不能覆盖。
    final different = png.reversed.toList();
    await image.writeAsBytes(different);
    await expectLater(dayTwo.importFrom(first), throwsA(isA<RecordConflict>()));
    expect(await image.readAsBytes(), different);
    await image.rename(path.join(dir.path, 'unrelated.png'));
    expect((await dayTwo.importFrom(first)).skipped, isFalse);
    expect(await image.readAsBytes(), png);
    expect(await previous.exists(), isFalse);
    expect((await life.getDiet(breakfast.id)).media!.path, image.path);
    expect(await cancelled.exists(), isFalse);
    expect(await repo.recordings.pending(), isEmpty);
    expect((await dayTwo.reviewImport(first)).alreadyRestored, isTrue);
    expect((await dayTwo.importFrom(first)).skipped, isTrue);
    expect(await repo.database.query('backup_imports'), hasLength(1));
    expect(await repo.database.query('agent_tasks'), tasks);
    await dayTwo.exportTo(next, includeHistory: true);
    await repo.close();
    await Directory(
      path.join(dir.path, 'second'),
    ).rename(path.join(dir.path, 'offline2'));
    repo = await open('third');
    await LocalBackupStore(repo).importFrom(next);
    await repo.close();
    repo = await open('third');
    expect((await repo.get('local')).body, '这台设备原有的记录');
    expect((await repo.get('garden')).body, note.body);
    expect(await repo.database.query('recording_drafts'), isEmpty);
    expect((await repo.additions('garden')).single.body, addition.body);
    expect(await repo.database.query('agent_tasks'), tasks);
    final restored = (await repo.attachments.forEntry('garden')).single;
    expect(path.isWithin(repo.supportDirectory.path, restored.path), isTrue);
    expect(await File(restored.path).readAsBytes(), png);
    final meal = await LifeStore.of(repo).getDiet(breakfast.id);
    expect(meal.media!.path, restored.path);
    expect(
      await repo.database.query(
        'media_originals',
        where: 'id = ?',
        whereArgs: ['meal'],
      ),
      isEmpty,
    );
  });
}
