import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/settings/my_screen.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();

  tearDown(() => tianlaiReduceMotionOverride.value = false);

  testWidgets('我的页面使用中性工具空间并展示核心分组入口', (tester) async {
    final repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: MyScreen(repository: repo),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('我的'), findsOneWidget);
    expect(find.text('账号与本地加密库'), findsOneWidget);
    expect(find.text('语音与对话模型'), findsOneWidget);
    expect(find.text('熟悉的声音与音色'), findsOneWidget);
    expect(find.text('Health Connect 与来源'), findsOneWidget);
    expect(find.text('本地备份与留给小桐'), findsOneWidget);
    expect(find.text('减少动态效果'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('小桐相册'), 200);
    expect(find.text('小桐相册'), findsOneWidget);
    expect(find.text('全部手札记录'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('减少动态效果').hitTestable(), 180);
    await tester.pumpAndSettle();
    await tester.tap(find.text('减少动态效果'));
    await tester.pumpAndSettle();
    expect(tianlaiReduceMotionOverride.value, isTrue);
  });
}
