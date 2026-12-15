import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/task_backup_restore_walk.dart';

void main() {
  sqfliteFfiInit();

  test('本机备份恢复对话任务、原件、交付回链与未完草稿，导入后直接续办', () {
    return taskBackupRestoreWalk(
      root: Directory.systemTemp,
      factory: databaseFactoryFfiNoIsolate,
    );
  });
}
