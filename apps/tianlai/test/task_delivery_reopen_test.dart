import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/task_delivery_walk.dart';

void main() {
  sqfliteFfiInit();
  testWidgets(
    '对话确认两项整理，中断重开后接着执行、选入手札并找回同一原件',
    (tester) => taskDeliveryWalk(
      tester,
      factory: databaseFactoryFfiNoIsolate,
      root: Directory.systemTemp,
    ),
  );
}
