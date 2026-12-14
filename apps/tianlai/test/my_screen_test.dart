import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/settings/my_screen.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();

  tearDown(() => tianlaiReduceMotionOverride.value = false);

  testWidgets('从我的修改三个独立称呼，清空后恢复默认', (tester) async {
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
    for (final names in [
      ['阿雨', '四季随拍', '多年后的我'],
      ['', '', ''],
    ]) {
      await tester.scrollUntilVisible(find.text('称呼与相册').hitTestable(), 100);
      await tester.tap(find.text('称呼与相册'));
      await tester.pumpAndSettle();
      for (var i = 0; i < names.length; i++) {
        await tester.enterText(find.byType(TextFormField).at(i), names[i]);
      }
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(repo.profile.address, names.first);
      expect(repo.profile.readerName, names.last);
      expect(repo.profile.albumName, names[1]);
      expect(
        find.text(names.first.isEmpty ? '成长相册' : names[1]),
        findsOneWidget,
      );
    }
  });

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
    expect(find.text('资料与隐私'), findsOneWidget);
    expect(find.textContaining('连接器'), findsNothing);
    expect(find.textContaining('加密库'), findsNothing);
    expect(find.text('账号与同步'), findsOneWidget);
    expect(find.text('对话与语音'), findsOneWidget);
    expect(find.text('熟悉的声音与音色'), findsOneWidget);
    expect(find.text('连接应用'), findsOneWidget);
    expect(find.text('备份与找回记录'), findsOneWidget);
    expect(find.text('减少动态效果'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('成长相册'), 200);
    expect(find.text('成长相册'), findsOneWidget);
    expect(find.text('全部手札记录'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('减少动态效果').hitTestable(), 180);
    await tester.pumpAndSettle();
    await tester.tap(find.text('减少动态效果'));
    await tester.pumpAndSettle();
    expect(tianlaiReduceMotionOverride.value, isTrue);
  });
}
