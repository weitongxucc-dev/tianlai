import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/agent_scheduler.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('隔离回顾通知、静默、重复窗口与停用', (tester) async {
    final root = (await getApplicationSupportDirectory()).parent;
    expect(p.basename(root.path), 'app.yanzhen.tianlai.uitest');
    final dir = await (await getTemporaryDirectory()).createTemp('tl033-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = await RecordRepository.open(p.join(dir.path, 'test.sqlite'));
    addTearDown(repo.close);
    final scheduler = repo.scheduler;
    Future<int?> posted() =>
        ReviewReminders.channel.invokeMethod<int>('posted');
    await ReviewReminders.setEnabled(false);
    addTearDown(() => ReviewReminders.setEnabled(false));
    expect(await ReviewReminders.status(), 'off');
    expect(await ReviewReminders.setEnabled(true), 'on');
    final now = DateTime.now();
    final id = await scheduler.createSchedule(
      title: '隔离测试',
      cadence: AgentScheduleCadence.daily,
      hour: now.hour,
      minute: now.minute,
      toolName: 'query_life_metrics',
      quietStartHour: now.hour,
      quietEndHour: (now.hour + 2) % 24,
    );
    await repo.database.update(
      'agent_schedules',
      {
        'next_run_at': now
            .subtract(const Duration(minutes: 1))
            .millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    await ReviewReminders.background(await scheduler.listSchedules());
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(await posted(), 0);
    await repo.database.update(
      'agent_schedules',
      {'quiet_start_hour': 0, 'quiet_end_hour': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    await ReviewReminders.background(await scheduler.listSchedules());
    for (var i = 0; i < 65 && await posted() == 0; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    expect(await posted(), 1);
    await ReviewReminders.foreground();
    // NotificationManager.cancel returns before the system removes the entry.
    for (var i = 0; i < 30 && await posted() != 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(await posted(), 0);
    expect(
      (await scheduler.runDueSchedules()).single.status,
      AgentScheduleRunStatus.triggered,
    );
    expect(await scheduler.runDueSchedules(), isEmpty);
    expect(await repo.agent.tasks(), hasLength(1));
    await scheduler.setEnabled(id, false);
    await ReviewReminders.background(await scheduler.listSchedules());
    expect(await ReviewReminders.setEnabled(false), 'off');
    expect(await posted(), 0);

    Future<void> showWorkbench() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: AgentWorkbenchScreen(runtime: repo.agent),
        ),
      );
      for (var i = 0; i < 50 && find.text('运行').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    final task = (await repo.agent.tasks()).single;
    await showWorkbench();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await repo.agent.task(task.id)).status, AgentTaskStatus.cancelled);
    expect((await repo.agent.task(task.id)).resultJson, isNull);
    await tester.pumpWidget(const SizedBox());
    await LifeStore.of(repo).saveSteps(DateTime.now(), 6812);
    await scheduler.setEnabled(id, true);
    await repo.database.update(
      'agent_schedules',
      {'next_run_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    await scheduler.runDueSchedules();
    await showWorkbench();
    await tester.tap(find.text('运行'));
    for (
      var i = 0;
      i < 50 && find.textContaining('6812 步').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle().timeout(const Duration(seconds: 10));
    expect(find.text('来源：本机生活记录'), findsOneWidget);
    expect(find.textContaining('6812 步'), findsOneWidget);
    expect(find.text('正在处理任务'), findsNothing);
    await binding.convertFlutterSurfaceToImage();
    await tester.pump();
    final shot = await binding.takeScreenshot('tl033-review');
    await File(p.join(dir.parent.path, 'tl033-review.png')).writeAsBytes(shot);
    await tester.tapAt(const Offset(30, 120));
    await tester.pumpAndSettle().timeout(const Duration(seconds: 10));
    expect(find.text('来源：本机生活记录'), findsNothing);
    expect(await repo.agent.tasks(includeFinished: false), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
