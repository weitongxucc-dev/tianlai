import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/local_follow_up.dart';
import 'package:tianlai/records/record_repository.dart';

// Run twice with the same fresh TL_FOLLOW_UP_RUN (32 hex digits) and
// TL_FOLLOW_UP_PHASE=write then read. Without these, use two normal opens.
void main() {
  sqfliteFfiInit();
  test('分享确认提交后丢失返回值，重投找回同一件待办', () async {
    final token = Platform.environment['TL_FOLLOW_UP_RUN'];
    final phase = Platform.environment['TL_FOLLOW_UP_PHASE'];
    if (token != null) {
      expect(token, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(phase, anyOf('write', 'read'));
    }
    final dir = token == null
        ? await Directory.systemTemp.createTemp('follow-up-process-')
        : Directory(
            path.join(Directory.systemTemp.path, 'follow-up-process-$token'),
          );
    if (token != null && phase == 'write') {
      expect(await dir.exists(), isFalse);
      await dir.create();
    }
    final file = path.join(dir.path, 'records.sqlite');
    Future<RecordRepository> open() =>
        RecordRepository.open(file, factory: databaseFactoryFfiNoIsolate);
    const text = '周五交还绘画工具';
    final request = LocalFollowUpDraft.fromText(
      text,
      batchId: 'share-1',
    ).review(excerpt: text, title: '归还画笔', at: null, day: '2029-01-05');
    final marker = File(path.join(dir.path, 'writer.pid'));
    if (token == null || phase == 'write') {
      final writer = await open();
      await marker.writeAsString('$pid', flush: true);
      await FollowUpStore(writer.agent).confirm(request);
      if (token != null) {
        // Let the test process exit with the database still open. No receipt
        // or task identifier is exchanged with the reader.
        debugPrint('writer pid=$pid');
        return;
      }
      await writer.close();
    }
    if (token != null) {
      expect(await marker.readAsString(), isNot('$pid'));
      debugPrint('reader pid=$pid');
    }
    expect(await File(file).exists(), isTrue);
    addTearDown(() => dir.delete(recursive: true));
    final reader = await open();
    addTearDown(reader.close);
    final store = FollowUpStore(reader.agent);
    final before = (await store.active()).single;
    final receipt = await store.confirm(request);
    expect(receipt.replayed, isTrue);
    expect(receipt.taskId, before.task.id);
    expect((await reader.agent.tasks()).single, before.task);
    expect(before.day, '2029-01-05');
    expect(before.task.inputJson, isNot(contains(text)));
  });
}
