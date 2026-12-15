import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/conversation.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();

  group('本机回复的来源校验', () {
    late Directory dir;
    late String file;
    late RecordRepository repo;
    late Conversation chat;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tianlai-chat-provenance-');
      file = path.join(dir.path, 'test.db');
      repo = await RecordRepository.open(
        file,
        factory: databaseFactoryFfiNoIsolate,
      );
      chat = Conversation(repo);
    });

    tearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });

    Future<RecordEntry> save(
      String id,
      String body, {
      int? base,
      String? parent,
      bool allowAi = true,
    }) => repo.save(
      RecordDraft(
        id: 'test:$id:${base ?? 0}',
        scope: 'test:$id',
        entryId: id,
        targetId: base != null ? id : parent,
        baseRevision: base,
        kind: base != null
            ? DraftKind.edit
            : parent == null
            ? DraftKind.create
            : DraftKind.append,
        occurredAt: DateTime(2026, 11, 29),
        title: '标题$id',
        body: body,
        allowAi: allowAi,
      ),
    );

    Future<String> lookup(String? anchor, String query) async {
      final id = await chat.enqueue(anchor, query);
      await chat.replyLocally(id);
      return id;
    }

    test('全库查询保存每个命中的引用，改写和撤权只隐藏对应摘录', () async {
      await save('a', '共同关键词，原版甲');
      await save('b', '共同关键词，独立关键词，原版乙');
      await save('c', '共同关键词，原版丙');
      final mixed = await lookup(null, '共同关键词');
      final unrelated = await lookup(null, '独立关键词');
      final initial = (await chat.answerForSpeech(mixed))!;
      expect(initial, stringContainsInOrder(['原版甲', '原版乙', '原版丙']));
      final stored = (await repo.database.query(
        'companion_turns',
        where: 'id = ?',
        whereArgs: [mixed],
      )).single;
      expect(stored['answer'], isNull);
      expect(stored['context_hash'], isNot(contains('原版甲')));

      await save('a', '共同关键词，改版甲', base: 1);
      await save('c', '共同关键词，原版丙', base: 1, allowAi: false);
      await repo.close();
      repo = await RecordRepository.open(
        file,
        factory: databaseFactoryFfiNoIsolate,
      );
      chat = Conversation(repo);
      final turns = await chat.history(null);
      final old = turns.singleWhere((turn) => turn['id'] == mixed);
      expect(old['answer'], contains('原版乙'));
      for (final hidden in ['原版甲', '改版甲', '原版丙']) {
        expect(old['answer'], isNot(contains(hidden)));
      }
      expect(old['answer_notice'], contains('相关摘录已隐藏'));
      expect(await chat.answerForSpeech(mixed), old['answer']);
      expect(
        turns.singleWhere((turn) => turn['id'] == unrelated)['answer_notice'],
        isNull,
      );
      expect(await chat.answerForSpeech(unrelated), old['answer']);

      final next = (await chat.answerForSpeech(await lookup(null, '共同关键词')))!;
      expect(
        next,
        allOf(
          contains('改版甲'),
          contains('原版乙'),
          isNot(contains('原版甲')),
          isNot(contains('原版丙')),
        ),
      );
      expect((await repo.get('c')).body, contains('原版丙'));
      expect((await repo.history('a')).last.body, contains('原版甲'));
    });

    test('指定补充同时受主记录版本和权限约束，重授后旧摘录也不恢复', () async {
      await save('parent', '主记录');
      await save('child', '补充原文', parent: 'parent');
      final first = await lookup('child', '查补充');
      expect(await chat.answerForSpeech(first), contains('补充原文'));
      await save('parent', '主记录修订', base: 1);
      expect(await chat.answerForSpeech(first), isNull);
      final second = await lookup('child', '查当前补充');
      expect(await chat.answerForSpeech(second), contains('补充原文'));
      final pending = await chat.enqueue('child', '等待检索');
      await save('parent', '主记录修订', base: 2, allowAi: false);
      await expectLater(
        chat.replyLocally(pending),
        throwsA(isA<RecordConflict>()),
      );
      final view = await chat.view('child');
      expect(view.title, isNull);
      expect(
        view.turns.take(2).map((turn) => turn['answer']),
        everyElement(isNull),
      );
      expect(view.turns.last['status'], 'failed');
      await save('parent', '主记录修订', base: 3);
      expect(await chat.answerForSpeech(second), isNull);
      await chat.replyLocally(pending);
      expect(await chat.answerForSpeech(pending), contains('补充原文'));
    });

    test('旧版全库、旧版指定和损坏引用一律隐藏，空结果仍可确认', () async {
      await save('chosen', '当前来源');
      for (final (id, source, context) in [
        ('old-general', null, 'general'),
        ('old-scoped', 'chosen', null),
        ('bad-reference', null, 'local-v1:[["chosen",1,null]]'),
      ]) {
        await repo.database.insert('companion_turns', {
          'id': id,
          'thread_id': chat.thread(source),
          'source_id': source,
          'question': '用户原话',
          'answer': '没有出处的旧正文',
          'context_hash': context,
          'provider': '本机记录检索',
          'status': 'done',
          'created_at': 0,
        });
        expect(await chat.answerForSpeech(id), isNull);
      }
      final old = [
        ...await chat.history(null),
        ...await chat.history('chosen'),
      ];
      expect(old.map((row) => row['answer']), everyElement(isNull));
      expect(
        old.map((row) => row['answer_notice']),
        everyElement(contains('缺少可核对的来源')),
      );
      expect(old.map((row) => row['question']), everyElement('用户原话'));
      final noMatch = await lookup(null, '不存在的关键词');
      expect(await chat.answerForSpeech(noMatch), contains('没有找到这段文字'));
      final fresh = await lookup('chosen', '重新检索');
      expect(await chat.answerForSpeech(fresh), contains('当前来源'));
    });

    test('指定记录聊天只使用该场景的偏好，恢复自动后不再使用', () async {
      await save('chosen', '周末准备去看展');
      await repo.saveProfile(
        PersonalProfile(
          chatStyle: ReplyStyle.concise,
          recordStyle: ReplyStyle.detailed,
        ),
      );
      for (final detailed in [true, false]) {
        if (!detailed) {
          await repo.saveProfile(
            repo.profile.copyWith(recordStyle: ReplyStyle.automatic),
          );
        }
        final id = await chat.enqueue('chosen', '周末有什么安排？');
        await chat.reply(id, 'isolated-test', (messages) async {
          final prompt = messages.map((m) => m['content']).join();
          expect(prompt, isNot(contains('默认简短回答')));
          expect(prompt.contains('默认详细回答'), detailed);
          return '周末看展';
        });
      }
    });

    test('限定来源的后续回调排除旧快照，并拒绝提交等待期间已失效的回复', () async {
      await save('chosen', '旧记录正文');
      Future<String> reply(String question, ReplyProvider callback) async {
        final id = await chat.enqueue('chosen', question);
        await chat.reply(id, 'isolated-test', callback);
        return id;
      }

      final old = await reply('第一个问题', (_) async => '只依据旧正文的回复');
      await save('chosen', '修订后的正文', base: 1);
      expect(await chat.answerForSpeech(old), isNull);
      final pending = await chat.enqueue('chosen', '后续问题');
      final entered = Completer<List<ChatMessage>>();
      final result = Completer<String>();
      final task = chat.reply(pending, 'isolated-test', (messages) {
        entered.complete(messages);
        return result.future;
      });
      final failed = expectLater(task, throwsA(isA<RecordConflict>()));
      final messages = await entered.future;
      final contents = messages.map((message) => message['content']).join(' ');
      expect(contents, contains('修订后的正文'));
      expect(contents, isNot(contains('旧正文的回复')));
      expect(contents, isNot(contains('第一个问题')));
      await save('chosen', '撤权后的正文', base: 2, allowAi: false);
      result.complete('晚到的回复');
      await failed;
      expect(await chat.answerForSpeech(pending), isNull);
      expect((await chat.history('chosen')).last['status'], 'failed');
    });
  });
  test(
    'confirmed memory follows source and parent revisions across reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('tl-memory-');
      final file = path.join(dir.path, 'test.db');
      var repo = await RecordRepository.open(
        file,
        factory: databaseFactoryFfiNoIsolate,
      );
      try {
        RecordDraft draft(
          String id,
          String entry,
          DraftKind kind, {
          String? parent,
          int? base,
          bool allow = true,
        }) => RecordDraft(
          id: id,
          scope: id,
          entryId: entry,
          targetId: parent,
          baseRevision: base,
          kind: kind,
          occurredAt: DateTime(2026),
          body: id,
          allowAi: allow,
        );
        await repo.save(draft('first', 'parent', DraftKind.create));
        await repo.save(
          draft('addition', 'child', DraftKind.append, parent: 'parent'),
        );
        final initial = await CompanionMemoryStore.sourceOn(
          repo.database,
          'child',
        );
        await CompanionMemoryStore(repo.database).confirm(initial, '本人确认的内容');
        final pending = await Conversation(repo).enqueue('parent', '需要留存的问题');
        await repo.close();
        repo = await RecordRepository.open(
          file,
          factory: databaseFactoryFfiNoIsolate,
        );
        final chat = Conversation(repo);
        expect((await chat.history('parent')).single['status'], 'waiting');
        await chat.reply(pending, 'isolated-test', (messages) async => '合成回复');
        final completed = (await chat.history('parent')).single;
        expect(completed['answer'], '合成回复');
        final kept = await chat.saveWords(completed);
        expect(kept.body, '需要留存的问题');
        expect(kept.parentId, 'parent');
        expect((await chat.saveWords(completed)).id, kept.id);
        final next = await chat.enqueue('parent', '继续之前的问题');
        await chat.reply(next, 'isolated-test', (messages) async {
          expect(messages.any((m) => m['content'] == '合成回复'), isTrue);
          return '后续合成回复';
        });
        final store = CompanionMemoryStore(repo.database);
        final memory = (await store.list(forModel: true)).single;
        await store.confirm(initial, '本人修正', original: memory);
        final corrected = (await store.list(forModel: true)).single;
        expect(corrected.text, '本人修正');
        await store.stop(corrected);
        expect(await store.list(forModel: true), isEmpty);
        await store.confirm(
          initial,
          '仅当前来源使用',
          original: (await store.list()).single,
        );
        await repo.save(
          draft(
            'revoked',
            'parent',
            DraftKind.edit,
            parent: 'parent',
            base: 1,
            allow: false,
          ),
        );
        expect(await store.list(forModel: true), isEmpty);
        await expectLater(
          store.confirm(initial, '过期的内容'),
          throwsA(isA<RecordConflict>()),
        );
        await store.remove((await store.list()).single);
        expect(await store.list(), isEmpty);
        expect((await repo.get('child')).parentId, 'parent');
      } finally {
        await repo.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
