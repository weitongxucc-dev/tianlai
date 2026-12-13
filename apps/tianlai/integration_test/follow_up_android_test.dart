import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/linked_issue.dart';
import 'package:tianlai/connectors/microsoft_todo.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/companion/companion_screen.dart';
import 'package:tianlai/companion/companion_memory.dart';
import '../test/companion_test_support.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('隔离包从晚间回顾查到同主题记忆与待办，撤权后只保留本人记录', (tester) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    final dir = await (await getTemporaryDirectory()).createTemp('tl052-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = await RecordRepository.open(p.join(dir.path, 'test.sqlite'));
    addTearDown(repo.close);
    final day = DateUtils.dateOnly(DateTime.now());
    await insertRecord(repo, id: 'walk', title: '湖边记录', createdAt: day);
    final memory = CompanionMemoryStore(repo.database);
    await memory.confirm(
      await CompanionMemoryStore.sourceOn(repo.database, 'walk'),
      '喜欢湖边散步',
    );
    final store = FollowUpStore(repo.agent);
    await store.save((title: '收好相机', at: null), source: '手动填写');
    await store.finish((await store.active()).single, done: true);
    await store.save((title: '整理湖边照片', at: null), source: '手动填写');
    tianlaiReduceMotionOverride.value = true;
    addTearDown(() => tianlaiReduceMotionOverride.value = false);
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 90 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CompanionScreen(
          repository: repo,
          now: () => day.add(const Duration(hours: 20)),
        ),
      ),
    );
    final review = find.textContaining('完成 1 项');
    await waitFor(review);
    await tester.tap(review);
    await waitFor(find.text('收好相机'));
    expect(find.text('湖边记录'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('本机查找'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('companion-search')), '湖边');
    await waitFor(find.text('喜欢湖边散步'));
    expect(find.text('整理湖边照片'), findsOneWidget);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['walk'],
    );
    repo.notifyChanged();
    await tester.pump();
    await waitFor(find.byKey(const ValueKey('companion-record:walk')));
    expect(find.text('喜欢湖边散步'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('隔离设备合成清单读取、日期导入、同项去重和撤权', (tester) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    final dir = await (await getTemporaryDirectory()).createTemp('tl049-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = await RecordRepository.open(p.join(dir.path, 'test.sqlite'));
    addTearDown(repo.close);
    final account = await repo.connectors.register(
      kind: ConnectorKind.microsoftTodo,
      displayName: '隔离清单',
      configJson: '{"listId":"demo","owner":"local"}',
      secrets: {
        'accessToken': 'isolated-device-test',
        'expires': '9999999999999',
      },
    );
    final store = FollowUpStore(repo.agent);
    try {
      final rows = await MicrosoftTodo(
        repo.connectors,
        account.id,
        session: TodoSession(
          request: (uri, {bearer, form}) async {
            expect(uri.path, '/v1.0/me/todo/lists/demo/tasks');
            expect(bearer, 'isolated-device-test');
            return (
              status: 200,
              body: {
                'value': [
                  {
                    'id': 'test1',
                    'title': '买牛奶',
                    'status': 'notStarted',
                    'dueDateTime': {
                      'dateTime': '2026-12-12T00:00:00',
                      'timeZone': 'UTC',
                    },
                  },
                ],
              },
            );
          },
        ),
      ).tasks();
      final link = await LinkedIssue.fromItem(
        repo.database,
        account,
        rows.single,
      );
      await store.save(
        (title: rows.single.title, at: null),
        source: link.source,
        issue: link,
      );
      expect((await link.previous(repo.database))?.active, true);
      final current = (await store.active()).single;
      expect(current.at, isNull);
      expect(current.day, '2026-12-12');
      final changed = ConnectorItem(
        connectorId: account.id,
        kind: account.kind,
        externalId: 'test1',
        title: '买牛奶',
        dueDay: '2026-12-13',
        excerpt: '',
        sourceUrl: Uri.https('example.org'),
        fetchedAt: DateTime.now(),
      );
      expect(link.changed(changed), true);
      await store.review(current, changed, apply: true);
      expect((await store.active()).single.day, '2026-12-13');
    } finally {
      await repo.connectors.revoke(account.id);
    }
    expect(
      await (await store.active()).single.issue!.available(repo.database),
      false,
    );
    await expectLater(
      repo.connectors.readCredentials(account.id),
      throwsA(isA<ConnectorRevoked>()),
    );
  });
  testWidgets('隔离包核对原生纯文字队列、热启动和去重，确认前不保存', (tester) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    final dir = await (await getTemporaryDirectory()).createTemp('tl047-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = await RecordRepository.open(p.join(dir.path, 'test.sqlite'));
    addTearDown(repo.close);
    const channel = MethodChannel('app.yanzhen.tianlai/share');
    Future<void> inject(String text, {bool cold = false}) => channel
        .invokeMethod<void>('testTextIntent', {'text': text, 'cold': cold});
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 90 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await inject('合成冷启动预约', cold: true);
    await inject('合成冷启动预约', cold: true);
    final queue = await channel.invokeListMethod<Object?>('takePending');
    expect(queue, hasLength(1));
    final batch = queue!.single as Map;
    expect(batch['reviewText'], true);
    tianlaiReduceMotionOverride.value = true;
    addTearDown(() => tianlaiReduceMotionOverride.value = false);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: TianlaiHome(
          repository: repo,
          storageDirectory: dir,
          initializePlayback: () async {},
        ),
      ),
    );
    await waitFor(find.text('追加到对话草稿'));
    await tester.tap(find.text('追加到对话草稿'));
    await waitFor(find.text('【系统分享摘录】合成冷启动预约'));
    expect(await repo.readDraft('share:${batch["id"]}'), isNull);
    await inject('合成热启动会议');
    await waitFor(find.text('核对并建待办'));
    await tester.tap(find.text('核对并建待办'));
    await waitFor(find.byKey(const Key('follow-up-title')));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '带设计稿');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('确认保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认保存'));
    await waitFor(find.text('【系统分享摘录】合成冷启动预约'));
    final task = (await FollowUpStore(repo.agent).active()).single;
    expect(task.source, '系统分享');
    expect(task.task.inputJson, isNot(contains('合成热启动会议')));
    expect(await repo.agent.messages(task.task.threadId!), isEmpty);
    expect(await channel.invokeListMethod<Object?>('takePending'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('隔离包核对首页建议、当天收起与设备连接凭据撤销', (tester) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    final dir = await (await getTemporaryDirectory()).createTemp('tl045-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = await RecordRepository.open(p.join(dir.path, 'test.sqlite'));
    addTearDown(repo.close);
    final registry = repo.connectors;
    const synthetic = 'test_device_fixture_do_not_use';
    final account = await registry.register(
      kind: ConnectorKind.githubIssues,
      displayName: '隔离测试',
      configJson: '{"repository":"fixture/demo"}',
      secrets: {'accessToken': synthetic},
    );
    final issue = await LinkedIssue.fromItem(
      repo.database,
      account,
      ConnectorItem(
        connectorId: account.id,
        kind: account.kind,
        externalId: '8',
        title: '#8 晨练',
        sourceUrl: Uri.https('github.com', '/fixture/demo/issues/8'),
        excerpt: '',
        fetchedAt: DateTime.now(),
      ),
    );
    final now = DateTime(2026, 12, 12, 10);
    final store = FollowUpStore(repo.agent);
    try {
      expect(
        (await registry.readCredentials(account.id))?['accessToken'],
        synthetic,
      );
      await store.save(
        (title: '#8 晨练', at: now.add(const Duration(minutes: 25))),
        source: 'GitHub',
        issue: issue,
      );
      expect(
        (await issue.previous(repo.database))?.id,
        (await store.active()).single.task.id,
      );
    } finally {
      await registry.revoke(account.id);
    }
    await expectLater(
      registry.readCredentials(account.id),
      throwsA(isA<ConnectorRevoked>()),
    );
    expect(await issue.available(repo.database), false);
    tianlaiReduceMotionOverride.value = true;
    addTearDown(() => tianlaiReduceMotionOverride.value = false);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CompanionScreen(repository: repo, now: () => now),
      ),
    );
    final suggestion = find.textContaining('25 分钟后');
    for (var i = 0; i < 80 && suggestion.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(find.textContaining('待办 · GitHub'), findsOneWidget);
    await tester.tap(find.byTooltip('今天收起建议'));
    for (var i = 0; i < 80 && suggestion.evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(suggestion, findsNothing);
    expect((await store.active()).single.task.title, '#8 晨练');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('隔离包从合成草稿保存待办，重新打开数据库后完成', (tester) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    final dir = await (await getTemporaryDirectory()).createTemp('tl038-');
    addTearDown(() => dir.delete(recursive: true));
    final dbPath = p.join(dir.path, 'test.sqlite');
    var repo = await RecordRepository.open(dbPath);
    addTearDown(() => repo.close());
    const draft = '【短信摘录】周末带设计稿参加讨论会';
    Future<void> wait(Finder target) async {
      for (var i = 0; i < 80 && target.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(target, findsOneWidget);
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder target) async {
      await wait(target);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> open(String text) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: AgentWorkbenchScreen(runtime: repo.agent, initialDraft: text),
        ),
      );
      await wait(find.byType(TextField));
      await tap(find.byTooltip('每日简报与待办'));
    }

    await open(draft);
    await tap(find.text('用当前草稿建待办'));
    await wait(find.byKey(const Key('follow-up-title')));
    await tester.enterText(find.byKey(const Key('follow-up-title')), '带设计稿');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tap(find.text('确认保存'));
    await wait(find.byTooltip('管理待办'));
    final task = (await FollowUpStore(repo.agent).active()).single.task;
    expect(task.title, '带设计稿');
    expect(task.inputJson, isNot(contains('讨论会')));
    expect(await repo.agent.messages(task.threadId!), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await repo.close();
    repo = await RecordRepository.open(dbPath);
    await open('');
    await wait(find.text('带设计稿'));
    await tap(find.byTooltip('管理待办'));
    await tap(find.text('完成'));
    await tap(find.text('确认完成'));
    await wait(find.textContaining('还没有待办'));
    expect(await FollowUpStore(repo.agent).active(), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
