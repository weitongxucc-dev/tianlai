import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test/support/task_backup_restore_walk.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android 隔离包跨目录恢复任务和原件', (tester) async {
    expect(Platform.isAndroid, isTrue, reason: '需要 Android uitest 包。');
    final support = await getApplicationSupportDirectory();
    final root = Directory(await support.resolveSymbolicLinks());
    expect(
      path.basename(root.parent.path),
      'app.yanzhen.tianlai.uitest',
      reason: '仅允许在 Android 独立测试包中创建恢复资料。',
    );
    await taskBackupRestoreWalk(root: root, factory: databaseFactory);
    debugPrint('TL49_TASK_BACKUP_RESTORE_OK');
  });
}
