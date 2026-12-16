import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/external_brief_view.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/companion/day_review.dart';
import 'package:tianlai/connectors/connector_contract.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late FollowUpStore store;
  final day = DateUtils.addDaysToDate(DateTime.now(), 1);

  setUp(() async {
    repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
  });
  tearDown(() => repo.close());

  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: page));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  // 临时表只在本次内存连接遮住对应的表，移除后可读回原来的数据。
  testWidgets('日回顾再次读取失败还能重试，恢复后读到当天待办并跟随修改', (tester) async {
    await store.save((title: '领取画册', at: day), source: '手动填写');
    await repo.database.execute(
      'CREATE TEMP TABLE agent_tasks (unavailable TEXT)',
    );
    await open(tester, DayReviewScreen(repository: repo, day: day));
    await tap(tester, '重新读取');
    expect(find.text('暂时无法读取'), findsOneWidget);
    expect(find.textContaining('agent_tasks'), findsNothing);
    await repo.database.execute('DROP TABLE temp.agent_tasks');
    await tap(tester, '重新读取');
    expect(find.text('领取画册'), findsOneWidget);
    expect(find.text('重新读取'), findsNothing);
    await store.finish((await store.active()).single, done: true);
    await tester.pumpAndSettle();
    expect(find.text('没有遗留的待办。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('外部连接读取失败可再次重试，恢复后显示清单且不自行核对', (tester) async {
    await repo.connectors.register(
      kind: ConnectorKind.microsoftTodo,
      displayName: '合成画展清单',
      configJson: '{"listId":"demo","owner":"local"}',
    );
    await repo.database.execute(
      'CREATE TEMP TABLE agent_connectors (unavailable TEXT)',
    );
    await open(
      tester,
      Scaffold(
        body: ExternalBriefView(
          store: store,
          items: const [],
          now: day,
          edit: (_) async => fail('不应修改待办'),
          importTask: (_, _) async => fail('不应导入待办'),
        ),
      ),
    );
    await tap(tester, '重新读取外部连接');
    expect(find.text('重新读取外部连接'), findsOneWidget);
    expect(find.textContaining('agent_connectors'), findsNothing);
    await repo.database.execute('DROP TABLE temp.agent_connectors');
    await tap(tester, '重新读取外部连接');
    expect(find.text('重新读取外部连接'), findsNothing);
    expect(find.text('合成画展清单'), findsOneWidget);
    expect(find.text('仅手动读取'), findsOneWidget);
  });

  testWidgets('从回顾调整待办，去掉时刻保留日期，再清除日期后保存为未定时间', (tester) async {
    final at = DateTime(day.year, day.month, day.day, 16);
    final iso = day.toString().substring(0, 10);
    await store.save((title: '归还画册', at: at), source: '手动填写');
    await open(tester, DayReviewScreen(repository: repo, day: day));
    await tap(tester, '归还画册');
    await tap(tester, '清除日期和时间');
    expect(find.text('未定时间'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, '放弃修改');
    expect((await store.active()).single.at, at);
    await tap(tester, '归还画册');
    expect(find.byTooltip('只保留日期，去掉时刻'), findsOneWidget);
    await tap(tester, '不指定时间');
    expect(find.text('$iso · 仅日期'), findsOneWidget);
    await tap(tester, '确认保存');
    final kept = (await store.active()).single;
    expect(kept.day, iso);
    expect(kept.at, isNull);
    await tap(tester, '归还画册');
    await tap(tester, '清除日期');
    expect(find.text('未定时间'), findsOneWidget);
    await tap(tester, '确认保存');
    final cleared = (await store.active()).single;
    expect(cleared.day, isNull);
    expect(cleared.at, isNull);
  });
}
