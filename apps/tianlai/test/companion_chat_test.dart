import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/chat_screen.dart';
import 'package:tianlai/companion/conversation.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

const _speech = MethodChannel('app.yanzhen.tianlai/local_speech');
const _hiddenNotice = '来源已修订或撤回授权，相关摘录已隐藏。';

RecordDraft _draft(
  String entry,
  String body, {
  int? base,
  bool allowAi = true,
}) => RecordDraft(
  id: 'chat-ui:$entry:${base ?? 0}',
  scope: entry,
  entryId: entry,
  kind: base == null ? DraftKind.create : DraftKind.edit,
  targetId: base == null ? null : entry,
  baseRevision: base,
  occurredAt: DateTime(2026, 11, 29),
  body: body,
  allowAi: allowAi,
);

Finder _excerpt(String value) => find.byWidgetPredicate(
  (widget) =>
      widget is SelectableText && (widget.data?.contains(value) ?? false),
);

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'tianlai-companion-chat-',
    );
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<void> openChat(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ChatScreen(repository: repository),
      ),
    );
  }

  List<MethodCall> trackSpeech() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_speech, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_speech, null));
    return calls;
  }

  Future<void> send(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.tap(find.byTooltip('发送'));
  }

  testWidgets('1.1 的 390dp 发送箭头有足够对比且按钮与胶囊留有间距', (tester) async {
    trackSpeech();
    await openChat(tester);
    final input = find.byType(TextField);
    final arrow = find.byIcon(Icons.arrow_upward);
    final composer = find.ancestor(
      of: input,
      matching: find.byWidgetPredicate(
        (widget) => widget is Material && widget.shape is StadiumBorder,
      ),
    );
    final button = find.ancestor(
      of: arrow,
      matching: find.byWidgetPredicate(
        (widget) => widget is Material && widget.shape is CircleBorder,
      ),
    );
    void checkComposer() {
      final iconColor = IconTheme.of(tester.element(arrow)).color!;
      final fill = tester.widget<Material>(button).color!;
      final arrowLuminance = iconColor.computeLuminance();
      final fillLuminance = fill.computeLuminance();
      final contrast = arrowLuminance > fillLuminance
          ? (arrowLuminance + .05) / (fillLuminance + .05)
          : (fillLuminance + .05) / (arrowLuminance + .05);
      expect(contrast, greaterThanOrEqualTo(4.5));
      final outer = tester.getRect(composer);
      final inner = tester.getRect(button);
      expect(inner.size, const Size.square(48));
      expect(outer.right - inner.right, greaterThanOrEqualTo(8));
      expect(inner.top - outer.top, greaterThanOrEqualTo(8));
      expect(outer.bottom - inner.bottom, greaterThanOrEqualTo(8));
      expect(find.byTooltip('发送').hitTestable(), findsOneWidget);
    }

    checkComposer();
    await tester.showKeyboard(input);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    checkComposer();
    expect(tester.getBottomRight(composer).dy, lessThan(844 - 300));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('发送后成功展示并自动朗读，撤权时隐藏并停止相关朗读', (tester) async {
    final calls = trackSpeech();
    final chat = Conversation(repository);
    await tester.runAsync(() async {
      await repository.save(_draft('coast', '北岸的一段原始摘录'));
      await repository.save(_draft('other', '松林的独立摘录'));
      await chat.replyLocally(await chat.enqueue(null, '松林'));
      await repository.database.insert('companion_turns', {
        'id': 'legacy',
        'thread_id': 'general',
        'question': '旧版问题',
        'answer': '旧版私密摘录',
        'context_hash': 'general',
        'status': 'done',
        'provider': '本机记录检索',
        'created_at': 0,
      });
    });
    await openChat(tester);
    await _waitFor(tester, _excerpt('松林的独立摘录'));
    expect(find.text('旧回复缺少可核对的来源，已隐藏。'), findsOneWidget);
    expect(_excerpt('旧版私密摘录'), findsNothing);

    await tester.tap(find.byTooltip('开启离线朗读'));
    await send(tester, '北岸');
    await _waitFor(tester, _excerpt('北岸的一段原始摘录'));
    expect(tester.takeException(), isNull);
    expect(
      calls.where((call) => call.method == 'read').single.arguments,
      contains('北岸的一段原始摘录'),
    );

    await tester.runAsync(
      () => repository.save(_draft('unrelated', '路上见到一朵花')),
    );
    await tester.pump();
    await _waitFor(tester, _excerpt('北岸的一段原始摘录'));
    expect(calls.where((call) => call.method == 'stop'), isEmpty);

    await tester.runAsync(
      () => repository.save(
        _draft('coast', '北岸的一段原始摘录', base: 1, allowAi: false),
      ),
    );
    await _waitFor(tester, find.text(_hiddenNotice));
    expect(_excerpt('北岸的一段原始摘录'), findsNothing);
    expect(_excerpt('松林的独立摘录'), findsOneWidget);
    expect(calls.where((call) => call.method == 'stop'), hasLength(1));
    expect(find.text('试听 · AI 朗读'), findsOneWidget);

    await send(tester, '北岸');
    const noResult = '本机已授权的记录里没有找到这段文字。';
    await _waitFor(tester, _excerpt(noResult));
    final reads = calls.where((call) => call.method == 'read').toList();
    expect(reads, hasLength(2));
    expect(reads.last.arguments, noResult);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('手动试听按回复 ID 再查来源，旧界面快照不进入朗读通道', (tester) async {
    final calls = trackSpeech();
    await tester.runAsync(() async {
      await repository.save(_draft('source', '溪流的旧摘录'));
      final chat = Conversation(repository);
      await chat.replyLocally(await chat.enqueue(null, '溪流'));
    });
    await openChat(tester);
    final read = find.text('试听 · AI 朗读');
    await _waitFor(tester, read);
    // 直接写入，保留旧按钮来覆盖点击时的校验。
    await tester.runAsync(
      () => repository.database.update(
        'entries',
        {'revision': 2, 'body': '溪流的新正文'},
        where: 'id = ?',
        whereArgs: ['source'],
      ),
    );
    expect(read, findsOneWidget);
    await tester.tap(read);
    await _waitFor(tester, find.text(_hiddenNotice));
    expect(read, findsNothing);
    expect(calls.where((call) => call.method == 'read'), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
