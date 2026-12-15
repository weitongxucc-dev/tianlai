import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/settings/my_screen.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();

  tearDown(() => tianlaiReduceMotionOverride.value = false);

  Future<RecordRepository> showMyScreen(WidgetTester tester) async {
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
    return repo;
  }

  Future<void> openProfile(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('称呼与相册').hitTestable(), 100);
    await tester.tap(find.text('称呼与相册'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label, int group) async {
    final option = find.text(label).at(group);
    await tester.dragUntilVisible(
      option.hitTestable(),
      find.byType(SingleChildScrollView),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    await tester.tap(option.hitTestable());
    await tester.pumpAndSettle();
  }

  void expectChoices(WidgetTester tester, ReplyStyle chat, ReplyStyle record) {
    final groups = tester.widgetList<SegmentedButton<ReplyStyle>>(
      find.byType(SegmentedButton<ReplyStyle>),
    );
    expect(groups.map((group) => group.selected.single), [chat, record]);
  }

  testWidgets('从我的修改三个独立称呼，清空后恢复默认', (tester) async {
    final repo = await showMyScreen(tester);
    for (final names in [
      ['阿雨', '四季随拍', '多年后的我'],
      ['', '', ''],
    ]) {
      await openProfile(tester);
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

  testWidgets('两种聊天分别选择回复详略，直接返回放弃修改', (tester) async {
    final repo = await showMyScreen(tester);
    await openProfile(tester);
    expect(find.text('日常对话'), findsOneWidget);
    expect(find.text('围绕指定记录聊天'), findsOneWidget);
    expectChoices(tester, ReplyStyle.automatic, ReplyStyle.automatic);
    await choose(tester, '详细', 0);
    expectChoices(tester, ReplyStyle.detailed, ReplyStyle.automatic);
    await choose(tester, '简短', 1);
    expectChoices(tester, ReplyStyle.detailed, ReplyStyle.concise);
    expect(repo.profile.chatStyle, ReplyStyle.automatic);
    expect(repo.profile.recordStyle, ReplyStyle.automatic);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openProfile(tester);
    expectChoices(tester, ReplyStyle.automatic, ReplyStyle.automatic);
  });

  testWidgets('编辑期间设置已更新，旧表单不能覆盖新偏好', (tester) async {
    final repo = await showMyScreen(tester);
    await openProfile(tester);
    await choose(tester, '简短', 0);
    await repo.saveProfile(
      repo.profile.copyWith(recordStyle: ReplyStyle.detailed),
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('设置已更新'), findsOneWidget);
    expect(repo.profile.chatStyle, ReplyStyle.automatic);
    expect(repo.profile.recordStyle, ReplyStyle.detailed);
  });

  testWidgets('窄屏双倍字号可保存回复偏好，重进后可单独恢复自动', (tester) async {
    tester.view.physicalSize = const Size(340, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = await showMyScreen(tester);
    await openProfile(tester);
    await tester.enterText(find.byType(TextFormField).first, '小禾');
    await tester.pumpAndSettle();
    await choose(tester, '简短', 0);
    await choose(tester, '详细', 1);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(repo.profile.address, '小禾');
    expect(repo.profile.chatStyle, ReplyStyle.concise);
    expect(repo.profile.recordStyle, ReplyStyle.detailed);

    await openProfile(tester);
    expectChoices(tester, ReplyStyle.concise, ReplyStyle.detailed);
    await choose(tester, '自动', 1);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await openProfile(tester);
    expectChoices(tester, ReplyStyle.concise, ReplyStyle.automatic);
    await choose(tester, '自动', 0);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final saved = await PersonalProfile.read(repo.database);
    expect(saved.address, '小禾');
    expect(saved.chatStyle, ReplyStyle.automatic);
    expect(saved.recordStyle, ReplyStyle.automatic);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('调整记录可重选或删除，保存前保留原设置和其他草稿 $scale', (tester) async {
      tester.view.physicalSize = Size(scale == 1 ? 390 : 340, 820);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = await showMyScreen(tester);
      await repo.saveProfile(
        repo.profile.copyWith(chatStyle: ReplyStyle.concise),
      );
      await repo.saveProfile(
        repo.profile.copyWith(chatStyle: ReplyStyle.detailed),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await openProfile(tester);
      await tester.enterText(find.byType(TextFormField).first, '夏天');
      await tap(find.text('调整记录'));
      await tap(find.text('日常对话 · 简短'));
      expectChoices(tester, ReplyStyle.concise, ReplyStyle.automatic);
      expect(repo.profile.chatStyle, ReplyStyle.detailed);
      expect(find.text('夏天'), findsOneWidget);
      await tap(find.text('保存'));
      expect(repo.profile.address, '夏天');
      expect(repo.profile.chatStyle, ReplyStyle.concise);
      await openProfile(tester);
      await tap(find.text('调整记录'));
      expect(find.text('夏天'), findsNothing);
      await tap(find.byTooltip('删除这条调整记录').first);
      await tap(find.text('取消'));
      expect((await ProfileChange.list(repo.database)).length, 4);
      await tap(find.byTooltip('删除这条调整记录').first);
      await tap(find.text('删除'));
      expect((await ProfileChange.list(repo.database)).length, 3);
      expect(repo.profile.chatStyle, ReplyStyle.concise);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('我的页面使用中性工具空间并展示核心分组入口', (tester) async {
    await showMyScreen(tester);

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
