import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();

  test('旧库升级保留称呼，不补写历史，保存和撤销只记真实变化，重开和删除不串库', () async {
    final dir = await Directory.systemTemp.createTemp('profile-changes-');
    addTearDown(() => dir.delete(recursive: true));
    Future<RecordRepository> open(String name) => RecordRepository.open(
      path.join(dir.path, name),
      factory: databaseFactoryFfiNoIsolate,
    );
    var a = await open('a');
    addTearDown(() => a.close());
    await a.saveProfile(PersonalProfile(address: '之前的称呼'));
    await a.database.execute('DROP TABLE local_profile_changes');
    await a.database.setVersion(22);
    await a.close();
    a = await open('a');
    final original = a.profile;
    expect(original.address, '之前的称呼');
    expect(await ProfileChange.list(a.database), isEmpty);
    await a.saveProfile(
      original.copyWith(
        address: '现在的称呼',
        albumName: '只作显示',
        chatStyle: ReplyStyle.concise,
      ),
    );
    final chosen = a.profile;
    await expectLater(
      a.saveProfile(original, expectedRevision: original.revision),
      throwsA(isA<ProfileChanged>()),
    );
    await a.saveProfile(chosen.copyWith(readerName: '未来读者'));
    expect(await ProfileChange.list(a.database), hasLength(2));
    await a.saveProfile(a.profile.copyWith(chatStyle: ReplyStyle.automatic));
    await a.close();
    a = await open('a');
    final history = await ProfileChange.list(a.database);
    expect(history.map((h) => h.choice), ['automatic', 'concise', 'changed']);
    final saved = jsonEncode(await a.database.query('local_profile_changes'));
    for (final private in ['之前的称呼', '现在的称呼', '只作显示', '未来读者']) {
      expect(saved, isNot(contains(private)));
    }
    final b = await open('b');
    addTearDown(b.close);
    expect(await ProfileChange.list(b.database), isEmpty);
    await history.first.remove(a.database);
    expect((await ProfileChange.list(a.database)).length, 2);
    expect(a.profile.chatStyle, ReplyStyle.automatic);
    expect(a.profile.address, '现在的称呼');
  });
}
