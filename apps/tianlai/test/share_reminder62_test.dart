import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/local_follow_up.dart';
import 'package:tianlai/agent/review_reminders.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/share/share_inbox.dart';

import 'share_inbox_test.dart' show FakeShareInboxSource, batch;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final night = DateTime(2030, 12, 31, 23);
  final morning = DateTime(2031, 1, 1, 9);
  final later = DateTime(2031, 1, 1, 14);
  late Directory dir;
  late RecordRepository repo;
  late FollowUpStore store;
  final sent = <List<dynamic>>[];
  void Function()? onHandoff;

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${dir.path}/reminder.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    store = FollowUpStore(repo.agent);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('share62-');
    await open();
    sent.clear();
    onHandoff = null;
    messenger.setMockMethodCallHandler(ReviewReminders.channel, (call) async {
      if (call.method == 'status') return 'off';
      expect(call.method, 'background');
      sent.add(jsonDecode(call.arguments as String) as List);
      final change = onHandoff;
      onHandoff = null;
      // Android acknowledges the snapshot without waiting for SQLite.
      change?.call();
      return null;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(ReviewReminders.channel, null);
    await repo.close();
    await dir.delete(recursive: true);
  });

  Future<void> arm() => ReviewReminders.arm(
    repo.scheduler,
    isCurrent: () => true,
    now: () => DateTime(2030, 12, 31, 19),
  );

  Future<void> share() async {
    final source = FakeShareInboxSource()
      ..pending.add({
        ...batch(id: 'synthetic62', text: '合成摘录'),
        'reviewText': true,
      });
    final inbox = ShareInboxController(
      source: source,
      repository: repo,
      onDraft: (_) => fail('分享待办不应另存手札'),
      onFailure: fail,
      onReviewText: (text, id) async {
        final draft = LocalFollowUpDraft.fromText(text, batchId: id);
        await store.confirm(
          draft.review(excerpt: text, title: '归还画册', day: null, at: night),
          remind: true,
        );
        return null;
      },
    );
    await inbox.processPending();
    inbox.dispose();
    expect(source.acknowledged, ['synthetic62']);
  }

  test('交接期间跨过提醒时间，替换清单不重发已到期的另一条提醒', () async {
    await share();
    await store.save((title: '取画框', at: later), source: '手动填写', remind: true);
    final second = (await store.active()).last;
    var clock = morning.subtract(const Duration(milliseconds: 1));
    late Future<void> edit;
    onHandoff = () {
      clock = morning;
      edit = store.finish(second, done: true);
    };
    await ReviewReminders.arm(
      repo.scheduler,
      isCurrent: () => true,
      now: () => clock,
    );
    await edit;
    expect(sent.first, hasLength(2));
    expect(sent.last, isEmpty);
    expect(sent, hasLength(2));
  });

  for (final done in [true, false]) {
    test('分享待办重开后${done ? '完成' : '改期'}，系统先答复也要撤掉旧提醒', () async {
      await share();
      await repo.close();
      await open();
      final item = (await store.active()).single;
      late Future<void> edit;
      onHandoff = () {
        edit = done
            ? store.finish(item, done: true)
            : store.save(
                (title: item.task.title, at: later),
                source: item.source,
                original: item,
              );
      };
      await arm();
      await edit;
      expect(sent.first.single['due'], morning.millisecondsSinceEpoch);
      expect(sent.last.map((row) => row['due']), [
        if (!done) later.millisecondsSinceEpoch,
      ]);
      expect(sent, hasLength(2));
      expect(sent.toString(), isNot(contains('归还画册')));
    });
  }
}
