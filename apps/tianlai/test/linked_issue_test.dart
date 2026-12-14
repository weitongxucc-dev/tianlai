import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/linked_issue.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late Directory temp;
  late RecordRepository repo;
  Future<RecordRepository> open() => RecordRepository.open(
    p.join(temp.path, 'test.sqlite'),
    factory: databaseFactoryFfiNoIsolate,
  );
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tl047-');
    repo = await open();
  });
  tearDown(() async {
    await repo.close();
    await temp.delete(recursive: true);
  });
  Future<ConnectorAccount> register(String name) => repo.connectors.register(
    kind: ConnectorKind.githubIssues,
    displayName: name,
    configJson: '{"repository":"$name"}',
  );
  Future<LinkedIssue> origin(ConnectorAccount account) => LinkedIssue.fromItem(
    repo.database,
    account,
    ConnectorItem(
      connectorId: account.id,
      kind: account.kind,
      externalId: '17',
      title: '标题',
      excerpt: '私人正文',
      sourceUrl: Uri.parse('https://invalid.example?key=secret'),
      fetchedAt: DateTime.now(),
    ),
  );
  Future<void> create(LinkedIssue issue, {String? previous}) =>
      FollowUpStore(repo.agent).save(
        (title: '例会', at: null),
        source: 'GitHub',
        issue: issue,
        confirmedPrevious: previous,
      );

  test('老待办原样保留，并发导入只有一条有效待办，改名重开仍能识别', () async {
    final store = FollowUpStore(repo.agent);
    await store.save((title: '例会', at: null), source: '手动填写');
    await store.save((title: '例会', at: null), source: 'GitHub');
    final issue = await origin(await register('team/one'));
    Future<bool> attempt() async {
      try {
        await create(issue);
        return true;
      } on RecordConflict {
        return false;
      }
    }

    expect(
      await Future.wait([attempt(), attempt()]),
      unorderedEquals([true, false]),
    );
    expect(await store.active(), hasLength(3));
    final item = (await store.active()).singleWhere((i) => i.issue != null);
    expect(item.task.inputJson, isNot(contains('私人正文')));
    expect(item.task.inputJson, isNot(contains('secret')));
    await store.save(
      (title: '改名', at: DateTime(2027, 6, 1, 9)),
      source: item.source,
      original: item,
      remind: true,
    );
    await repo.close();
    repo = await open();
    final restored = FollowUpStore(repo.agent);
    final copy = (await restored.active()).singleWhere((i) => i.issue != null);
    expect(copy.task.title, '改名');
    expect(copy.remind, true);
    expect(issue.matches(copy.issue), true);
    expect((await issue.previous(repo.database))?.id, item.task.id);
    await expectLater(create(issue), throwsA(isA<RecordConflict>()));
    await restored.finish(copy, done: true);
    await expectLater(create(issue), throwsA(isA<RecordConflict>()));
    await create(issue, previous: copy.task.id);
    final again = (await restored.active()).singleWhere((i) => i.issue != null);
    await restored.finish(again, done: false);
    await expectLater(
      create(issue, previous: copy.task.id),
      throwsA(isA<RecordConflict>()),
    );
    await create(issue, previous: again.task.id);
    expect(await restored.active(), hasLength(3));
  });

  test('同名、同编号跨库或连接不合并，暂停和撤销禁止新导入，旧待办可编辑', () async {
    final a = await register('team/one');
    final first = await origin(a);
    for (final issue in [
      first,
      await origin(await register('team/two')),
      await origin(await register('team/one')),
    ]) {
      await create(issue);
    }
    final store = FollowUpStore(repo.agent);
    expect(await store.active(), hasLength(3));
    await repo.connectors.pause(a.id);
    expect(await first.available(repo.database), false);
    await repo.connectors.resume(a.id);
    expect(await first.available(repo.database), true);
    final original = (await store.active()).singleWhere(
      (i) => first.matches(i.issue),
    );
    await repo.database.update(
      'agent_connectors',
      {'status': 'revoked'},
      where: 'id = ?',
      whereArgs: [a.id],
    );
    expect(await first.available(repo.database), false);
    await expectLater(create(first), throwsA(isA<RecordConflict>()));
    await store.save(
      (title: '仅在本机', at: null),
      source: original.source,
      original: original,
    );
    expect(
      (await store.active())
          .singleWhere((i) => first.matches(i.issue))
          .task
          .title,
      '仅在本机',
    );
  });

  test('本机账号范围变化后旧来源失效，确认前暂停不会写入', () async {
    final a = await register('team/demo');
    final local = await origin(a);
    await repo.connectors.pause(a.id);
    await expectLater(create(local), throwsA(isA<RecordConflict>()));
    await repo.connectors.resume(a.id);
    await create(local);
    await repo.sync.bindOwner(
      'isolated-account',
      projectUrl: 'https://example.test',
    );
    expect(await local.available(repo.database), false);
    final signed = await origin(a);
    expect(signed.matches(local), false);
    expect(await signed.previous(repo.database), isNull);
    await create(signed);
    expect(await FollowUpStore(repo.agent).active(), hasLength(2));
  });
}
