import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  test('仅日期可以改期和清除，拒绝无效日期或同时选择时分', () async {
    final repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    final store = FollowUpStore(repo.agent);
    final draft = (title: '选一张照片', at: null);
    await store.save(draft, source: '手动填写', selectedDay: '2028-02-29');
    final saved = (await store.active()).single;
    expect(saved.group(DateTime(2028, 2, 29)), '今天');
    expect(ReviewReminders.delivery(saved), isNull);
    await store.save(
      draft,
      original: saved,
      source: saved.source,
      selectedDay: '2028-03-01',
    );
    final updated = (await store.active()).single;
    expect(updated.day, '2028-03-01');
    await expectLater(
      store.save(draft, source: saved.source, selectedDay: '2027-02-29'),
      throwsA(isA<RecordConflict>()),
    );
    await expectLater(
      store.save(
        (title: draft.title, at: DateTime(2028, 3, 2)),
        source: saved.source,
        selectedDay: '2028-03-01',
      ),
      throwsA(isA<RecordConflict>()),
    );
    await store.save(
      draft,
      original: updated,
      source: updated.source,
      clearDay: true,
    );
    final cleared = (await store.active()).single;
    expect(cleared.day, isNull);
    expect(cleared.at, isNull);
  });
  test('按条提醒默认关闭，跨日静默顺延，清除时间同时关闭', () async {
    final repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    final store = FollowUpStore(repo.agent);
    final draft = (title: '带上相机', at: DateTime(2026, 12, 31, 22));
    await store.save(draft, source: '手动填写');
    final item = (await store.active()).single;
    expect(ReviewReminders.delivery(item), isNull);
    await store.save(draft, source: item.source, original: item, remind: true);
    final armed = (await store.active()).single;
    expect(ReviewReminders.delivery(armed), DateTime(2027, 1, 1, 9));
    await store.save(
      (title: draft.title, at: null),
      source: item.source,
      original: armed,
    );
    expect((await store.active()).single.remind, isFalse);
  });
  test('不执行工具，日期溢出、额外字段和缺少标题均不产生提议', () async {
    final now = DateTime(2026, 12, 12);
    for (final response in <AgentProviderResponse>[
      (content: '{"title":"开会","at":"2027-02-30 09:30"}', toolCalls: []),
      (content: '{"title":"开会","at":null,"tool":"send"}', toolCalls: []),
      (content: '{"at":null}', toolCalls: []),
      (
        content: '{"title":"开会","at":null}',
        toolCalls: [(id: 'f', name: 'create_task', arguments: {})],
      ),
    ]) {
      await expectLater(
        suggestFollowUp(FakeAgentProvider([response]), '样例', now: now),
        throwsFormatException,
      );
    }
  });

  test('跨天重启保留待办，手动任务不会被自动运行，旧页面不能覆盖新时间', () async {
    final dir = await Directory.systemTemp.createTemp('tl038-');
    addTearDown(() => dir.delete(recursive: true));
    Future<RecordRepository> open() => RecordRepository.open(
      p.join(dir.path, 'test.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    final repo = await open();
    final now = DateTime(2026, 12, 12, 10);
    final next = DateTime(2026, 12, 13, 9);
    await FollowUpStore(
      repo.agent,
    ).save((title: '讨论会', at: next), source: '短信');
    await repo.close();
    final reopened = await open();
    addTearDown(reopened.close);
    final store = FollowUpStore(reopened.agent);
    final item = (await store.active()).single;
    expect(item.group(now), '接下来');
    expect(item.group(DateTime(2026, 12, 13)), '今天');
    expect(item.group(next), '已到时间');
    final status = await AgentTaskRunner(reopened.agent).run(item.task.id);
    expect(status.status, AgentTaskStatus.waitingForUser);
    expect(
      (await reopened.agent.taskSteps(item.task.id)).single.status,
      AgentTaskStepStatus.pending,
    );
    await store.save(
      (title: '改期', at: null),
      source: item.source,
      original: item,
    );
    await expectLater(
      store.finish(item, done: true),
      throwsA(isA<RecordConflict>()),
    );
    final current = (await store.active()).single;
    expect(current.group(now), '未定时间');
    await store.finish(current, done: false);
    expect(await store.active(), isEmpty);
    expect(
      (await reopened.agent.taskSteps(item.task.id)).single.status,
      AgentTaskStepStatus.cancelled,
    );
  });
}
