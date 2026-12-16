import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_editor.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/share/share_inbox.dart';
import 'package:tianlai/share/shared_text.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'share_inbox_test.dart' show FakeShareInboxSource, batch;

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late RecordRepository repo;
  Future<RecordRepository> open() => RecordRepository.open(
    '${dir.path}/share.sqlite',
    factory: databaseFactoryFfiNoIsolate,
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('share66-');
    repo = await open();
  });
  tearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });

  testWidgets('分享正式保存后隔日重投不再核对，相同原文的新分享仍可另存', (tester) async {
    const original = '合成备注\n周末看展 https://example.invalid/art';
    final yesterday = DateUtils.addDaysToDate(DateTime.now(), -1);
    Map<String, Object?> share(String id, DateTime at) => {
      ...batch(id: id, text: original, receivedAt: at.millisecondsSinceEpoch),
      'reviewText': true,
    };
    final first = share('first', yesterday);
    final source = FakeShareInboxSource()..pending.add(first);
    final reviewed = <String>[];
    final drafts = <RecordDraft>[];
    final failures = <String>[];
    Future<void> mount() => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: Text('入口')),
      ),
    );
    ShareInboxController inbox(BuildContext context) => ShareInboxController(
      repository: repo,
      source: source,
      onDraft: drafts.add,
      onFailure: failures.add,
      onReviewText: (text, id) async {
        reviewed.add(id);
        final selection = await Navigator.of(context).push<ShareSelection>(
          MaterialPageRoute(
            builder: (_) => SharedTextReview(text, onAppend: (_) => false),
          ),
        );
        return selection?.choice == ShareChoice.note ? selection!.text : null;
      },
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await mount();
    final before = inbox(tester.element(find.text('入口')));
    final receiving = before.processPending();
    await tester.pumpAndSettle();
    expect(failures, isEmpty);
    expect(find.byType(SharedTextReview), findsOneWidget);
    await tester.enterText(find.byType(TextField), '周末看展');
    expect(await repo.listDrafts(), isEmpty);
    expect(await repo.list(), isEmpty);
    await tap(find.text('保存为手札草稿'));
    await receiving;
    final draft = drafts.single;
    expect(draft.body, '周末看展');
    expect(draft.occurredAt, yesterday);
    expect(await repo.list(), isEmpty);
    final editing = openRecordEditor(
      tester.element(find.text('入口')),
      repo,
      recoveredDraft: draft,
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('record-body')), '周六去看展');
    await tap(find.text('保存').last);
    final saved = (await editing)!;
    expect(saved.body, '周六去看展');
    expect(await repo.listDrafts(), isEmpty);
    before.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await repo.close();
      repo = await open();
    });

    await mount();
    final after = inbox(tester.element(find.text('入口')));
    addTearDown(after.dispose);
    source.pending.add(first);
    final replay = after.processPending();
    await tester.pumpAndSettle();
    expect(reviewed, ['first']);
    expect(find.byType(SharedTextReview), findsNothing);
    await replay;
    expect(await repo.listDrafts(), isEmpty);
    expect((await repo.list()).single.id, saved.id);

    source.pending.add(share('second', DateTime.now()));
    final another = after.processPending();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '另记一份');
    await tap(find.text('保存为手札草稿'));
    expect(find.byType(SharedTextReview), findsNothing);
    await another;
    expect(reviewed, ['first', 'second']);
    expect(source.acknowledged, ['first', 'first', 'second']);
    expect(failures, isEmpty);
    final next = (await repo.listDrafts()).single;
    expect(next.body, '另记一份');
    expect(next.entryId, isNot(saved.id));
    expect((await repo.list()).single.body, '周六去看展');
  });
}
