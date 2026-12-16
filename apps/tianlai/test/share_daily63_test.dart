import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/local_follow_up.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/share/share_inbox.dart';

import 'share_inbox_test.dart' show FakeShareInboxSource, batch;

void main() {
  sqfliteFfiInit();

  test('重开后已存手札的分享不再核对，同一链接重新分享仍能确认建待办', () async {
    final dir = await Directory.systemTemp.createTemp('share63-');
    addTearDown(() => dir.delete(recursive: true));
    Future<RecordRepository> open() => RecordRepository.open(
      '${dir.path}/share.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    const original = '画册目录 https://example.invalid/books';
    const edited = '借阅清单 https://example.invalid/books';
    Map<String, Object?> share(String id) => {
      ...batch(id: id, text: original),
      'reviewText': true,
    };
    final source = FakeShareInboxSource()..pending.add(share('first'));
    final failures = <String>[];
    final saved = <String>[];
    final first = await open();
    final inbox = ShareInboxController(
      repository: first,
      source: source,
      onDraft: (draft) => saved.add(draft.id),
      onFailure: failures.add,
      onReviewText: (text, id) async => edited,
    );
    try {
      await inbox.processPending();
      expect(saved, hasLength(1));
    } finally {
      inbox.dispose();
      await first.close();
    }

    final repo = await open();
    addTearDown(repo.close);
    final store = FollowUpStore(repo.agent);
    final reviewed = <String>[];
    final reopened = ShareInboxController(
      repository: repo,
      source: source,
      onDraft: (draft) => saved.add(draft.id),
      onFailure: failures.add,
      onReviewText: (text, id) async {
        reviewed.add(id);
        final draft = LocalFollowUpDraft.fromText(text, batchId: id);
        await store.confirm(
          draft.review(excerpt: text, title: '查阅画册', day: null, at: null),
        );
        return null;
      },
    );
    addTearDown(reopened.dispose);
    source.pending.add(share('first'));
    await reopened.processPending();
    expect(reviewed, isEmpty);
    expect(await store.active(), isEmpty);

    source.pending.add(share('again'));
    await reopened.processPending();
    expect(failures, isEmpty);
    expect(reviewed, ['again']);
    expect((await store.active()).single.task.title, '查阅画册');
    expect(source.acknowledged, ['first', 'first', 'again']);
    final remaining = (await repo.listDrafts()).single;
    expect(remaining.id, saved.single);
    expect(remaining.body, edited);
  });
}
