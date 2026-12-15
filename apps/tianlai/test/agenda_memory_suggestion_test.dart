import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agenda_suggestion.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/phone_agenda.dart';
import 'package:tianlai/companion/companion_controller.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/companion_screen.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'companion_test_support.dart';

void main() {
  sqfliteFfiInit();
  late DateTime now;
  setUp(() => now = DateTime(2099, 5, 4, 9));

  PlanMoment plan(String title, {int minutes = 20}) => (
    title: title,
    source: '合成待办',
    at: now.add(Duration(minutes: minutes)),
    end: null,
  );

  AgendaHint? suggest(List<PlanMoment> plans, Iterable<String> memories) =>
      suggestNext(now, plans, (
        weather: null,
        memories: memories,
        records: 0,
        completed: 0,
        write: () => fail('生成建议不能写记录'),
        dismiss: () async => fail('生成建议不能自动收起'),
      ));

  test('按具体主题选择一条依据，支持不同活动和大小写，不把正文放进标题', () {
    for (final (title, memory) in [
      ('参加蓝染工坊', '蓝染工坊要带围裙'),
      ('今晚合唱团排练', '合唱团排练时我用纸质乐谱'),
      ('Orion', 'ORION 使用橙色标签'),
      ('去公园散步', '晚饭后喜欢散步'),
    ]) {
      final hint = suggest([plan(title)], ['今晚整理书架', memory])!;
      expect(hint.reason, contains('已确认记忆 · $memory'));
      expect(hint.reason, isNot(contains('书架')));
      expect(hint.headline, isNot(contains(memory)));
    }
    const broad = '我喜欢散步';
    const specific = '公园散步时我会带水壶';
    for (final memories in [
      [broad, specific],
      [specific, broad],
    ]) {
      final hint = suggest([plan('去公园散步')], memories)!;
      expect(hint.reason, contains(specific));
      expect(hint.reason, isNot(contains(broad)));
    }
  });

  test('只有时间、泛词、同名或部分重合时只显示日程，不替本人选一条', () {
    for (final (title, memory) in [
      ('今天下午开会', '今天下午开会后要取相片'),
      ('今晚参加活动', '晚上习惯早点休息'),
      ('周三 18:30', '周三 18:30 上课'),
      ('北区陶艺课', '南区陶艺课要自备黏土'),
      ('去公园散步', '公园门口有家书店'),
      ('散步', '《散步》是我收藏的散文'),
      ('Orion', 'ORION2 的标志是蓝色'),
      ('陶艺课', '陶艺课带围裙\n下一行是私人内容'),
      ('陶艺课', '陶艺课${'长段落' * 50}'),
    ]) {
      final hint = suggest([plan(title)], [memory])!;
      expect(hint.reason, isNot(contains('已确认记忆')), reason: title);
      expect(hint.headline, contains('20 分钟后'));
    }
    final pottery = plan('陶艺课');
    const memories = ['陶艺课要带白围裙', '陶艺课要带蓝围裙'];
    expect(suggest([pottery], memories)!.reason, isNot(contains('围裙')));
    expect(
      suggest([pottery], ['陶艺课带围裙', '陶艺课带围裙'])!.reason,
      isNot(contains('围裙')),
    );
    final twice = [pottery, plan('陶艺课', minutes: 70)];
    expect(suggest(twice, memories.take(1))!.reason, isNot(contains('围裙')));
    expect(suggest([], memories), isNull);
    expect(suggest([plan('陶艺课', minutes: 91)], memories), isNull);
    expect(
      suggest([pottery, plan('修车')], memories.take(1))!.headline,
      contains('重叠'),
    );
  });

  Future<RecordRepository> openLibrary() async {
    final dir = await Directory.systemTemp.createTemp('agenda-memory-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = await RecordRepository.open(
      path.join(dir.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    return repo;
  }

  test('暂停只跳过选中的类别，天气与日程可分别显示，保留其他跟进和晚间回顾', () {
    now = DateTime(2099, 5, 4, 19);
    final paused = <AgendaKind, DateTime>{};
    final plans = [plan('去公园散步'), plan('取件', minutes: -15)];
    AgendaChoice? next() => chooseAgendaSuggestion(
      now,
      plans,
      (
        weather: (tip: '带伞', source: '合成天气'),
        memories: const <String>[],
        records: 0,
        completed: 1,
        write: () {},
        dismiss: () async {},
      ),
      external: (headline: '核对时间', reason: '合成事项', action: '查看变化'),
      pausedUntil: paused,
    );
    final until = now.add(const Duration(days: 7));
    paused[AgendaKind.schedule] = until;
    expect(next()!.kind, AgendaKind.weather);
    paused.clear();
    for (final kind in [
      AgendaKind.weather,
      AgendaKind.schedule,
      AgendaKind.external,
      AgendaKind.overdue,
      AgendaKind.review,
    ]) {
      final choice = next()!;
      expect(choice.kind, kind);
      if (kind == AgendaKind.schedule) {
        expect(choice.hint.reason, isNot(contains('合成天气')));
      }
      paused[kind] = until;
    }
    expect(next(), isNull);
  });

  test('暂停日程后，天气建议不再附带日程关联记忆', () {
    final choice = chooseAgendaSuggestion(
      now,
      [plan('公园散步')],
      (
        weather: (tip: '带伞', source: '合成天气'),
        memories: ['公园散步带水壶'],
        records: 0,
        completed: 0,
        write: () {},
        dismiss: () async {},
      ),
      pausedUntil: {AgendaKind.schedule: now.add(const Duration(days: 1))},
    )!;
    expect(choice.kind, AgendaKind.weather);
    expect(choice.memory, isNull);
    expect(choice.hint.reason, isNot(contains('水壶')));
  });

  test('22 点后收起晚间回顾邀请，待办仍可在首页查看', () {
    final scope = (
      weather: null,
      memories: const <String>[],
      records: 0,
      completed: 1,
      write: () {},
      dismiss: () async {},
    );
    now = DateTime(2099, 5, 4, 21, 59);
    expect(chooseAgendaSuggestion(now, [], scope)?.kind, AgendaKind.review);
    now = DateTime(2099, 5, 4, 22);
    expect(chooseAgendaSuggestion(now, [], scope), isNull);
    expect(
      chooseAgendaSuggestion(now, [plan('归还画册', minutes: -10)], scope)?.kind,
      AgendaKind.overdue,
    );
  });

  test('有明确关联时按编号和版本选依据，失效后不改用相似记忆', () async {
    final repo = await openLibrary();
    final store = CompanionMemoryStore(repo.database);
    for (final (id, text) in [('one', '陶艺课带蓝围裙'), ('two', '陶艺课带白围裙')]) {
      await insertRecord(repo, id: id, createdAt: now);
      await store.confirm(
        await CompanionMemoryStore.sourceOn(repo.database, id),
        text,
      );
    }
    final original = (await store.list(entryId: 'one')).single;
    Future<AgendaChoice?> choice({bool pause = false}) async {
      final memories = await store.list(forModel: true);
      return chooseAgendaSuggestion(
        now,
        [plan('陶艺课')],
        (
          weather: null,
          memories: memories.map((m) => m.text),
          records: 0,
          completed: 0,
          dismiss: () async {},
          write: () {},
        ),
        linkedMemories: {0: (id: original.id, revision: original.revision)},
        currentMemories: memories,
        pausedUntil: {
          if (pause) AgendaKind.schedule: now.add(const Duration(days: 1)),
        },
      );
    }

    final chosen = (await choice())!;
    expect(chosen.memoryRecord?.source.id, 'one');
    expect(chosen.hint.reason, contains('蓝围裙'));
    expect(chosen.hint.reason, isNot(contains('白围裙')));
    expect(await choice(pause: true), isNull);
    await store.confirm(original.source, '陶艺课带灰围裙', original: original);
    final changed = (await choice())!;
    expect(changed.memoryRecord, isNull);
    expect(changed.hint.reason, isNot(contains('围裙')));
  });

  test('只停止目标到期时间，同名待办仍可跟进', () {
    final plans = [plan('领画册', minutes: -10), plan('领画册', minutes: -10)];
    final ids = {
      0: agendaOverdueId('first', plans.first.at),
      1: agendaOverdueId('second', plans.last.at),
    };
    final choice = chooseAgendaSuggestion(
      now,
      plans,
      (
        weather: null,
        memories: [],
        records: 0,
        completed: 0,
        write: () {},
        dismiss: () async {},
      ),
      overdueIds: ids,
      stoppedOverdue: {ids[0]!},
    )!;
    expect(choice.hint.headline, contains('有 1 项'));
    expect(choice.overdueId, ids[1]);
  });

  test('单项延后跨天有效，到点尊重类别暂停，旧撤销与改期各自独立', () async {
    final repo = await openLibrary();
    final store = FollowUpStore(repo.agent);
    now = DateTime(2099, 5, 4, 23, 50);
    final at = now.subtract(const Duration(minutes: 20));
    await store.save((title: '归还相册', at: at), source: '手动填写', remind: true);
    final item = (await store.active()).single;
    final controller = CompanionController(repo, now: () => now);
    final first = DateTime(2099, 5, 5, 9, 45);
    final until = DateTime(2099, 5, 5, 10, 20);
    final id = agendaOverdueId(item.task.id, at);
    await controller.snoozeOverdueSuggestion(item, first);
    await controller.snoozeOverdueSuggestion(item, until);
    await controller.resumeOverdueSuggestion(item, first);
    final reopened = CompanionController(repo, now: () => now);
    now = until.subtract(const Duration(minutes: 1));
    final state = await reopened.loadHome();
    expect(state.snoozedOverdue, {id: until});
    final original = (
      title: item.task.title,
      source: item.source,
      at: at,
      end: null,
    );
    AgendaChoice? choose({
      Map<AgendaKind, DateTime> paused = const {},
      Set<String> stopped = const {},
    }) => chooseAgendaSuggestion(
      now,
      [original],
      (
        weather: null,
        memories: [],
        records: 0,
        completed: 0,
        write: () {},
        dismiss: () async {},
      ),
      overdueIds: {0: id},
      pausedUntil: paused,
      stoppedOverdue: stopped,
      snoozedOverdue: state.snoozedOverdue,
    );
    expect(choose(), isNull);
    now = until;
    expect(choose()?.overdueId, id);
    expect(
      choose(paused: {AgendaKind.overdue: until.add(const Duration(days: 1))}),
      isNull,
    );
    expect(choose(stopped: {id}), isNull);
    expect((await store.active()).single.remind, isTrue);
    await store.save(
      (title: item.task.title, at: now.add(const Duration(minutes: 30))),
      source: item.source,
      original: item,
    );
    await expectLater(
      controller.snoozeOverdueSuggestion(
        item,
        now.add(const Duration(hours: 1)),
      ),
      throwsA(isA<RecordConflict>()),
    );
    expect(
      (await store.active()).single.at,
      now.add(const Duration(minutes: 30)),
    );
  });

  testWidgets('首页可取消或自选延后时间，到点恢复，也可从待办提前恢复', (tester) async {
    final repo = (await tester.runAsync(openLibrary))!;
    final store = FollowUpStore(repo.agent);
    await tester.runAsync(
      () => store.save((
        title: '取合成画册',
        at: now.subtract(const Duration(hours: 1)),
      ), source: '手动填写'),
    );
    final item = (await tester.runAsync(store.active))!.single;
    final id = agendaOverdueId(item.task.id, item.at!);
    final controller = CompanionController(repo, now: () => now);
    Future<void> waitFor(Finder finder, {bool visible = true}) async {
      for (var i = 0; i < 55 && finder.evaluate().isNotEmpty != visible; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(finder, visible ? findsOneWidget : findsNothing);
    }

    Future<void> tap(Finder finder) async {
      await waitFor(finder);
      await tester.ensureVisible(finder);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 350));
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CompanionScreen(repository: repo, now: () => now),
      ),
    );
    final due = find.textContaining('完成或改期');
    final later = find.text('稍后');
    await tap(due);
    await tap(later);
    await tap(find.text('取消'));
    expect(
      (await tester.runAsync(controller.loadHome))!.snoozedOverdue,
      isEmpty,
    );

    await tap(later);
    await tap(find.text('选择日期和时间'));
    await tap(find.text('选时间'));
    final clock = find.byType(TimePickerDialog);
    await waitFor(clock);
    final localizations = MaterialLocalizations.of(tester.element(clock));
    await tap(
      find.descendant(
        of: clock,
        matching: find.byTooltip(localizations.inputTimeModeButtonLabel),
      ),
    );
    final fields = find.descendant(of: clock, matching: find.byType(TextField));
    await tester.enterText(fields.at(0), '10');
    await tester.enterText(fields.at(1), '20');
    await tap(find.text('确认延后'));
    await waitFor(due, visible: false);
    await waitFor(find.textContaining('已延后建议'));
    final until = DateTime(now.year, now.month, now.day, 10, 20);
    expect((await tester.runAsync(controller.loadHome))!.snoozedOverdue, {
      id: until,
    });
    now = until.subtract(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(due, findsNothing);
    now = until;
    await tester.pump(const Duration(minutes: 1));
    await waitFor(due);

    await tap(due);
    await tap(later);
    await tap(find.text('30 分钟后'));
    await waitFor(due, visible: false);
    await tap(find.text('取合成画册'));
    await tap(find.text('恢复首页建议'));
    await waitFor(due);
    expect(
      (await tester.runAsync(controller.loadHome))!.snoozedOverdue,
      isEmpty,
    );
    expect((await tester.runAsync(store.active))!.single.at, item.at);
    await tester.pumpWidget(const SizedBox());
  });

  test('按库保存七天，过时撤销不影响新的暂停和本人设置的提醒', () async {
    final repo = await openLibrary();
    final other = await openLibrary();
    final store = FollowUpStore(repo.agent);
    await store.save(
      (title: '取快递', at: now.add(const Duration(minutes: 15))),
      source: '手动填写',
      remind: true,
    );
    final controller = CompanionController(repo, now: () => now);
    const kind = AgendaKind.schedule;
    final first = await controller.pauseSuggestion(kind);
    now = now.add(const Duration(minutes: 1));
    final second = await controller.pauseSuggestion(kind);
    await controller.undoSuggestionPause(kind, first);
    final another = CompanionController(other, now: () => now);
    expect((await another.loadHome()).agendaPausedUntil, isEmpty);
    final reopened = CompanionController(repo, now: () => now);
    final until = second.add(const Duration(days: 7));
    now = until.subtract(const Duration(milliseconds: 1));
    expect((await reopened.loadHome()).agendaPausedUntil, {kind: until});
    now = until;
    expect((await reopened.loadHome()).agendaPausedUntil, isEmpty);
    expect((await store.active()).single.remind, isTrue);
  });

  testWidgets('陪伴页展开才显示日程暂停，撤销后原位恢复建议', (tester) async {
    final repo = (await tester.runAsync(openLibrary))!;
    final store = FollowUpStore(repo.agent);
    await tester.runAsync(
      () => store.save((
        title: '去取画册',
        at: now.add(const Duration(minutes: 25)),
      ), source: '手动填写'),
    );
    Future<void> waitFor(Finder finder, {bool visible = true}) async {
      for (var i = 0; i < 60 && finder.evaluate().isNotEmpty != visible; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(finder, visible ? findsOneWidget : findsNothing);
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CompanionScreen(repository: repo, now: () => now),
      ),
    );
    final hint = find.textContaining('25 分钟后');
    final pause = find.text('暂停日程建议 7 天');
    await waitFor(hint);
    expect(pause, findsNothing);
    await tester.tap(hint);
    await tester.pump();
    await tester.ensureVisible(pause);
    await tester.tap(pause);
    await waitFor(find.text('撤销'));
    // The receipt appears after the write, the timeline after the home query.
    await waitFor(hint, visible: false);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('去取画册'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await waitFor(hint);
    expect(find.byTooltip('今天收起建议'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('停止一项到期建议后跨天仍保留原待办，改期后重新提示，完成后消失', (tester) async {
    final repo = (await tester.runAsync(openLibrary))!;
    final store = FollowUpStore(repo.agent);
    await tester.runAsync(
      () => store.save((
        title: '归还画册',
        at: now.subtract(const Duration(hours: 1)),
      ), source: '手动填写'),
    );
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: CompanionScreen(repository: repo, now: () => now),
        ),
      );
    }

    Future<void> waitFor(Finder finder, {bool visible = true}) async {
      for (var i = 0; i < 50 && finder.evaluate().isNotEmpty != visible; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(finder, visible ? findsOneWidget : findsNothing);
    }

    final due = find.textContaining('完成或改期');
    await show();
    await waitFor(due);
    await tester.tap(due);
    await tester.pump();
    final stop = find.text('不再提示这项待办');
    await tester.ensureVisible(stop);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(stop);
    await waitFor(due, visible: false);
    final original = (await tester.runAsync(store.active))!.single;

    // Reopen the homepage with the next local date and the same task.
    await tester.pumpWidget(const SizedBox());
    now = now.add(const Duration(days: 1));
    await show();
    await waitFor(find.text('归还画册'));
    expect(due, findsNothing);
    await tester.runAsync(
      () => store.save(
        (title: original.task.title, at: now.add(const Duration(minutes: 15))),
        source: original.source,
        original: original,
      ),
    );
    await waitFor(find.textContaining('15 分钟后'));
    final rescheduled = (await tester.runAsync(store.active))!.single;
    expect(rescheduled.task.id, original.task.id);
    await tester.runAsync(() => store.finish(rescheduled, done: true));
    await waitFor(find.textContaining('15 分钟后'), visible: false);
    expect(due, findsNothing);
    expect(await tester.runAsync(store.active), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('同一首页后台跨天换日历，昨日未完仍在，稍后线索次日再出现', (tester) async {
    final repo = (await tester.runAsync(openLibrary))!;
    final store = FollowUpStore(repo.agent);
    final yesterday = DateTime(2099, 5, 4);
    final today = DateTime(2099, 5, 5);
    now = yesterday.add(const Duration(hours: 23, minutes: 40));
    var reads = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phoneChannel, (call) async {
      if (call.method == 'agendaStatus') return true;
      if (call.method != 'agendaToday') return null;
      reads++;
      final before = now.day == yesterday.day;
      final start = before
          ? yesterday.add(const Duration(hours: 23, minutes: 45))
          : today.add(const Duration(hours: 9, minutes: 40));
      return [
        {
          'title': before ? '旧日历项目' : '新日历项目',
          'start': start.millisecondsSinceEpoch,
          'end': start.add(const Duration(minutes: 12)).millisecondsSinceEpoch,
          'all': false,
        },
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phoneChannel, null));
    final proposal = (await tester.runAsync(() async {
      await insertRecord(repo, id: 'source', createdAt: now);
      await store.save((
        title: '昨天未完',
        at: now.subtract(const Duration(minutes: 20)),
      ), source: '手动填写');
      await store.save((
        title: '今天安排',
        at: today.add(const Duration(hours: 9, minutes: 25)),
      ), source: '手动填写');
      return repo.agent.proposeMemory(sourceId: 'source', text: '骑车时带反光背心');
    }))!;

    Future<void> waitFor(Finder finder, {bool visible = true}) async {
      for (var i = 0; i < 50 && finder.evaluate().isNotEmpty != visible; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(finder, visible ? findsOneWidget : findsNothing);
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CompanionScreen(repository: repo, now: () => now),
      ),
    );
    final deferred = find.byKey(
      ValueKey('companion-lead:memory:$proposal:defer'),
    );
    await waitFor(find.text('旧日历项目'));
    await waitFor(deferred);
    await tester.ensureVisible(deferred);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(deferred);
    await waitFor(deferred, visible: false);

    void background() {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    void resume() {
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    background();
    now = today.add(const Duration(hours: 9));
    resume();
    await waitFor(find.text('新日历项目'));
    expect(find.text('旧日历项目'), findsNothing);
    await waitFor(find.text('昨天未完'));
    expect(find.text('昨天'), findsOneWidget);
    await waitFor(find.textContaining('25 分钟后'));
    await waitFor(deferred);
    expect(reads, 2);

    // A background change can land without a listener update on this page.
    background();
    await tester.runAsync(
      () => CompanionController(
        repo,
        now: () => now,
      ).pauseSuggestion(AgendaKind.schedule),
    );
    resume();
    await waitFor(find.text('新日历项目'));
    await waitFor(find.textContaining('完成或改期'));
    await waitFor(find.textContaining('25 分钟后'), visible: false);
    await waitFor(find.text('今天安排'));
    expect(reads, 3);
    await tester.pumpWidget(const SizedBox());
  });

  test('只从本库已确认的当前事实取依据，覆盖最近十条之外及撤权、停用、到期', () async {
    final repo = await openLibrary();
    final controller = CompanionController(repo, now: () => now);
    final db = repo.database;
    final store = CompanionMemoryStore(db);
    Future<MemorySource> source(String id) async {
      await insertRecord(repo, id: id, createdAt: now);
      return CompanionMemoryStore.sourceOn(db, id);
    }

    await store.confirm(await source('old'), '木版画课带油墨');
    final old = (await store.list()).single;
    const current = '木版画课带宣纸';
    await store.confirm(
      await source('current'),
      current,
      replaces: old,
      expiresAt: now.add(const Duration(minutes: 10)),
    );
    await store.confirm(await source('private'), '木版画课带颜料');
    await db.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['private'],
    );
    await store.confirm(await source('stopped'), '木版画课带拓包');
    await store.stop((await store.list(entryId: 'stopped')).single);
    await source('proposal');
    await repo.agent.proposeMemory(sourceId: 'proposal', text: '木版画课带刻板');
    final noise = await source('noise');
    await store.confirm(noise, '木版画课${'私人长文' * 40}');
    for (var i = 0; i < 12; i++) {
      await store.confirm(noise, '别的活动编号 $i');
    }
    await db.update(
      'companion_memories',
      {'updated_at': 1},
      where: 'source_id = ?',
      whereArgs: ['current'],
    );
    final home = await controller.loadHome();
    final plans = [plan('木版画课')];
    expect(home.recentMemories.where((m) => m.contains('木版画课')), [current]);
    expect(suggest(plans, home.recentMemories)!.reason, contains(current));
    final other = await openLibrary();
    final separate = await CompanionController(
      other,
      now: () => now,
    ).loadHome();
    expect(
      suggest(plans, separate.recentMemories)!.reason,
      isNot(contains(current)),
    );
    // Same home snapshot, after the minute tick. The predecessor stays historical.
    now = now.add(const Duration(minutes: 10));
    expect(
      suggest(plans, home.recentMemories)!.reason,
      isNot(contains('已确认记忆')),
    );
  });

  test('当天收起后不取建议候选，次日本库恢复', () async {
    final repo = await openLibrary();
    final controller = CompanionController(repo, now: () => now);
    await insertRecord(repo, id: 'note', createdAt: now);
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'note');
    await CompanionMemoryStore(repo.database).confirm(source, '排练带谱架');
    await repo.deferCompanionLead(agendaDismissId, now);
    final dismissed = await controller.loadHome();
    expect(dismissed.deferredLeadIds, contains(agendaDismissId));
    expect(dismissed.recentMemories, isEmpty);
    now = now.add(const Duration(days: 1));
    final next = await controller.loadHome();
    expect(next.deferredLeadIds, isNot(contains(agendaDismissId)));
    expect(suggest([plan('排练')], next.recentMemories)!.reason, contains('谱架'));
  });
}
