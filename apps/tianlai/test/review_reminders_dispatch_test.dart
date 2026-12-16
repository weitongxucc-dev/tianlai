import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_scheduler.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final night = DateTime(2029, 12, 31, 23, 30);
  final morning = DateTime(2030, 1, 1, 9);
  final later = DateTime(2030, 1, 1, 14, 15);
  final batches = <List<dynamic>>[];
  late DateTime clock;
  late Directory directory;
  late RecordRepository repo;
  late FollowUpStore store;
  late AgentScheduler scheduler;
  late bool current;
  late bool reviews;
  Future<void> Function()? whileChecking;
  Future<void> Function()? whileSending;

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${directory.path}/reminders.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
    scheduler = AgentScheduler(repo.agent, now: () => clock);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reminder-windows-');
    addTearDown(() => directory.delete(recursive: true));
    clock = DateTime(2029, 12, 31, 19);
    current = true;
    reviews = false;
    batches.clear();
    whileChecking = null;
    whileSending = null;
    await open();
    addTearDown(() => repo.close());
    messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
      switch (call.method) {
        case 'status':
          await whileChecking?.call();
          return reviews ? 'on' : 'off';
        case 'background':
          batches.add(jsonDecode(call.arguments as String) as List);
          final pending = whileSending;
          whileSending = null;
          await pending?.call();
          return null;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(ReviewReminders.channel, null),
    );
  });

  Future<void> arm() => ReviewReminders.arm(
    scheduler,
    isCurrent: () => current,
    now: () => clock,
  );

  Future<void> save(DateTime due, {FollowUp? original, bool remind = true}) =>
      store.save(
        (title: '合成私密标题', at: due),
        source: '手动填写',
        original: original,
        remind: remind,
      );

  Map<String, Object> task(DateTime due) => {
    'task': true,
    'due': due.millisecondsSinceEpoch,
    'start': 22,
    'end': 9,
  };

  test('等待系统答复时改期，交给系统的只有新的提醒时间', () async {
    await save(night);
    final original = (await store.active()).single;
    whileChecking = () => save(later, original: original);
    await arm();
    expect(batches.single, [task(later)]);
  });

  for (final done in [true, false]) {
    test('等待系统答复时${done ? '完成' : '取消'}最后一条待办，清空旧提醒', () async {
      await save(night);
      final original = (await store.active()).single;
      whileChecking = () => store.finish(original, done: done);
      await arm();
      expect(batches.single, isEmpty);
    });
  }

  test('系统交接期间关掉提醒，替换已送出的旧清单', () async {
    await save(night);
    final original = (await store.active()).single;
    whileSending = () => save(night, original: original, remind: false);
    await arm();
    expect(batches, [
      [task(morning)],
      [],
    ]);
    expect((await store.active()).single.remind, isFalse);
  });

  test('界面已经回到前台时不再交接，资料无关改动不重复送出', () async {
    await save(night);
    whileChecking = () async {
      current = false;
    };
    await arm();
    expect(batches, isEmpty);
    current = true;
    whileChecking = null;
    whileSending = () async {
      repo.notifyChanged();
    };
    await arm();
    expect(batches.single, [task(morning)]);
  });

  test('跨年重启合并静默至同一时刻的待办，过时不补发，下一组仍保留', () async {
    await save(night);
    await save(DateTime(2030, 1, 1, 8, 59));
    await save(later);
    await save(DateTime(2030, 1, 1, 16), remind: false);
    await repo.close();
    await open();
    clock = DateTime(2030, 1, 1, 8, 50);
    await arm();
    expect(batches.single, [task(morning), task(later)]);
    clock = DateTime(2030, 1, 1, 9, 1);
    await arm();
    expect(batches.last, [task(later)]);
    expect((await store.active()).length, 4);
  });

  test('关闭待办时保留已启用的回顾，停用回顾后清空', () async {
    reviews = true;
    final plan = await scheduler.createSchedule(
      title: '合成回顾',
      cadence: AgentScheduleCadence.daily,
      hour: 20,
      minute: 0,
      toolName: 'list_active_memories',
    );
    await save(night);
    final original = (await store.active()).single;
    whileChecking = () => store.finish(original, done: true);
    await arm();
    expect(batches.single, [
      {
        'due': DateTime(2029, 12, 31, 20).millisecondsSinceEpoch,
        'start': 22,
        'end': 9,
      },
    ]);
    whileChecking = () => scheduler.setEnabled(plan, false);
    await arm();
    expect(batches.last, isEmpty);
  });
}
