import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/phone_sources_screen.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const time = 1796961600123;
  const original = {'text': '合成会议安排', 'time': time};
  const sms = {'text': '合成预约短信', 'time': time};
  late bool granted;
  late List<Map<String, Object>> notices;
  late List<String?> returned;
  late List<String> calls;
  Completer<List<Object>>? delayed;

  setUp(() {
    granted = true;
    notices = [original];
    returned = [];
    calls = [];
    delayed = null;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'status':
          return {'sms': granted, 'notices': granted};
        case 'notices':
          expect(call.arguments, '会议');
          return notices;
        case 'sms':
          expect(call.arguments, '预约');
          if (delayed != null) return delayed!.future;
          return [sms];
        case 'agendaStatus':
          return granted;
        case 'agendaToday':
          final today = DateUtils.dateOnly(DateTime.now());
          return [
            {
              'title': '合成日程',
              'start': today.millisecondsSinceEpoch,
              'end': DateUtils.addDaysToDate(today, 1).millisecondsSinceEpoch,
              'all': true,
            },
          ];
        case 'contact':
          return {'name': '合成姓名', 'number': '000000'};
        default:
          throw StateError(call.method);
      }
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {RecordRepository? repo}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                returned.add(
                  await Navigator.push<String>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => repo == null
                          ? const PhoneSourcesScreen.picker()
                          : PhoneSourcesScreen(repository: repo),
                    ),
                  ),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, '打开');
  }

  // Multi-window can resume without ever reaching paused.
  Future<void> resume(WidgetTester tester, bool access) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    granted = access;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  for (final change in ['已移除', '已改期', '同分钟重新发布']) {
    testWidgets('通知$change时不带回旧摘录，重新查找并确认才返回', (tester) async {
      await open(tester);
      await tap(tester, '当前通知');
      await tap(tester, '会议');
      await tap(tester, '合成会议安排');
      notices = switch (change) {
        '已移除' => [],
        '已改期' => [
          {'text': '合成会议延期', 'time': time},
        ],
        _ => [
          {'text': '合成会议安排', 'time': time + 1},
        ],
      };
      await tap(tester, '放入草稿');
      expect(returned, isEmpty);
      expect(find.textContaining('合成会议安排'), findsNothing);
      expect(find.textContaining('请重新搜索'), findsOneWidget);
      notices = [
        {'text': '合成会议新安排', 'time': time + 1},
      ];
      await tester.tap(find.byTooltip('本机搜索'));
      await tester.pumpAndSettle();
      await tap(tester, '合成会议新安排');
      await tap(tester, '放入草稿');
      expect(returned.single, startsWith('【当前通知摘录】'));
      expect(returned.single, endsWith('合成会议新安排'));
    });
  }

  testWidgets('短暂失焦时短信撤权，关闭核对页，恢复授权后等本人重查', (tester) async {
    await open(tester);
    await tap(tester, '短信');
    await tap(tester, '预约');
    await tap(tester, '合成预约短信');
    await resume(tester, false);
    await tester.pumpAndSettle();
    expect(find.text('放入草稿'), findsNothing);
    expect(find.textContaining('合成预约短信'), findsNothing);
    await resume(tester, true);
    await tester.pumpAndSettle();
    expect(find.text('想查什么？'), findsOneWidget);
    expect(calls.where((s) => s == 'sms'), hasLength(1));
    expect(returned, isEmpty);
    await tap(tester, '预约');
    await tap(tester, '合成预约短信');
    await tap(tester, '放入草稿');
    expect(returned.single, endsWith('合成预约短信'));
  });

  testWidgets('撤权前发起的短信查询迟到，重新授权后不显示旧结果', (tester) async {
    await open(tester);
    await tap(tester, '短信');
    delayed = Completer<List<Object>>();
    await tester.tap(find.text('预约'));
    await tester.pump();
    await resume(tester, false);
    delayed!.complete([sms]);
    await tester.pumpAndSettle();
    await resume(tester, true);
    await tester.pumpAndSettle();
    expect(find.textContaining('合成预约短信'), findsNothing);
    expect(returned, isEmpty);
  });

  testWidgets('日历撤权后收起已打开的今日日程，停止读取标题', (tester) async {
    final repo = (await tester.runAsync(
      () => RecordRepository.open(
        inMemoryDatabasePath,
        factory: databaseFactoryFfiNoIsolate,
      ),
    ))!;
    addTearDown(repo.close);
    await open(tester, repo: repo);
    await tap(tester, '日历');
    expect(find.text('日历已连接'), findsOneWidget);
    await resume(tester, false);
    await tester.pumpAndSettle();
    expect(find.text('合成日程'), findsNothing);
    expect(find.text('日历已连接'), findsNothing);
    expect(calls.where((s) => s == 'agendaToday'), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('取消选择联系人不带回资料，再次确认只返回姓名', (tester) async {
    await open(tester);
    await tap(tester, '联系人');
    expect(find.textContaining('000000'), findsNothing);
    await tap(tester, '取消');
    expect(returned, isEmpty);
    await tap(tester, '联系人');
    await tap(tester, '放入草稿');
    expect(returned, ['【联系人摘录】合成姓名']);
  });
}
