import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/memory_screen.dart';
import 'package:tianlai/records/record_repository.dart';

import 'companion_test_support.dart';

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 60; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsOneWidget);
}

void main() {
  sqfliteFfiInit();

  late Directory directory;
  late RecordRepository repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-memory-screen-');
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });

  testWidgets('更新近况只在二次确认后生效，历史不能当成暂停记忆恢复', (tester) async {
    final store = CompanionMemoryStore(repository.database);
    await tester.runAsync(() async {
      for (final id in ['旧', '新']) {
        await insertRecord(
          repository,
          id: id,
          createdAt: DateTime(2026, 12, id == '旧' ? 1 : 2),
          title: '手札$id',
        );
        await store.confirm(
          await CompanionMemoryStore.sourceOn(repository.database, id),
          '住在$id城区',
        );
      }
    });
    await tester.pumpWidget(
      MaterialApp(home: MemoryScreen(repository: repository)),
    );
    Future<void> tap(String label) async {
      final f = find.text(label);
      await waitFor(tester, f);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap('管理已保存的记忆');
    await waitFor(tester, find.text('住在旧城区'));
    final old = (await tester.runAsync(
      () => store.list(),
    ))!.singleWhere((m) => m.source.id == '旧');
    final row = find.byKey(ValueKey('manage-note-${old.id}'));
    if (find
        .descendant(
          of: find.byKey(ValueKey(old.id)),
          matching: find.text('更新近况'),
        )
        .hitTestable()
        .evaluate()
        .isEmpty) {
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }
    for (final action in ['取消', '确认更新']) {
      await tap('更新近况');
      final item = find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('住在新城区'),
      );
      await waitFor(tester, item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      await tap(action);
      if (action == '取消') {
        expect(
          (await tester.runAsync(() => store.list(forModel: true)))!.length,
          2,
        );
      }
    }
    await waitFor(tester, find.text('过去的情况'));
    expect(
      (await tester.runAsync(() => store.list(forModel: true)))!.single.text,
      '住在新城区',
    );
    expect(find.text('核对并恢复'), findsNothing);
  });

  testWidgets('待确认记忆可忽略、恢复、确认、纠正并撤回，撤回后不再注入', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = CompanionMemoryStore(repository.database);
    late String id;
    await tester.runAsync(() async {
      await insertRecord(
        repository,
        id: 'morning',
        createdAt: DateTime(2026, 12, 1),
        title: '晨间笔记',
      );
      id = await repository.agent.proposeMemory(
        sourceId: 'morning',
        text: '喜欢早上写手札',
      );
    });

    await tester.pumpWidget(
      MaterialApp(home: MemoryScreen(repository: repository)),
    );
    await waitFor(tester, find.text('喜欢早上写手札'));
    expect(find.text('我还没有记住你的偏好。'), findsOneWidget);
    final proposal = find.byKey(ValueKey('memory-proposal:$id'));
    final ignore = find.byTooltip('忽略提议');
    final confirm = find.byTooltip('确认记住');
    for (final action in [ignore, confirm]) {
      expect(tester.getSize(action).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    }
    await tester.tap(ignore);
    await waitFor(tester, find.text('已忽略'));
    await tester.tap(find.text('恢复'));
    await waitFor(tester, confirm);
    await tester.tap(confirm);
    await waitFor(tester, find.text('已记住'));
    expect(find.text('我还没有记住你的偏好。'), findsNothing);
    await waitFor(tester, find.text('晨间笔记'));
    expect(find.text('晨间笔记'), findsOneWidget);

    await tester.tap(find.text('纠正'));
    await tester.pump();
    expect(find.byType(TextFormField), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '喜欢晚上写手札');
    await tester.tap(find.text('完成'));
    await waitFor(tester, find.text('纠正'));
    await waitFor(tester, find.text('喜欢晚上写手札'));
    await tester.runAsync(() async {
      final memory = (await store.list(forModel: true)).single;
      expect(memory.id, id);
      expect(memory.text, '喜欢晚上写手札');
      expect(memory.source.id, 'morning');
    });
    await tester.ensureVisible(proposal);
    await tester.tap(find.text('撤回'));
    await waitFor(tester, find.text('已撤回'));
    expect(find.text('我还没有记住你的偏好。'), findsOneWidget);
    await tester.runAsync(() async {
      expect(await store.list(forModel: true), isEmpty);
      expect(
        (await repository.agent.memoryProposals()).single.status,
        AgentMemoryProposalStatus.cancelled,
      );
      expect((await store.list()).single.enabled, isFalse);
    });
    expect(tester.takeException(), isNull);
  });
}
