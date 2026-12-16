import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/share/share_inbox.dart';
import 'package:tianlai/share/shared_text.dart';

import 'share_inbox_test.dart' show FakeShareInboxSource, batch;

const _first = '周六下午带活动申请表。';
const _second = '下周一核对场地。';
const _sensitive = '验 证 码 12-34-56';
final _long = '这段超过五百字。' * 80;
final _original = '$_first\r\n$_sensitive\n$_second\n\n$_long';

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

String _editorText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField).last).controller!.text;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  testWidgets('点选整段、回原文换段、手动截取后核对待办', (tester) async {
    final results = <ShareSelection?>[];
    final appended = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                results.add(
                  await Navigator.of(context).push<ShareSelection>(
                    MaterialPageRoute(
                      builder: (_) => SharedTextReview(
                        _original,
                        onAppend: (text) {
                          appended.add(text);
                          return true;
                        },
                      ),
                    ),
                  ),
                );
              },
              child: const Text('查看分享'),
            ),
          ),
        ),
      ),
    );
    await _tap(tester, '查看分享');
    expect(_editorText(tester), _original);
    await _tap(tester, '从原文选一段');
    await _tap(tester, _long);
    expect(_editorText(tester), _long);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '核对并建待办'))
          .onPressed,
      isNull,
    );

    await _tap(tester, '回原文重选');
    await _tap(tester, _sensitive);
    expect(find.textContaining('请删除敏感内容'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, '追加到对话草稿'),
          )
          .onPressed,
      isNull,
    );

    await _tap(tester, '回原文重选');
    await _tap(tester, _first);
    expect(_editorText(tester), _first);
    await _tap(tester, '回原文重选');
    await _tap(tester, '手动截取原文');
    expect(_editorText(tester), _original);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_editorText(tester), _first);

    await _tap(tester, '回原文重选');
    await _tap(tester, _second);
    expect(results, isEmpty);
    expect(appended, isEmpty);
    await _tap(tester, '核对并建待办');
    expect(results, [(choice: ShareChoice.task, text: _second)]);
    expect(appended, isEmpty);
  });

  testWidgets('系统分享取消不落盘，确认只保存选中的段落', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('tianlai-share-selection-');
    final repo = (await tester.runAsync(
      () => RecordRepository.open(
        path.join(tmp.path, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      ),
    ))!;
    addTearDown(() async {
      await repo.close();
      await tmp.delete(recursive: true);
    });
    final source = FakeShareInboxSource();
    final drafts = <RecordDraft>[];
    final failures = <String>[];
    late BuildContext shell;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            shell = context;
            return const Scaffold(body: Text('首页'));
          },
        ),
      ),
    );
    final inbox = ShareInboxController(
      repository: repo,
      source: source,
      onDraft: drafts.add,
      onFailure: failures.add,
      onReviewText: (text, _) async {
        final result = await Navigator.of(shell).push<ShareSelection>(
          MaterialPageRoute(
            builder: (_) => SharedTextReview(text, onAppend: (_) => false),
          ),
        );
        return result?.choice == ShareChoice.note ? result!.text : null;
      },
    );
    addTearDown(inbox.dispose);

    Future<void> queue(String id) async {
      source.pending.add({
        ...batch(id: id, text: _original),
        'reviewText': true,
      });
      await inbox.processPending();
    }

    final cancelled = queue('cancelled');
    await tester.pumpAndSettle();
    await _tap(tester, '从原文选一段');
    await _tap(tester, _first);
    await _tap(tester, '取消');
    await tester.runAsync(() => cancelled);
    expect(await tester.runAsync(repo.listDrafts), isEmpty);

    final saved = queue('saved');
    await tester.pumpAndSettle();
    await _tap(tester, '从原文选一段');
    await _tap(tester, _second);
    await _tap(tester, '保存为手札草稿');
    await tester.runAsync(() => saved);
    expect(failures, isEmpty);
    expect(source.acknowledged, ['cancelled', 'saved']);
    expect(drafts.single.body, _second);
    final stored = (await tester.runAsync(repo.listDrafts))!.single;
    expect(stored.scope, 'share:saved');
    expect(stored.body, _second);
  });
}
