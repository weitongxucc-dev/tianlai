import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/sync/agent_cloud_sync.dart';
import 'package:tianlai/sync/cloud_sync.dart';
import 'package:tianlai/sync/local_sync.dart';
import 'package:tianlai/sync/archive_identity.dart';
import 'package:tianlai/sync/supabase_auth.dart';
import 'package:tianlai/sync/supabase_session_store.dart';
import 'package:tianlai/sync/sync_queue.dart';

class _SessionStore implements SupabaseSessionStore {
  _SessionStore(this.session);

  SupabaseAuthSession? session;

  @override
  Future<SupabaseAuthSession?> read() async => session;

  @override
  Future<void> save(SupabaseAuthSession session) async =>
      this.session = session;

  @override
  Future<void> clear() async => session = null;
}

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory directory;
  late RecordRepository first;
  late RecordRepository second;
  late HttpServer server;
  late HttpClient client;
  late SupabaseProject project;
  late _SessionStore session;
  late List<Map<String, Object?>> rows;
  late List<int> pullCursors;
  late List<String> requests;
  const owner = 'first-owner';
  final clock = DateTime.utc(2026, 12, 8);

  SupabaseAuthSession account(String id, {bool expired = false}) =>
      SupabaseAuthSession(
        ownerId: id,
        projectId: syncProjectId(project.projectUrl),
        email: 'owner@example.test',
        accessToken: 'jwt-$id',
        refreshToken: 'refresh-$id',
        expiresAt: expired ? clock : clock.add(const Duration(hours: 1)),
      );

  CloudSync cloud(RecordRepository repository, {SupabaseProject? target}) =>
      CloudSync(
        repository,
        project: target ?? project,
        sessionStore: session,
        client: client,
        now: () => clock,
      );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-agent-sync-');
    first = await RecordRepository.open(
      p.join(directory.path, 'first.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    second = await RecordRepository.open(
      p.join(directory.path, 'second.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    client = HttpClient();
    rows = [];
    requests = [];
    pullCursors = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    project = SupabaseProject(
      projectUrl: 'http://${server.address.host}:${server.port}',
      publishableKey: 'test-publishable',
    );
    session = _SessionStore(account(owner));
    server.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      final response = request.response;
      if (request.uri.path != '/rest/v1/sync_operations' ||
          request.headers.value('authorization') != 'Bearer jwt-$owner' ||
          request.headers.value('apikey') != 'test-publishable') {
        response.statusCode = 403;
      } else if (request.method == 'POST') {
        final body =
            jsonDecode(
                  utf8.decode(await request.expand((chunk) => chunk).toList()),
                )
                as Map<String, Object?>;
        final previous = rows
            .where((row) => row['operation_id'] == body['operation_id'])
            .firstOrNull;
        if (previous == null) {
          rows.add({...body, 'server_cursor': rows.length + 1});
        }
        response.statusCode = 201;
      } else if (request.method == 'GET') {
        final query = request.uri.queryParameters;
        final cursor = int.parse(query['server_cursor']!.substring(3));
        pullCursors.add(cursor);
        final matches = rows
            .where(
              (row) =>
                  'eq.${row['owner_id']}' == query['owner_id'] &&
                  (row['server_cursor'] as int) > cursor,
            )
            .take(int.parse(query['limit']!));
        response.write(jsonEncode(matches.toList()));
      } else {
        response.statusCode = 405;
      }
      await response.close();
    });
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await first.close();
    await second.close();
    await directory.delete(recursive: true);
  });

  test(
    'two devices read LifeStore edits, clear values, and preserve divergent edits',
    () async {
      await cloud(first).confirmArchiveOwner(owner);
      await cloud(second).confirmArchiveOwner(owner);
      final day = DateTime(2026, 12, 8);
      final left = LifeStore.of(first);
      final right = LifeStore.of(second);
      await left.saveWeight(day, 66.6);
      await left.saveBloodPressure(
        day,
        systolic: 120,
        diastolic: 80,
        pulse: 70,
      );
      await right.saveNote(day, '只在第二台设备');
      final meal = await left.addDiet(
        eatenAt: day,
        name: '面条',
        status: DietRecognitionStatus.pending,
      );
      await cloud(first).syncNow();
      expect((await cloud(second).syncNow())?.received, 3);
      final metrics = (await right.day(day))!;
      expect(metrics.weight?.value, 66.6);
      expect(metrics.bloodPressure?.value.pulse, 70);
      expect(metrics.note, '只在第二台设备');
      expect(
        (await right.getDiet(meal.id)).status,
        DietRecognitionStatus.pending,
      );
      expect(await second.sync.pending(), isEmpty);
      await right.confirmDiet(meal.id);
      await right.saveWeight(day, null);
      await cloud(second).syncNow();
      await cloud(first).syncNow();
      expect((await left.day(day))!.weight, isNull);
      expect(
        (await left.getDiet(meal.id)).status,
        DietRecognitionStatus.confirmed,
      );
      await left.updateDiet(meal.id, portion: '一碗');
      await right.updateDiet(meal.id, portion: '半碗');
      await cloud(first).syncNow();
      await cloud(second).syncNow();
      await cloud(first).syncNow();
      expect((await left.getDiet(meal.id)).portion, '一碗');
      expect((await right.getDiet(meal.id)).portion, '半碗');
      final summary = await cloud(first).summary();
      expect(summary.conflicts.single['entity_id'], meal.id);
      expect(summary.lastRun, contains('已推送'));
      expect(summary.owner, owner);
      expect(summary.pending, 0);
    },
  );

  test(
    'all eight entity types push once, replay by cursor and persist tombstones',
    () async {
      await cloud(first).confirmArchiveOwner(owner);
      await cloud(second).confirmArchiveOwner(owner);
      final sender = cloud(first);
      final receiver = cloud(second);
      for (final type in AgentCloudEntity.values) {
        final payload = {'name': '同步 ${type.wireName}'};
        final operation = await sender.agentLife.enqueue(
          type: type,
          id: 'shared',
          operationId: 'create-${type.wireName}',
          baseRevision: null,
          payload: payload,
        );
        final duplicate = await sender.agentLife.enqueue(
          type: type,
          id: 'shared',
          operationId: operation.operationId,
          baseRevision: null,
          payload: payload,
        );
        expect(duplicate.payloadSha256, operation.payloadSha256);
        expect(operation.entityType, type.wireName);
        expect(operation.status, SyncOperationStatus.pending);
      }
      final sent = await sender.syncNow();
      expect(sent?.sent, 8);
      expect(sent?.received, 0);
      expect(sent?.waiting, 0);
      expect(rows.map((row) => row['entity_type']).toSet(), {
        'life_metric',
        'life_diet',
        'agent_thread',
        'agent_message',
        'agent_memory',
        'agent_task',
        'agent_schedule',
        'agent_connector',
      });
      for (final row in rows) {
        expect(row['owner_id'], owner);
        expect(
          sha256.convert(utf8.encode(row['payload'] as String)).toString(),
          row['payload_sha256'],
        );
      }
      expect((await receiver.syncNow())?.received, 8);
      for (final type in AgentCloudEntity.values) {
        final snapshot = await receiver.agentLife.snapshot(type, 'shared');
        expect(snapshot?.payload, {'name': '同步 ${type.wireName}'});
        expect(snapshot?.revision, 1);
      }

      await sender.agentLife.enqueue(
        type: AgentCloudEntity.lifeDiet,
        id: 'shared',
        operationId: 'delete-diet',
        baseRevision: 1,
        payload: {},
        deleted: true,
      );
      expect((await sender.syncNow())?.sent, 1);
      expect((await receiver.syncNow())?.received, 1);
      expect((await receiver.syncNow())?.received, 0);
      expect(pullCursors, [0, 0, 8, 8, 9]);
      final deleted = await receiver.agentLife.snapshot(
        AgentCloudEntity.lifeDiet,
        'shared',
      );
      expect(deleted?.deleted, true);
      expect(deleted?.revision, 2);
      expect(await second.sync.conflicts(), isEmpty);
    },
  );

  test(
    'divergent edits keep both local heads and register stable conflicts',
    () async {
      await cloud(first).confirmArchiveOwner(owner);
      await cloud(second).confirmArchiveOwner(owner);
      final sender = cloud(first);
      final receiver = cloud(second);
      const type = AgentCloudEntity.task;
      Future<void> edit(
        CloudSync sync,
        String operation,
        String text, {
        int? base,
      }) => sync.agentLife.enqueue(
        type: type,
        id: 'task',
        operationId: operation,
        baseRevision: base,
        payload: {'title': text},
      );
      await edit(sender, 'first', '初稿');
      await sender.syncNow();
      await receiver.syncNow();
      await edit(sender, 'left', '第一设备修改', base: 1);
      await edit(receiver, 'right', '第二设备修改', base: 1);
      await sender.syncNow();
      expect((await receiver.syncNow())?.conflicts, 1);
      expect((await sender.syncNow())?.conflicts, 1);
      expect((await receiver.syncNow())?.conflicts, 1);
      expect(
        (await sender.agentLife.snapshot(type, 'task'))?.payload['title'],
        '第一设备修改',
      );
      expect(
        (await receiver.agentLife.snapshot(type, 'task'))?.payload['title'],
        '第二设备修改',
      );
      for (final repository in [first, second]) {
        final conflict = (await repository.sync.conflicts()).single;
        expect(conflict.entityId, 'task');
        expect(conflict.entityType, 'agent_task');
        expect(conflict.localRevision, 2);
        expect(conflict.remoteRevision, 2);
        expect(
          conflict.localPayloadSha256,
          isNot(conflict.remotePayloadSha256),
        );
      }
    },
  );

  test(
    'offline and incomplete configuration skip Auth, push and pull',
    () async {
      final sender = cloud(first);
      await sender.agentLife.enqueue(
        type: AgentCloudEntity.thread,
        id: 'private',
        operationId: 'local',
        baseRevision: null,
        payload: {'title': '仅在本地'},
      );
      session.session = account(owner, expired: true);
      expect(await sender.syncNow(online: false), isNull);
      expect(await sender.retryOperation('local', online: false), isNull);
      expect(await sender.retryAll(online: false), isNull);
      final unconfigured = cloud(
        first,
        target: const SupabaseProject(projectUrl: '', publishableKey: ''),
      );
      expect(await unconfigured.syncNow(), isNull);
      expect(requests, isEmpty);
      expect(await first.sync.boundOwner(), isNull);
      expect(
        (await first.sync.get('local'))?.status,
        SyncOperationStatus.pending,
      );
    },
  );

  test(
    'switching a bound account also blocks token refresh and retries',
    () async {
      final sender = cloud(first);
      await first.sync.bindOwner(owner, projectUrl: project.projectUrl);
      await sender.agentLife.enqueue(
        type: AgentCloudEntity.memory,
        id: 'memory',
        operationId: 'private',
        baseRevision: null,
        payload: {'text': '私密记忆'},
      );
      session.session = account('other-owner', expired: true);
      await expectLater(sender.syncNow(), throwsA(isA<SyncOwnerMismatch>()));
      await expectLater(
        sender.retryOperation('private'),
        throwsA(isA<SyncOwnerMismatch>()),
      );
      expect(requests, isEmpty);
      expect(
        (await first.sync.get('private'))?.status,
        SyncOperationStatus.pending,
      );
    },
  );

  test(
    'connector credential fields and structured metadata are rejected before enqueue',
    () async {
      final sender = cloud(first);
      for (final payload in [
        {'refresh_token': 'test fixture'},
        {
          'scope': {'secret': 'test fixture'},
        },
      ]) {
        await expectLater(
          sender.agentLife.enqueue(
            type: AgentCloudEntity.connector,
            id: 'connector',
            operationId: 'rejected',
            baseRevision: null,
            payload: payload,
          ),
          throwsA(isA<SyncInputRejected>()),
        );
      }
      expect(await first.sync.get('rejected'), isNull);
      expect(requests, isEmpty);
    },
  );
}
