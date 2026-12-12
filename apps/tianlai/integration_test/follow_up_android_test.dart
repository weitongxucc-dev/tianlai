import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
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
    await wait(find.text('待办标题'));
    await tester.enterText(find.byType(TextField).last, '带设计稿');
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
