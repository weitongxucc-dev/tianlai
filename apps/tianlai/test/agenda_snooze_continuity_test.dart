import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agenda_suggestion.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/companion/companion_controller.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late RecordRepository repo;
  late FollowUpStore store;
  late CompanionController home;
  late DateTime now;
  late FollowUp original;
  final due = DateTime(2029, 12, 31, 22);
  final until = DateTime(2030, 1, 1, 9);
  String key(FollowUp item) => agendaOverdueId(item.task.id, item.at!);

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${dir.path}/agenda.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
    home = CompanionController(repo, now: () => now);
  }

  Future<void> reopen() async {
    await repo.close();
    await open();
  }

  Future<void> create() =>
      store.save((title: '归还画册', at: due), source: '手动填写', remind: true);

  Future<FollowUp> change(
    FollowUp item,
    DateTime? at, {
    String? title,
    bool? remind,
  }) async {
    await store.save(
      (title: title ?? item.task.title, at: at),
      source: item.source,
      remind: remind,
      original: item,
    );
    return (await store.active()).singleWhere((t) => t.task.id == item.task.id);
  }

  setUp(() async {
    now = DateTime(2029, 12, 31, 23, 45);
    dir = await Directory.systemTemp.createTemp('agenda-snooze-');
    addTearDown(() => dir.delete(recursive: true));
    await open();
    addTearDown(() => repo.close());
    await create();
    original = (await store.active()).single;
  });

  test('跨年改期再改回，旧延后不会恢复，同名同时间的另一项不受影响', () async {
    await create();
    final other = (await store.active()).singleWhere(
      (t) => t.task.id != original.task.id,
    );
    await home.snoozeOverdueSuggestion(original, until);
    await home.snoozeOverdueSuggestion(other, until);
    final later = await change(original, DateTime(2030, 1, 2, 10));
    now = DateTime(2030, 1, 1, 8);
    await reopen();
    final restored = await change(later, due);
    final state = await home.loadHome();
    expect(state.snoozedOverdue, {key(other): until});
    expect(restored.remind, isTrue);
    final tasks = await store.active();
    final choice = chooseAgendaSuggestion(
      now,
      [
        for (final item in tasks)
          (
            title: item.task.title,
            at: item.at!,
            source: item.source,
            end: null,
          ),
      ],
      (
        memories: [],
        weather: null,
        records: 0,
        completed: 0,
        dismiss: () async {},
        write: () {},
      ),
      overdueIds: {for (final (i, item) in tasks.indexed) i: key(item)},
      snoozedOverdue: state.snoozedOverdue,
    );
    expect(choice?.overdueId, key(restored));
  });

  test('改回原时刻后旧页面不能延后、停止或撤销新版建议', () async {
    final later = await change(original, until);
    final restored = await change(later, due);
    await home.snoozeOverdueSuggestion(restored, until);
    final conflict = throwsA(isA<RecordConflict>());
    await expectLater(
      home.snoozeOverdueSuggestion(
        original,
        until.add(const Duration(hours: 1)),
      ),
      conflict,
    );
    await expectLater(home.stopOverdueSuggestion(original), conflict);
    await expectLater(home.resumeOverdueSuggestion(original, until), conflict);
    final state = await home.loadHome();
    expect(state.snoozedOverdue, {key(restored): until});
    expect(state.stoppedOverdue, isEmpty);
    await home.resumeOverdueSuggestion(restored, until);
    expect((await home.loadHome()).snoozedOverdue, isEmpty);
  });

  test('只改标题或提醒开关时保留原延后，到点自然恢复', () async {
    await home.snoozeOverdueSuggestion(original, until);
    final renamed = await change(original, due, title: '归还合订本');
    final muted = await change(renamed, due, remind: false);
    now = DateTime(2030, 1, 1, 8, 59);
    await reopen();
    expect((await home.loadHome()).snoozedOverdue, {key(muted): until});
    now = until;
    expect((await home.loadHome()).snoozedOverdue, isEmpty);
    expect((await store.active()).single.remind, isFalse);
  });

  test('单项停止与延后互斥，移除时间再重新安排时取消旧停止', () async {
    await home.snoozeOverdueSuggestion(original, until);
    await home.stopOverdueSuggestion(original);
    final state = await home.loadHome();
    expect(state.snoozedOverdue, isEmpty);
    expect(state.stoppedOverdue, {key(original)});
    await expectLater(
      home.snoozeOverdueSuggestion(original, until),
      throwsA(isA<RecordConflict>()),
    );
    final untimed = await change(original, null);
    await change(untimed, due);
    expect((await home.loadHome()).stoppedOverdue, isEmpty);
  });

  for (final done in [true, false]) {
    test('${done ? '完成' : '取消'}和延后并发，重开后没有旧建议或残留状态', () async {
      await Future.wait([
        home
            .snoozeOverdueSuggestion(original, until)
            .onError<RecordConflict>((_, _) {}),
        store.finish(original, done: done),
      ]);
      now = DateTime(2030, 1, 1, 8);
      await reopen();
      expect(await store.active(), isEmpty);
      final state = await home.loadHome();
      expect(state.snoozedOverdue, isEmpty);
      expect(state.stoppedOverdue, isEmpty);
      await expectLater(
        home.stopOverdueSuggestion(original),
        throwsA(isA<RecordConflict>()),
      );
      await expectLater(
        home.snoozeOverdueSuggestion(original, until),
        throwsA(isA<RecordConflict>()),
      );
    });
  }

  test('事务写入失败时待办和延后一起保留', () async {
    await home.snoozeOverdueSuggestion(original, until);
    await repo.database.execute(
      '''CREATE TRIGGER block_finish BEFORE UPDATE ON agent_task_steps
      BEGIN SELECT RAISE(ABORT, 'fixture'); END''',
    );
    await expectLater(
      store.finish(original, done: true),
      throwsA(isA<DatabaseException>()),
    );
    expect((await store.active()).single.at, due);
    expect((await home.loadHome()).snoozedOverdue, {key(original): until});
  });
}
