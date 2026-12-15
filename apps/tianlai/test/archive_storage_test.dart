import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/connectors/connector_credential_store.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/archive_identity.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/supabase_session_store.dart';
import 'package:tianlai/sync/sync_queue.dart';
import 'package:tianlai/sync/supabase_auth.dart';

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final factory = databaseFactoryFfiNoIsolate;
  late Directory root;
  late HttpServer server;
  late String url;
  late String subject;
  late List<RecordRepository> opened;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai-accounts-');
    opened = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = 'http://${server.address.host}:${server.port}';
    server.listen((req) async {
      await req.drain();
      req.response.write(
        jsonEncode({
          'access_token': 'short-lived',
          'refresh_token': 'fake',
          'expires_in': 3600,
          'user': {'id': subject, 'email': 'shared@example.test'},
        }),
      );
      await req.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    for (final repo in opened) {
      if (repo.database.isOpen) await repo.close();
    }
    await root.delete(recursive: true);
  });

  Future<VerifiedLogin> login(
    String user, {
    String path = '',
    DateTime Function()? now,
  }) {
    subject = user;
    return SupabaseAuthClient(
      projectUrl: '$url$path',
      publishableKey: 'fixture',
      now: now,
    ).loginWithPassword('shared@example.test', 'fixture');
  }

  Future<RecordRepository> enter(VerifiedLogin login) async {
    final repo = await RecordRepository.openAccount(
      root,
      login,
      factory: factory,
    );
    opened.add(repo);
    return repo;
  }

  Future<void> write(RecordRepository repo, String name) async {
    await repo.saveProfile(PersonalProfile(address: name));
    final originals = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final image = await File(
      p.join(originals.path, 'same.jpg'),
    ).writeAsBytes(utf8.encode(name));
    await repo.attachments.registerCopied(
      id: 'same-photo',
      filePath: image.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: 'same.jpg',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    await repo.save(
      RecordDraft(
        id: 'same-op',
        scope: 'same-draft',
        kind: DraftKind.create,
        entryId: 'same-entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2025, 8, 1),
        attachmentIds: const ['same-photo'],
        title: '同名',
        body: name,
      ),
    );
  }

  Future<void> check(RecordRepository repo, String name) async {
    expect(repo.profile.address, name);
    expect((await repo.get('same-entry')).body, name);
    expect(
      (await repo.sync.get('same-op'))!.status,
      SyncOperationStatus.pending,
    );
    final links = await repo.database.query(
      'entry_media',
      where: 'entry_id = ?',
      whereArgs: ['same-entry'],
    );
    expect(links.single['media_id'], 'same-photo');
    final media = await repo.attachments.get('same-photo');
    final bytes = await File(media.path).readAsBytes();
    expect(bytes, utf8.encode(name));
    expect(media.sha256, sha256.convert(bytes).toString());
  }

  test('同邮箱同对象编号，甲 → 乙 → 甲，并隔离另一项目的同一主体', () async {
    final first = await enter(await login('person-A'));
    final original = first.database.path;
    expect(original, isNot(contains('person-A')));
    await write(first, '北风');
    final backup = File(p.join(root.path, 'backup.zip'));
    await LocalBackupStore(first).exportTo(backup);
    await first.close();
    final second = await enter(await login('person-B'));
    expect(await second.list(), isEmpty);
    expect(second.profile.address, isEmpty);
    expect(await second.attachments.find('same-photo'), isNull);
    expect(
      second.recordings.directory.path,
      isNot(first.recordings.directory.path),
    );
    await write(second, '月色');
    await check(second, '月色');
    await second.close();
    final third = await enter(await login('person-A', path: '/separate'));
    expect(await third.list(), isEmpty);
    await expectLater(
      LocalBackupStore(third).previewImport(backup),
      throwsA(isA<RecordConflict>()),
    );
    await expectLater(
      LocalBackupStore(third).importFrom(backup),
      throwsA(isA<RecordConflict>()),
    );
    expect(await third.list(), isEmpty);
    await third.close();
    final back = await enter(await login('person-A', path: '/'));
    expect(back.database.path, original);
    await check(back, '北风');
    await back.close();
    await check(await enter(await login('person-B')), '月色');
  });

  test('旧本机库原地核对，重启后保留绝对路径、原件、时间和关联', () async {
    final local = await RecordRepository.openLocal(root, factory: factory);
    opened.add(local);
    await write(local, '南山');
    final old = await local.attachments.get('same-photo');
    await local.close();
    final ticket = await login('person-A');
    await expectLater(enter(ticket), throwsA(isA<SyncInputRejected>()));
    final legacy = await RecordRepository.openLocal(root, factory: factory);
    opened.add(legacy);
    await check(legacy, '南山');
    await legacy.sync.bindOwner('person-A', projectUrl: url);
    await legacy.close();
    final other = await enter(await login('person-B'));
    expect(await other.list(), isEmpty);
    await other.close();
    final original = await enter(await login('person-A'));
    expect(original.database.path, local.database.path);
    expect((await original.attachments.get('same-photo')).path, old.path);
    expect((await original.get('same-entry')).occurredAt, DateTime(2025, 8, 1));
    await check(original, '南山');
  });

  test('只有新登录可开库，过期拒绝，目录与库内归属不符时不覆盖', () async {
    final stale = await login('alias', now: () => DateTime.utc(2001));
    await expectLater(enter(stale), throwsA(isA<SyncInputRejected>()));
    expect(await root.list().isEmpty, isTrue);
    final signed = await login('../../outside');
    expect(
      SupabaseAuthSession.fromJson(signed.toJson()),
      isNot(isA<VerifiedLogin>()),
    );
    final repo = await enter(signed);
    expect(p.isWithin(root.path, repo.database.path), isTrue);
    await repo.database.update(
      'sync_settings',
      {'value': 'unrelated'},
      where: 'key = ?',
      whereArgs: ['owner_id'],
    );
    await repo.close();
    await expectLater(enter(signed), throwsA(isA<SyncInputRejected>()));
  });

  test('分区会话独立清除，错放的凭据不可用，旧会话槽互不影响', () async {
    const channel = MethodChannel('app.yanzhen.tianlai/supabase_session');
    final saved = <String, String>{};
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(channel, (call) async {
      final scope = call.method.endsWith('Account')
          ? call.arguments['scope'] as String
          : 'legacy';
      switch (call.method) {
        case 'readAccount':
        case 'read':
          return saved[scope];
        case 'saveAccount':
          saved[scope] = call.arguments['session'] as String;
        case 'save':
          saved[scope] = call.arguments as String;
        case 'clearAccount':
        case 'clear':
          saved.remove(scope);
        default:
          fail(call.method);
      }
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(channel, null));
    final project = SupabaseProject(projectUrl: url, publishableKey: 'fixture');
    final a = await login('A');
    final first = await enter(a);
    final b = await login('B');
    final second = await enter(b);
    final aStore = sessionStoreForArchive(first.credentialScope);
    final bStore = sessionStoreForArchive(second.credentialScope);
    await supabaseSessionDevice.save(await login('local'));
    await aStore.save(a);
    expect(await CloudSync(second, project: project).storedSession(), isNull);
    await expectLater(bStore.save(a), throwsA(isA<SupabaseAuthError>()));
    saved[second.credentialScope!] = saved[first.credentialScope!]!;
    expect(await bStore.read(), isNull);
    await bStore.save(b);
    expect(
      (await CloudSync(first, project: project).storedSession())!.ownerId,
      'A',
    );
    await CloudSync(first, project: project).logout();
    expect(await aStore.read(), isNull);
    expect(
      (await CloudSync(second, project: project).storedSession())!.ownerId,
      'B',
    );
    expect((await supabaseSessionDevice.read())!.ownerId, 'local');
    await supabaseSessionDevice.clear();
    expect((await bStore.read())!.ownerId, 'B');
  });

  test('Agent 只选当前资料库的模型，重新打开、清除、修改均互不影响', () async {
    const channel = MethodChannel('app.yanzhen.tianlai/ai_config');
    final saved = <String, Map<String, String>>{};
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(channel, (call) async {
      final args = Map<String, String>.from(call.arguments as Map);
      final scope = args.remove('scope')!;
      switch (call.method) {
        case 'readAccount':
          return saved[scope] ?? <String, String>{};
        case 'saveAccount':
          saved.putIfAbsent(scope, () => {}).addAll(args);
        case 'clearAccount':
          saved.remove(scope);
        default:
          fail(call.method);
      }
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(channel, null));
    final a = await enter(await login('person-A'));
    final b = await enter(await login('person-B'));
    await a.aiConfig.save(
      minimaxApiKey: 'fixture-a',
      minimaxCloneApiKey: 'fixture-a-clone',
      minimaxTtsModel: 'voice-a',
      minimaxBaseUrl: 'https://a.test',
    );
    expect((await b.agent.availability()).configured, isFalse);
    await b.aiConfig.save(
      deepseekApiKey: 'fixture-b',
      deepseekBaseUrl: 'https://b.test',
    );
    expect((await a.agent.availability()).name, 'MiniMax');
    expect((await b.agent.availability()).name, 'DeepSeek');
    expect((await b.aiConfig.read()).minimaxCloneApiKey, isNull);
    expect((await a.aiConfig.read()).deepseekApiKey, isNull);
    await a.close();
    await b.aiConfig.clear();
    expect((await b.agent.availability()).configured, isFalse);
    final reopened = await enter(await login('person-A'));
    final config = await reopened.aiConfig.read();
    expect(config.minimaxApiKey, 'fixture-a');
    expect(config.minimaxCloneApiKey, 'fixture-a-clone');
    expect(config.minimaxBaseUrl, 'https://a.test');
    expect(config.minimaxTtsModel, 'voice-a');
    expect(saved.keys, [reopened.credentialScope]);
  });

  test('连接器同名凭据按目录分区，旧库继续使用原键', () async {
    const channel = MethodChannel('fixture/credentials');
    final saved = <String, Map>{};
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(channel, (call) async {
      final id = call.arguments['connectorId'] as String;
      expect(id, matches(RegExp(r'^[A-Za-z0-9_-]{1,128}$')));
      if (call.method == 'write') saved[id] = call.arguments['secrets'] as Map;
      if (call.method == 'delete') saved.remove(id);
      return call.method == 'read' ? saved[id] : null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(channel, null));
    const a = DeviceConnectorCredentialStore(
      channel: channel,
      archiveScope: 'first',
    );
    const b = DeviceConnectorCredentialStore(
      channel: channel,
      archiveScope: 'second',
    );
    const legacy = DeviceConnectorCredentialStore(channel: channel);
    await legacy.write('calendar', {'token': 'local'});
    await a.write('calendar', {'token': 'A'});
    expect(await b.read('calendar'), isNull);
    await b.write('calendar', {'token': 'B'});
    await b.delete('calendar');
    expect(await a.read('calendar'), {'token': 'A'});
    expect(await legacy.read('calendar'), {'token': 'local'});
    expect(saved.containsKey('calendar'), isTrue);
  });

  test('项目区分路径、端口和协议，忽略域名大小写与末尾斜杠', () {
    expect(
      syncProjectId('https://A.test:443/base/'),
      syncProjectId('https://a.test/base'),
    );
    expect({
      for (final url in [
        'https://a.test/base',
        'https://a.test/other',
        'http://a.test/base',
        'https://a.test:8080/base',
      ])
        syncProjectId(url),
    }, hasLength(4));
    for (final invalid in [
      '',
      '/local',
      'https://user@a.test',
      'https://a.test?token',
    ]) {
      expect(() => syncProjectId(invalid), throwsFormatException);
    }
  });
}
