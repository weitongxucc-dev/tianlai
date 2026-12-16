import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/sync/archive_identity.dart';
import 'package:tianlai/sync/supabase_auth.dart';

void main() {
  late HttpServer server;
  final requests = <_RecordedRequest>[];

  setUp(() async {
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final chunks = await request.toList();
      final body = utf8.decode(chunks.expand((chunk) => chunk).toList());
      requests.add(
        _RecordedRequest(
          request.method,
          request.uri.path,
          request.uri.query,
          body,
          request.headers.value('apikey'),
        ),
      );
      final path = request.uri.path;
      if (path == '/auth/v1/token' && body.contains('unknown@example.test')) {
        request.response
          ..statusCode = 400
          ..write(
            jsonEncode({
              'error_code': 'internal_code',
              'msg': '/private/account',
            }),
          )
          ..close();
        return;
      }
      if (path == '/auth/v1/signup' || path == '/auth/v1/token') {
        request.response
          ..statusCode = 200
          ..write(
            jsonEncode({
              'access_token': 'access-token-1',
              'refresh_token': 'refresh-token-1',
              'expires_in': 3600,
              'user': {'id': 'owner-uuid-1', 'email': 'father@example.com'},
            }),
          )
          ..close();
      } else {
        request.response
          ..statusCode = 400
          ..write(
            jsonEncode({
              'error_code': 'otp_expired',
              'msg': 'Token has expired or is invalid',
            }),
          )
          ..close();
      }
    });
  });

  tearDown(() => server.close(force: true));

  SupabaseAuthClient client({DateTime Function()? now}) => SupabaseAuthClient(
    projectUrl: 'http://${server.address.host}:${server.port}',
    publishableKey: 'publishable-test-key',
    now: now,
  );

  test(
    'signUp posts email and password and parses the first session',
    () async {
      final start = DateTime.utc(2026, 11, 15, 12);
      final session = await client(
        now: () => start,
      ).signUp('Father@Example.com ', 'password-123');
      final request = requests.single;
      expect(request.path, '/auth/v1/signup');
      expect(request.apiKey, 'publishable-test-key');
      expect(jsonDecode(request.body), {
        'email': 'Father@Example.com',
        'password': 'password-123',
      });
      expect(session.ownerId, 'owner-uuid-1');
      expect(session.email, 'father@example.com');
      expect(session.expiresAt, start.add(const Duration(hours: 1)));
      expect(
        session.needsRefresh(start.add(const Duration(minutes: 58))),
        isFalse,
      );
      expect(
        session.needsRefresh(
          start.add(const Duration(minutes: 59, seconds: 30)),
        ),
        isTrue,
      );
    },
  );

  test('loginWithPassword posts to the password grant endpoint', () async {
    await client().loginWithPassword('father@example.com', 'password-123');
    final request = requests.single;
    expect(request.path, '/auth/v1/token');
    expect(request.query, 'grant_type=password');
    expect(jsonDecode(request.body), {
      'email': 'father@example.com',
      'password': 'password-123',
    });
  });

  test('refresh keeps the session email when the reply omits it', () async {
    final session = SupabaseAuthSession(
      ownerId: 'owner-uuid-1',
      email: 'father@example.com',
      projectId: syncProjectId(client().projectUrl),
      accessToken: 'stale',
      refreshToken: 'refresh-token-1',
      expiresAt: DateTime.utc(2026, 11, 15, 11),
    );
    final renewed = await client().refresh(session);
    final request = requests.last;
    expect(request.path, '/auth/v1/token');
    expect(request.query, 'grant_type=refresh_token');
    expect(jsonDecode(request.body), {'refresh_token': 'refresh-token-1'});
    expect(renewed.email, 'father@example.com');
    expect(renewed.accessToken, 'access-token-1');
  });

  test('未知登录失败只返回可操作提示，不带服务详情', () async {
    await expectLater(
      client().loginWithPassword('unknown@example.test', 'password-123'),
      throwsA(
        isA<SupabaseAuthError>().having(
          (error) => error.message,
          'message',
          '登录未能完成，请核对邮箱和密码或稍后重试。',
        ),
      ),
    );
  });

  test('known error codes become readable messages', () async {
    final server2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server2.listen((request) async {
      await request.drain();
      request.response
        ..statusCode = 429
        ..write(
          jsonEncode({
            'error_code': 'over_email_send_rate_limit',
            'msg': 'You can only request this after 3712 seconds.',
          }),
        )
        ..close();
    });
    try {
      final limited = SupabaseAuthClient(
        projectUrl: 'http://${server2.address.host}:${server2.port}',
        publishableKey: 'publishable-test-key',
      );
      await expectLater(
        limited.loginWithPassword('father@example.com', 'password-123'),
        throwsA(
          isA<SupabaseAuthError>().having(
            (error) => error.message,
            'message',
            '操作过于频繁，请约一小时后再试。',
          ),
        ),
      );
    } finally {
      await server2.close(force: true);
    }
  });

  test('session roundtrips through JSON', () {
    final session = SupabaseAuthSession(
      ownerId: 'owner-uuid-1',
      email: 'father@example.com',
      accessToken: 'access-token-1',
      refreshToken: 'refresh-token-1',
      expiresAt: DateTime.utc(2026, 11, 15, 13),
    );
    final restored = SupabaseAuthSession.fromJson(
      jsonDecode(jsonEncode(session.toJson())) as Map<String, Object?>,
    );
    expect(restored.ownerId, session.ownerId);
    expect(restored.email, session.email);
    expect(restored.expiresAt, session.expiresAt);
  });
}

class _RecordedRequest {
  const _RecordedRequest(
    this.method,
    this.path,
    this.query,
    this.body,
    this.apiKey,
  );

  final String method;
  final String path;
  final String query;
  final String body;
  final String? apiKey;
}
