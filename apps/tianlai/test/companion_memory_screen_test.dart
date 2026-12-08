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
