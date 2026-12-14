import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/linked_issue.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/record.dart';

class Sample implements ReadOnlyConnector {
  List<ConnectorItem> rows = [];
  @override
  Future<List<ConnectorItem>> search(String query, {int limit = 20}) async =>
      rows;
  @override
  Future<ConnectorItem> readItem(String id) async => rows.single;
}

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late Sample sample;
  late FollowUpStore store;
  late ConnectorAccount account;
  ConnectorItem item({String title = '例会', String? day, bool done = false}) =>
      ConnectorItem(
        connectorId: account.id,
        kind: account.kind,
        externalId: '7',
        title: title,
        excerpt: '不保存此处',
        sourceUrl: Uri.https('example.org'),
        fetchedAt: DateTime.now(),
        completed: done,
        dueDay: day,
      );
  setUp(() async {
    repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    sample = Sample();
    store = FollowUpStore(AgentRuntime(repo, connectorFactory: (_) => sample));
    account = await repo.connectors.register(
      kind: ConnectorKind.microsoftTodo,
      displayName: '合成清单',
      configJson: jsonEncode({'listId': 'demo', 'owner': 'local'}),
    );
    final link = await LinkedIssue.fromItem(
      repo.database,
      account,
      item(day: '2026-12-12'),
    );
    await store.save(
      (title: '自己的标题', at: null),
      source: link.source,
      issue: link,
    );
  });
  tearDown(() async => repo.close());
  test('仅日期、跨日、改期、本机改名、确认后不再提示', () async {
    final brief = store.runtime.externalBrief;
    final task = (await store.active()).single;
    expect(task.at, isNull);
    expect(task.group(DateTime(2026, 12, 12, 22)), '今天');
    expect(task.group(DateTime(2026, 12, 13)), '已到时间');
    final source = (await brief.sources([task])).single;
    sample.rows = [item(day: '2026-12-15')];
    await brief.refresh(source);
    await brief.refresh(source);
    final change = brief.pending(source).single;
    expect((await brief.hint())!.headline, contains('时间有变'));
    expect((await store.active()).single.day, '2026-12-12');
    await brief.decide(change, apply: true);
    final updated = (await store.active()).single;
    expect(updated.task.title, '自己的标题');
    expect(updated.day, '2026-12-15');
    expect(updated.remind, isFalse);
    final next = (await brief.sources([updated])).single;
    expect(next.last, isNotNull);
    await brief.refresh(next);
    expect(brief.pending(next), isEmpty);
    expect(await brief.hint(), isNull);
  });
  test('保留本机版本不存外部明文，外部完成后可确认完成', () async {
    final brief = store.runtime.externalBrief;
    final source = (await brief.sources(await store.active())).single;
    sample.rows = [item(title: '未采纳的外部标题')];
    await brief.refresh(source);
    await brief.decide(brief.pending(source).single, apply: false);
    final kept = (await store.active()).single;
    expect(kept.task.title, '自己的标题');
    expect(kept.task.inputJson, isNot(contains('未采纳的外部标题')));
    expect(kept.day, '2026-12-12');
    final next = (await brief.sources([kept])).single;
    await brief.refresh(next);
    expect(brief.pending(next), isEmpty);
    sample.rows = [item(title: '未采纳的外部标题', done: true)];
    await brief.refresh(next);
    await brief.decide(brief.pending(next).single, apply: true);
    expect(await store.active(), isEmpty);
  });
  test('缺失不推断完成，过期预览和本机并发编辑均不允许覆盖，撤权清提示', () async {
    final brief = store.runtime.externalBrief;
    final source = (await brief.sources(await store.active())).single;
    expect((await brief.refresh(source)).missing, 1);
    expect(brief.pending(source), isEmpty);
    sample.rows = [item(done: true)];
    await brief.refresh(source);
    final change = brief.pending(source).single;
    await store.save(
      (title: '另一处修改', at: DateTime(2028)),
      source: change.local.source,
      original: change.local,
      remind: true,
    );
    await expectLater(
      brief.decide(change, apply: true),
      throwsA(isA<RecordConflict>()),
    );
    await repo.connectors.pause(account.id);
    expect(await brief.hint(), isNull);
    await expectLater(
      brief.decide(change, apply: true),
      throwsA(isA<RecordConflict>()),
    );
    expect((await store.active()).single.remind, true);
    await repo.connectors.resume(account.id);
    await repo.sync.bindOwner('new-owner', projectUrl: 'https://example.test');
    expect(await brief.sources(await store.active()), isEmpty);
    await expectLater(brief.refresh(source), throwsA(isA<ConnectorFailure>()));
  });
}
