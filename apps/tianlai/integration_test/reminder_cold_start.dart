// Standalone uitest target. Keep the process independent of the test driver
// so Android can reclaim it while the alarm is pending.
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final root = await getApplicationSupportDirectory();
  if (p.basename(root.parent.path) != 'app.yanzhen.tianlai.uitest') {
    throw StateError('仅可在独立测试包运行');
  }
  final repo = await RecordRepository.open(
    p.join(root.path, 'isolated-notice.sqlite'),
  );
  final store = FollowUpStore(repo.agent);
  if ((await store.active()).isEmpty) {
    await store.save(
      (title: '合成行程核对', at: DateTime.now().add(const Duration(minutes: 2))),
      source: '手动填写',
      remind: true,
    );
  }
  if (await ReviewReminders.taskAccess() == true) {
    await ReviewReminders.allowTask();
  }
  final routes = ReminderRoutes();
  runApp(
    MaterialApp(
      navigatorObservers: [routes],
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: TianlaiHome(
        repository: repo,
        storageDirectory: root,
        routes: routes,
        initializePlayback: () async {},
      ),
    ),
  );
}
