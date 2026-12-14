import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/sync/media_cloud_sync.dart';
import 'package:tianlai/sync/sync_queue.dart';

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory directory;
  late Database database;
  late LocalSyncStore store;
  late HttpServer server;
  late HttpClient client;
  late List<String> requests;
  late Map<String, List<int>> objects;
  late Map<String, SyncMediaState?> transferStates;
  late Completer<void> downloading;
  late Completer<void> resumeDownload;
  late SupabaseSyncConfig config;
  const media = 'photo-1';
  const owner = 'owner-1';
  final bytes = List.generate(20000, (index) => index % 251);
  final digest = sha256.convert(bytes).toString();

  MediaCloudSync storage() =>
      MediaCloudSync(store, config: config, client: client);
  File file(String name) => File(p.join(directory.path, name));

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-media-sync-');
    database = await databaseFactoryFfiNoIsolate.openDatabase(
      p.join(directory.path, 'sync.sqlite'),
    );
    await LocalSyncStore.createSchema(database);
    store = LocalSyncStore(database);
    client = HttpClient();
    requests = [];
    objects = {};
    transferStates = {};
    downloading = Completer<void>();
    resumeDownload = Completer<void>();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = SupabaseSyncConfig(
      projectUrl: 'http://${server.address.host}:${server.port}',
      publishableKey: 'test-publishable',
      ownerId: owner,
      accessToken: 'test-access-token',
    );
    server.listen((request) async {
      final call = '${request.method} ${request.uri.path}';
      requests.add(call);
      final response = request.response;
      final segments = request.uri.pathSegments;
      if (segments.length != 6 ||
          segments.take(5).join('/') != 'storage/v1/object/user-media/$owner' ||
          request.headers.value('authorization') !=
              'Bearer test-access-token' ||
          request.headers.value('apikey') != 'test-publishable') {
        response.statusCode = 403;
      } else {
        final id = segments.last;
        transferStates[call] = (await store.media(id))?.state;
        if (request.method == 'POST') {
          final incoming = await request.expand((chunk) => chunk).toList();
          if (objects.containsKey(id)) {
            response.statusCode = 409;
          } else {
            objects[id] = incoming;
            response.statusCode = 200;
          }
        } else if (request.method == 'GET' && objects.containsKey(id)) {
          final data = objects[id]!;
          if (id == 'paused') {
            response.bufferOutput = false;
            response.add(data.take(8000).toList());
            await response.flush();
            downloading.complete();
            await resumeDownload.future;
            response.add(data.skip(8000).toList());
          } else {
            response.add(data);
          }
        } else {
          response.statusCode = 404;
        }
      }
      await response.close();
    });
  });

  tearDown(() async {
    if (!resumeDownload.isCompleted) resumeDownload.complete();
    client.close(force: true);
    await server.close(force: true);
    await database.close();
    await directory.delete(recursive: true);
  });

  test(
    'legacy ready is not consent and persisted selections alone reach Storage',
    () async {
      await store.bindOwner(owner, projectUrl: config.projectUrl);
      await RecordingStore.createSchema(database);
      for (final id in [media, 'other', 'link']) {
        final f = await file(id).writeAsBytes(bytes);
        await database.insert('media_originals', {
          'id': id,
          'kind': id == 'link' ? 'link' : 'image',
          'path': f.path,
          'bytes': bytes.length,
          'sha256': digest,
          'mime': 'image/png',
          'created_at': 1,
          'duration_ms': 0,
        });
      }
      await store.setMediaState(
        mediaId: media,
        operationId: 'media-upload:$media',
        state: SyncMediaState.ready,
      );
      expect((await MediaCloudSync.originalsOn(database)).map((v) => v.state), [
        null,
        null,
      ]);
      await storage().uploadSelected();
      expect(requests, isEmpty);
      await storage().selectOriginal(media, true);
      await MediaCloudSync(store).uploadSelected();
      expect(requests, isEmpty);
      await storage().uploadSelected();
      await storage().uploadSelected();
      expect(requests, ['POST /storage/v1/object/user-media/$owner/$media']);
      expect(
        (await MediaCloudSync.originalsOn(
          database,
        )).firstWhere((v) => v.id == media).state,
        SyncMediaState.ready,
      );
      await storage().selectOriginal(media, false);
      expect(
        (await MediaCloudSync.originalsOn(
          database,
        )).every((v) => v.state == null),
        isTrue,
      );
      expect(await file(media).readAsBytes(), bytes);
      expect(objects[media], bytes);
    },
  );

  test(
    'only explicitly selected and verified originals reach the private bucket',
    () async {
      await store.bindOwner(owner, projectUrl: config.projectUrl);
      final original = await file('original').writeAsBytes(bytes);
      expect(
        await storage().upload(
          mediaId: media,
          original: original,
          expectedSha256: digest,
        ),
        isNull,
      );
      expect(requests, isEmpty);
      expect(await store.media(media), isNull);

      final failed = await storage().upload(
        mediaId: media,
        original: original,
        expectedSha256: '0' * 64,
        selected: true,
      );
      expect(failed?.state, SyncMediaState.failed);
      expect(requests, isEmpty);
      final missing = await storage().upload(
        mediaId: 'missing',
        original: file('missing'),
        expectedSha256: digest,
        selected: true,
      );
      expect(missing?.state, SyncMediaState.failed);
      expect(requests, isEmpty);

      final result = await storage().upload(
        mediaId: media,
        original: original,
        expectedSha256: digest,
        selected: true,
      );
      final upload = 'POST /storage/v1/object/user-media/$owner/$media';
      expect(requests, [upload]);
      expect(transferStates[upload], SyncMediaState.uploading);
      expect(objects[media], bytes);
      expect(result?.state, SyncMediaState.ready);
      expect(result?.bytes, bytes.length);
      expect(result?.sha256, digest);
      expect(result?.operationId, failed?.operationId);
      expect(await original.readAsBytes(), bytes);
    },
  );

  test(
    'repeated uploads verify existing objects and preserve different originals',
    () async {
      await store.bindOwner(owner, projectUrl: config.projectUrl);
      final original = await file('original').writeAsBytes(bytes);
      objects[media] = bytes;
      expect(
        (await storage().upload(
          mediaId: media,
          original: original,
          expectedSha256: digest,
          selected: true,
        ))?.state,
        SyncMediaState.ready,
      );
      objects[media] = [42];
      expect(
        (await storage().upload(
          mediaId: media,
          original: original,
          expectedSha256: digest,
          selected: true,
        ))?.state,
        SyncMediaState.failed,
      );
      expect(requests.map((call) => call.split(' ').first), [
        'POST',
        'GET',
        'POST',
        'GET',
      ]);
      expect(objects[media], [42]);
      expect(await original.readAsBytes(), bytes);
    },
  );

  test(
    'download publishes only the full verified file, then marks ready',
    () async {
      await store.bindOwner(owner, projectUrl: config.projectUrl);
      objects['paused'] = bytes;
      final target = file('restore/照片.jpg');
      final transfer = storage().download(
        mediaId: 'paused',
        destination: target,
        expectedSha256: digest,
      );
      await downloading.future;
      expect(await target.exists(), false);
      expect((await store.media('paused'))?.state, SyncMediaState.uploading);
      resumeDownload.complete();
      expect((await transfer)?.state, SyncMediaState.ready);
      expect(await target.readAsBytes(), bytes);
      expect(await target.parent.list().toList(), hasLength(1));
      expect(requests, ['GET /storage/v1/object/user-media/$owner/paused']);
    },
  );

  test('corrupt bytes are rejected and the same operation can retry', () async {
    await store.bindOwner(owner, projectUrl: config.projectUrl);
    final target = file('target');
    objects[media] = [1, 2, 3];
    final failed = await storage().download(
      mediaId: media,
      destination: target,
      expectedSha256: digest,
    );
    expect(failed?.state, SyncMediaState.failed);
    expect(await target.exists(), false);
    expect(
      await directory
          .list()
          .where(
            (item) => p.basename(item.path).startsWith('.tianlai-download-'),
          )
          .toList(),
      isEmpty,
    );
    objects[media] = bytes;
    final ready = await storage().download(
      mediaId: media,
      destination: target,
      expectedSha256: digest,
    );
    expect(ready?.operationId, failed?.operationId);
    expect(ready?.state, SyncMediaState.ready);
    expect(await target.readAsBytes(), bytes);
  });

  test('退出后迟到的原件不发布，临时副本清理并保留重试状态', () async {
    await store.bindOwner(owner, projectUrl: config.projectUrl);
    var active = true;
    config = SupabaseSyncConfig(
      projectUrl: config.projectUrl,
      publishableKey: config.publishableKey,
      ownerId: owner,
      accessToken: config.accessToken,
      isActive: () => active,
    );
    objects['paused'] = bytes;
    final target = file('late-photo');
    final transfer = storage().download(
      mediaId: 'paused',
      destination: target,
      expectedSha256: digest,
    );
    await downloading.future.timeout(const Duration(seconds: 5));
    active = false;
    resumeDownload.complete();
    await expectLater(transfer, throwsA(isA<SyncSessionEnded>()));
    expect(await target.exists(), isFalse);
    expect((await store.media('paused'))?.state, SyncMediaState.pending);
    expect(
      await directory
          .list()
          .where((f) => p.basename(f.path).startsWith('.tianlai-download-'))
          .toList(),
      isEmpty,
    );
    await expectLater(
      storage().download(
        mediaId: 'paused',
        destination: target,
        expectedSha256: digest,
      ),
      throwsA(isA<SyncSessionEnded>()),
    );
    expect(requests, hasLength(1));
  });

  test('an original created during download is never replaced', () async {
    await store.bindOwner(owner, projectUrl: config.projectUrl);
    objects['paused'] = bytes;
    final target = file('existing');
    final transfer = storage().download(
      mediaId: 'paused',
      destination: target,
      expectedSha256: digest,
    );
    await downloading.future;
    await target.writeAsBytes([1, 2, 3]);
    resumeDownload.complete();
    expect((await transfer)?.state, SyncMediaState.failed);
    expect(await target.readAsBytes(), [1, 2, 3]);
  });

  test(
    'offline, unconfigured and owner mismatch make no Storage request',
    () async {
      final original = await file('original').writeAsBytes(bytes);
      expect(
        await storage().upload(
          mediaId: media,
          original: original,
          expectedSha256: digest,
          selected: true,
          online: false,
        ),
        isNull,
      );
      expect(
        await storage().download(
          mediaId: media,
          destination: file('restore'),
          expectedSha256: digest,
          online: false,
        ),
        isNull,
      );
      expect(
        await MediaCloudSync(store, client: client).download(
          mediaId: media,
          destination: file('restore'),
          expectedSha256: digest,
        ),
        isNull,
      );
      expect(await store.boundOwner(), isNull);
      await expectLater(
        storage().upload(
          mediaId: media,
          original: original,
          expectedSha256: digest,
          selected: true,
        ),
        throwsA(isA<SyncInputRejected>()),
      );
      expect(await store.boundOwner(), isNull);
      await store.bindOwner('different-owner', projectUrl: config.projectUrl);
      await expectLater(
        storage().upload(
          mediaId: media,
          original: original,
          expectedSha256: digest,
          selected: true,
        ),
        throwsA(isA<SyncOwnerMismatch>()),
      );
      expect(await store.media(media), isNull);
      expect(requests, isEmpty);
    },
  );
}
