import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_companion_controls.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/companion/companion_screen.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'companion_test_support.dart';
import 'recording_store_test.dart' show writeTestWav;

Widget wrap(
  RecordRepository repository, {
  DateTime Function()? now,
  Key? key,
}) => MaterialApp(
  theme: buildTheme(),
  locale: const Locale('zh', 'CN'),
  supportedLocales: const [Locale('zh', 'CN')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: CompanionScreen(key: key, repository: repository, now: now),
);

void useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

/// 真实数据库与文件写入要在测试的 fake async 之外完成。
Future<void> seed(WidgetTester tester, Future<void> Function() body) =>
    tester.runAsync(body);

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-companion-ui-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    imageCache.clear();
    imageCache.clearLiveImages();
    try {
      await temporary.delete(recursive: true);
    } on FileSystemException {
      // Windows 上图片解码可能短暂持有文件句柄；临时目录不参与断言。
    }
  });

  testWidgets('空数据时问候给出可开始的动作', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 9)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.textContaining('相册还没有照片'));

    expect(find.textContaining('早上好'), findsOneWidget);
    expect(find.byKey(const Key('companion-create-record')), findsOneWidget);
    expect(find.text('没有找到相关记录'), findsNothing);
  });

  testWidgets('390dp 减少动效下听写在深海打开，完成后只写入对话草稿', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const recording = MethodChannel('app.yanzhen.tianlai/recording');
    const speech = MethodChannel('app.yanzhen.tianlai/local_speech');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final transcript = Completer<String>();
    messenger.setMockMethodCallHandler(recording, (call) async {
      expect(call.method, 'requestPermission');
      return true;
    });
    messenger.setMockMethodCallHandler(speech, (call) {
      if (call.method == 'dictationOptions') {
        return Future.value({'local': true, 'system': true});
      }
      expect(call.method, 'dictate');
      return transcript.future;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(recording, null);
      messenger.setMockMethodCallHandler(speech, null);
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 9)),
    );
    await waitFor(tester, find.text('早上好。'));
    final orb = find.byType(AgentOrb);
    expect(tester.getSize(orb), const Size.square(160));
    expect(
      find.descendant(of: orb, matching: find.byType(AnimatedBuilder)),
      findsNothing,
    );
    expect(find.text('整理声音手札'), findsOneWidget);
    expect(find.text('查看近期身体变化'), findsOneWidget);
    expect(find.text('成长相册'), findsOneWidget);
    expect(find.textContaining('湖畔'), findsNothing);

    await tester.tap(find.byTooltip('语音输入'));
    await waitFor(tester, find.text('正在听'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.ancestor(
        of: find.text('正在听'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is TianlaiSpaceScaffold &&
              widget.space == TianlaiVisualSpace.deepsea,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: orb, matching: find.byType(AnimatedBuilder)),
      findsNothing,
    );

    transcript.complete('今天写下这一句');
    await waitFor(tester, find.text('今天写下这一句'));
    await tester.tap(find.text('完成'));
    final workbench = find.byType(AgentWorkbenchScreen);
    await waitFor(tester, workbench);
    await waitFor(
      tester,
      find.descendant(of: workbench, matching: find.byTooltip('发送')),
    );
    await tester.pumpAndSettle();
    expect(find.text('今天写下这一句'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final thread = await repository.agent.generalThread();
      expect(await repository.agent.messages(thread.id), isEmpty);
    });
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('今天写下这一句'), findsOneWidget);
  });

  for (final route in [
    '仅键盘',
    '选键盘',
    '系统取消',
    '系统不可用',
    '系统成功',
    '离线失败',
    '拒绝麦克风',
  ]) {
    testWidgets('听写兼容 $route，不代替本人发送', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const speech = MethodChannel('app.yanzhen.tianlai/local_speech');
      const recording = MethodChannel('app.yanzhen.tianlai/recording');
      final messenger = tester.binding.defaultBinaryMessenger;
      var handoffs = 0;
      var requests = 0;
      final local = route == '离线失败' || route == '拒绝麦克风';
      messenger.setMockMethodCallHandler(recording, (call) async {
        expect(call.method, 'requestPermission');
        requests++;
        return route != '拒绝麦克风';
      });
      messenger.setMockMethodCallHandler(speech, (call) async {
        switch (call.method) {
          case 'dictationOptions':
            return {'local': local, 'system': route != '仅键盘'};
          case 'dictate':
            throw PlatformException(
              code: 'dictation',
              message: 'private diagnostic',
            );
          case 'systemDictate':
            expect(call.arguments, isNull);
            handoffs++;
            if (route == '系统不可用') throw PlatformException(code: 'unavailable');
            return route == '系统取消' ? null : '今天路过一座桥';
          default:
            fail('unexpected call ${call.method}');
        }
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(speech, null);
        messenger.setMockMethodCallHandler(recording, null);
      });
      await tester.pumpWidget(wrap(repository));
      await waitFor(tester, find.text('每日简报'));
      await waitFor(tester, find.byTooltip('语音输入'));
      await tester.tap(find.byTooltip('语音输入'));
      await pumpUi(tester);
      await pumpUi(tester);
      expect(handoffs, 0);
      expect(requests, local ? 1 : 0);
      expect(find.textContaining('private diagnostic'), findsNothing);
      if (route != '仅键盘' && route != '拒绝麦克风') {
        expect(find.textContaining('联网'), findsOneWidget);
        await tester.tap(find.text(route == '选键盘' ? '改用键盘' : '使用系统听写'));
        await pumpUi(tester);
        await pumpUi(tester);
        expect(handoffs, route == '选键盘' ? 0 : 1);
      }
      if (route == '系统成功' || route == '离线失败') {
        expect(find.text('今天路过一座桥'), findsOneWidget);
        await tester.tap(find.text('完成'));
        await waitFor(tester, find.byType(AgentWorkbenchScreen));
        await waitFor(
          tester,
          find.descendant(
            of: find.byType(AgentWorkbenchScreen),
            matching: find.byTooltip('发送'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('今天路过一座桥'), findsOneWidget);
      } else {
        expect(find.byTooltip('关闭语音'), findsNothing);
        expect(tester.testTextInput.isVisible, isTrue);
      }
      await tester.runAsync(() async {
        final thread = await repository.agent.generalThread();
        expect(await repository.agent.messages(thread.id), isEmpty);
      });
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('首页先显示真实 Agent 线索、来源和下一步', (tester) async {
    useTallViewport(tester);
    late String threadId;
    late String taskId;
    await tester.runAsync(() async {
      threadId = (await repository.agent.generalThread()).id;
      taskId = await repository.agent.createTask(
        title: '整理周末记录',
        steps: ['查找记录', '生成草稿'],
        threadId: threadId,
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('整理周末记录'));

    expect(find.byKey(const Key('companion-today-leads')), findsOneWidget);
    expect(find.textContaining('Agent 任务'), findsOneWidget);
    expect(find.text('待执行'), findsOneWidget);
    expect(find.text('第 1 步 · 待执行'), findsOneWidget);
    expect(find.text('回到对话'), findsOneWidget);
    expect(find.text('稍后'), findsOneWidget);
    expect(
      find.byKey(ValueKey('companion-lead:task:$taskId:close')),
      findsOneWidget,
    );
  });

  testWidgets('任务稍后会暂停任务并暂时移除首页线索', (tester) async {
    useTallViewport(tester);
    late String threadId;
    late String taskId;
    await tester.runAsync(() async {
      threadId = (await repository.agent.generalThread()).id;
      taskId = await repository.agent.createTask(
        title: '稍后处理的任务',
        steps: ['先留一个线索'],
        threadId: threadId,
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('稍后处理的任务'));

    await tester.tap(find.byKey(ValueKey('companion-lead:task:$taskId:defer')));
    await pumpUi(tester);

    expect(find.text('稍后处理的任务'), findsNothing);
    late String status;
    await tester.runAsync(() async {
      status = (await repository.agent.task(taskId)).status.name;
    });
    expect(status, 'paused');

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20), key: UniqueKey()),
    );
    await pumpUi(tester);
    await waitFor(tester, find.byKey(const Key('companion-leads-empty')));

    expect(find.text('稍后处理的任务'), findsNothing);
  });

  testWidgets('普通记录线索稍后会跨重启隐藏并在次日恢复', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'deferred-record',
        createdAt: DateTime(2026, 11, 16, 10),
        title: '稍后再看的记录',
        body: '先留在这里，明天再看。',
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('今天留下的内容可以回看'));

    final defer = find.byKey(
      const ValueKey('companion-lead:record:deferred-record:defer'),
    );
    await tester.tap(defer);
    await pumpUi(tester);
    expect(
      find.byKey(const ValueKey('companion-lead:record:deferred-record:defer')),
      findsNothing,
    );

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20), key: UniqueKey()),
    );
    await pumpUi(tester);
    await waitFor(tester, find.byKey(const Key('companion-leads-empty')));
    expect(find.text('今天留下的内容可以回看'), findsNothing);

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 17, 9), key: UniqueKey()),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('今天留下的内容可以回看'));
  });

  testWidgets('没有 Agent 线索时提供真实捕捉入口', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 9)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.byKey(const Key('companion-leads-empty')));

    expect(find.text('今天还没有可核对的线索'), findsOneWidget);
    expect(find.byKey(const Key('companion-capture-empty')), findsOneWidget);
  });

  testWidgets('问候依据今天的记录与相册照片', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'today',
        createdAt: DateTime(2026, 11, 16, 10),
        title: '今天的事',
        body: '在公园走了一会儿。',
      );
      await insertPhoto(
        repository,
        id: 'photo',
        capturedAt: DateTime(2026, 11, 1),
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('今天的事'));

    expect(find.textContaining('今天写了 1 条'), findsOneWidget);
    expect(find.textContaining('《今天的事》'), findsOneWidget);
    expect(find.textContaining('相册有 1 张照片'), findsOneWidget);
    // 没有补充时不再写一行空说明。
    expect(find.text('没有文字补充'), findsNothing);
  });

  Future<void> saveVoice(String id, String title, {String? parent}) async {
    final draft = RecordDraft(
      id: 'draft-$id',
      scope: 'audio:$id',
      entryId: 'entry-$id',
      kind: parent == null ? DraftKind.create : DraftKind.append,
      targetId: parent,
      baseRevision: null,
      occurredAt: DateTime(2026, 11, 15),
      title: title,
      allowAi: false,
      recordingIds: [id],
    );
    await repository.recordings.create(id, draft);
    final dir = repository.recordings.sessionPath(id);
    await writeTestWav(dir);
    await writeTestWav(dir, ordinal: 1);
    await repository.recordings.setStatus(id, 'ready');
    await repository.recordings.reconcile(id);
    await repository.save(draft);
  }

  testWidgets('有原声按原记录归组，补充关键词优先定位对应的播放器', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await saveVoice('river', '河畔清晨');
      await saveVoice('bird', '芦苇里的鸟鸣', parent: 'entry-river');
      await insertRecord(
        repository,
        id: 'text',
        createdAt: DateTime.now(),
        title: '河畔文字',
      );
    });
    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('河畔文字'));
    await tester.tap(find.byTooltip('本机查找'));
    await tester.pump();
    await tester.tap(find.text('有原声'));
    final original = find.byKey(const ValueKey('companion-audio:river'));
    final addition = find.byKey(const ValueKey('companion-audio:bird'));
    await waitFor(tester, original);
    expect(find.text('河畔文字'), findsNothing);
    expect(find.text('河畔清晨'), findsOneWidget);
    expect(addition, findsOneWidget);
    expect(find.text('听补充原声 · 芦苇里的鸟鸣'), findsOneWidget);
    final search = find.byKey(const Key('companion-search'));
    await tester.enterText(search, '鸟鸣');
    await waitFor(tester, find.text('补充中提到「鸟鸣」'));
    expect(
      tester.getTopLeft(addition).dy,
      lessThan(tester.getTopLeft(original).dy),
    );
    await tester.tap(addition);
    final player = find.byKey(const ValueKey('play-original-bird'));
    await waitFor(tester, player);
    expect(find.byKey(const ValueKey('play-original-river')), findsNothing);
    await pumpUi(tester);
    Navigator.of(tester.element(player)).pop();
    await pumpUi(tester);
    await tester.enterText(search, '河畔');
    await waitFor(tester, addition);
    expect(find.text('河畔文字'), findsNothing);
    await tester.tap(find.text('河畔清晨'));
    await pumpUi(tester);
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      'entry-river',
    );
  });

  testWidgets('仅补充有原声也能找回，缺一段时说明情况并保留原记录', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'parent',
        createdAt: DateTime(2025, 1, 1),
        title: '山里听雨',
        allowAi: false,
      );
      await saveVoice('rain', '屋檐滴水', parent: 'parent');
      await File(
        path.join(
          repository.recordings.sessionPath('rain'),
          'segment-000001.wav',
        ),
      ).delete();
    });
    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('有原声'));
    await tester.enterText(find.byKey(const Key('companion-search')), '听雨');
    await waitFor(tester, find.text('山里听雨'));
    await tester.tap(find.text('有原声'));
    final link = find.byKey(const ValueKey('companion-audio:rain'));
    await waitFor(tester, link);
    await tester.tap(find.byKey(const Key('companion-clear-search')));
    await waitFor(tester, link);
    await tester.tap(link);
    await waitFor(tester, find.textContaining('本机找不到完整的原声文件'));
    expect(find.byKey(const ValueKey('play-original-rain')), findsNothing);
    await tester.tap(find.text('山里听雨'));
    await pumpUi(tester);
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      'parent',
    );
  });

  testWidgets('本机查找的有原声也可打开导入的音频附件', (tester) async {
    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final opened = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open') opened.add(call.arguments['path'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late MediaAttachment audio;
    await seed(tester, () async {
      final dir = repository.attachments.originalsDirectory.path;
      await writeTestWav(dir);
      audio = await repository.attachments.registerCopied(
        id: 'music',
        filePath: path.join(dir, 'segment-000000.wav'),
        kind: AttachmentKind.audio,
        mime: 'audio/wav',
        displayName: '练琴.wav',
        width: 0,
        height: 0,
        durationMs: 1000,
      );
      await repository.save(
        RecordDraft(
          id: 'import',
          scope: 'create',
          kind: DraftKind.create,
          entryId: 'piano',
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 10, 1),
          title: '周末练习',
          attachmentIds: [audio.id],
        ),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CompanionScreen(repository: repository, lookupOnly: true),
      ),
    );
    await waitFor(tester, find.text('有原声'));
    await tester.tap(find.text('有原声'));
    final link = find.text('打开音频 · 练琴.wav');
    await waitFor(tester, link);
    expect(opened, isEmpty);
    await tester.tap(link);
    await pumpUi(tester);
    expect(opened, [audio.path]);
  });

  testWidgets('关键词可以搜到记录补充并进入现有详情', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'parent',
        createdAt: DateTime(2026, 11, 16, 9),
        title: '公园散步',
        body: '看见树。',
      );
      await insertRecord(
        repository,
        id: 'child',
        createdAt: DateTime(2026, 11, 16, 10),
        parentId: 'parent',
        body: '树叶变黄了。',
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('公园散步'));

    await tester.enterText(find.byKey(const Key('companion-search')), '树叶');
    await waitFor(tester, find.text('补充中提到「树叶」'));

    expect(find.text('公园散步'), findsOneWidget);
    expect(find.text('补充中提到「树叶」'), findsOneWidget);

    await tester.tap(find.text('公园散步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(RecordDetail), findsOneWidget);
  });

  testWidgets('记录时间范围菜单会过滤结果', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'today',
        createdAt: DateTime(2026, 11, 16, 9),
        title: '今天的记录',
      );
      await insertRecord(
        repository,
        id: 'old',
        createdAt: DateTime(2026, 10, 1, 9),
        title: '上个月的记录',
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('今天的记录'));

    expect(find.text('上个月的记录'), findsNothing);

    final menu = find.byKey(const Key('companion-record-range-menu'));
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('companion-record-range-all')));
    await waitFor(tester, find.text('上个月的记录'));

    expect(find.text('今天的记录'), findsOneWidget);
    expect(find.text('上个月的记录'), findsOneWidget);
  });

  testWidgets('找照片支持范围过滤和照片文字补充匹配', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertPhoto(
        repository,
        id: 'photo-today',
        capturedAt: DateTime(2026, 11, 16),
      );
      final old = await insertPhoto(
        repository,
        id: 'photo-old',
        capturedAt: DateTime(2026, 9, 17),
      );
      await insertRecord(
        repository,
        id: 'photo-note',
        createdAt: DateTime(2026, 9, 18, 9),
        albumPhotoId: old.id,
        body: '第一次笑。',
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('2026年11月16日'));

    expect(find.text('2026年9月17日'), findsNothing);

    final menu = find.byKey(const Key('companion-photo-range-menu'));
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('companion-photo-range-all')));
    await waitFor(tester, find.text('2026年9月17日'));

    await tester.enterText(find.byKey(const Key('companion-search')), '第一次笑');
    await waitFor(tester, find.textContaining('补充：第一次笑'));

    expect(find.text('2026年9月17日'), findsOneWidget);
    expect(find.text('2026年11月16日'), findsNothing);
  });

  testWidgets('没有结果时说明原因并可清除关键词', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'today',
        createdAt: DateTime(2026, 11, 16, 9),
        title: '今天的记录',
      );
      await insertPhoto(
        repository,
        id: 'photo',
        capturedAt: DateTime(2026, 11, 16),
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('今天的记录'));

    await tester.enterText(
      find.byKey(const Key('companion-search')),
      '完全不存在的关键词',
    );
    await waitFor(tester, find.text('没有找到相关记录'));

    expect(find.text('没有找到相关照片'), findsOneWidget);

    await tester.tap(find.byKey(const Key('companion-clear-search')));
    await waitFor(tester, find.text('今天的记录'));

    expect(find.text('没有找到相关记录'), findsNothing);
    expect(find.text('没有找到相关照片'), findsNothing);
  });

  testWidgets('关闭供 AI 参考的记录仍可在本机找到并标注', (tester) async {
    useTallViewport(tester);
    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'local-only',
        createdAt: DateTime(2026, 11, 16, 9),
        title: '只给本地看',
        body: '这段内容不供 AI 参考。',
        allowAi: false,
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.text('只给本地看'));

    await tester.enterText(find.byKey(const Key('companion-search')), '本地');
    await waitFor(tester, find.text('已排除 AI'));

    expect(find.text('只给本地看'), findsOneWidget);
    expect(find.text('已排除 AI'), findsOneWidget);
    expect(find.textContaining('AI 已读'), findsNothing);
  });

  testWidgets('2 倍字体下页面可滚动且没有布局溢出', (tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    await seed(tester, () async {
      await insertRecord(
        repository,
        id: 'today',
        createdAt: DateTime(2026, 11, 16, 9),
        title: '一段比较长的记录标题用来检查两倍字体下的换行',
        body: '正文也写得长一些，确保卡片在窄屏和两倍字体下不会把内容挤出边界。',
      );
      final photo = await insertPhoto(
        repository,
        id: 'photo',
        capturedAt: DateTime(2026, 11, 16),
      );
      await insertRecord(
        repository,
        id: 'photo-note',
        createdAt: DateTime(2026, 11, 16, 10),
        albumPhotoId: photo.id,
        body: '照片下也有一段比较长的文字补充，用来检查缩略图旁边的文字换行。',
      );
    });

    await tester.pumpWidget(
      wrap(repository, now: () => DateTime(2026, 11, 16, 20)),
    );
    await pumpUi(tester);
    await waitFor(tester, find.textContaining('今天写了 1 条'));

    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
  });
}
