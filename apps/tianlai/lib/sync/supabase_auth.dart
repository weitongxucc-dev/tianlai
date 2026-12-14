import 'dart:convert';
import 'dart:io';

import 'archive_identity.dart';

/// A Supabase Auth session for the signed-in owner.
///
/// The access token is short lived; [refreshToken] renews it. Both are stored
/// only in the encrypted device session store, never in the repository.
class SupabaseAuthSession {
  const SupabaseAuthSession({
    required this.ownerId,
    this.projectId,
    required this.email,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String ownerId;
  final String? projectId;
  final String email;
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  bool needsRefresh(DateTime now) =>
      !now.isBefore(expiresAt.subtract(const Duration(seconds: 60)));

  Map<String, Object?> toJson() => {
    'ownerId': ownerId,
    if (projectId != null) 'projectId': projectId,
    'email': email,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };

  factory SupabaseAuthSession.fromJson(Map<String, Object?> json) =>
      SupabaseAuthSession(
        ownerId: json['ownerId'] as String,
        projectId: json['projectId'] as String?,
        email: json['email'] as String,
        accessToken: json['accessToken'] as String,
        refreshToken: json['refreshToken'] as String,
        expiresAt: DateTime.parse(json['expiresAt'] as String),
      );
}

/// Only a successful password exchange can create this value. Reading cached
/// JSON must never authorize an account switch.
final class VerifiedLogin extends SupabaseAuthSession {
  VerifiedLogin._({
    required super.projectId,
    required super.ownerId,
    required super.email,
    required super.accessToken,
    required super.refreshToken,
    required super.expiresAt,
  });
}

class SupabaseAuthError implements Exception {
  const SupabaseAuthError(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Password sign-in against the Supabase Auth REST API.
///
/// A personal app with a single owner: an email and a password create the
/// account on first use and sign in afterwards. No email delivery is
/// involved, so the flow works on any network without a mailbox in the loop.
class SupabaseAuthClient {
  SupabaseAuthClient({
    required this.projectUrl,
    required this.publishableKey,
    HttpClient? client,
    DateTime Function()? now,
  }) : _client = client ?? HttpClient(),
       _now = now ?? DateTime.now;

  final String projectUrl;
  final String publishableKey;
  final HttpClient _client;
  final DateTime Function() _now;

  /// Creates the owner account on first use and returns the first session.
  /// The project must allow signups without email confirmation.
  Future<VerifiedLogin> signUp(String email, String password) async {
    final body = await _post('/auth/v1/signup', {
      'email': email.trim(),
      'password': password,
    }, authenticated: false);
    return _session(body);
  }

  /// Signs the owner in with email and password.
  Future<VerifiedLogin> loginWithPassword(String email, String password) async {
    final body = await _post('/auth/v1/token?grant_type=password', {
      'email': email.trim(),
      'password': password,
    }, authenticated: false);
    return _session(body);
  }

  /// Renews an expired access token. Supabase rotates the refresh token, so
  /// the caller must persist the returned session.
  Future<SupabaseAuthSession> refresh(SupabaseAuthSession session) async {
    if (session.projectId != syncProjectId(projectUrl)) {
      throw const SupabaseAuthError('登录服务已变化，请重新登录。');
    }
    final body = await _post('/auth/v1/token?grant_type=refresh_token', {
      'refresh_token': session.refreshToken,
    }, authenticated: false);
    final renewed = _session(body);
    return SupabaseAuthSession(
      ownerId: renewed.ownerId,
      projectId: renewed.projectId,
      email: renewed.email.isEmpty ? session.email : renewed.email,
      accessToken: renewed.accessToken,
      refreshToken: renewed.refreshToken,
      expiresAt: renewed.expiresAt,
    );
  }

  /// Revokes the refresh token server side. Failures are reported but never
  /// block local sign-out.
  Future<void> signOut(SupabaseAuthSession session) async {
    await _post(
      '/auth/v1/logout?scope=local',
      {},
      authenticated: true,
      bearer: session,
    );
  }

  VerifiedLogin _session(Map<String, Object?> body) {
    final user = body['user'] as Map<String, Object?>?;
    final ownerId = user?['id'] as String?;
    final accessToken = body['access_token'] as String?;
    final refreshToken = body['refresh_token'] as String?;
    final expiresIn = body['expires_in'] as int?;
    final email = (user?['email'] as String?) ?? '';
    if ((ownerId ?? '').trim().isEmpty ||
        (accessToken ?? '').trim().isEmpty ||
        (refreshToken ?? '').trim().isEmpty ||
        expiresIn == null) {
      throw const SupabaseAuthError('登录回复缺少会话信息，请稍后重试。');
    }
    return VerifiedLogin._(
      projectId: syncProjectId(projectUrl),
      ownerId: ownerId!,
      email: email,
      accessToken: accessToken!,
      refreshToken: refreshToken!,
      expiresAt: _now().add(Duration(seconds: expiresIn)),
    );
  }

  Future<Map<String, Object?>> _post(
    String path,
    Map<String, Object?> payload, {
    required bool authenticated,
    SupabaseAuthSession? bearer,
  }) async {
    final project = syncProjectId(projectUrl);
    if (bearer != null && bearer.projectId != project) {
      throw const SupabaseAuthError('登录服务已变化，请重新登录。');
    }
    final base = projectUrl.replaceFirst(RegExp(r'/+$'), '');
    final request = await _client.postUrl(Uri.parse('$base$path'));
    request.headers
      ..set('apikey', publishableKey)
      ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
    if (authenticated && bearer != null) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${bearer.accessToken}',
      );
    }
    // Send UTF-8 bytes: HttpClientRequest.write defaults to latin1 when the
    // request has no charset, which rejects non-ASCII passwords or names.
    request.add(utf8.encode(jsonEncode(payload)));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SupabaseAuthError(
        _readableMessage(body, response.statusCode),
        statusCode: response.statusCode,
      );
    }
    if (body.trim().isEmpty) return const {};
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, Object?>) {
      throw const SupabaseAuthError('登录服务返回了无法理解的内容。');
    }
    return decoded;
  }

  static String _readableMessage(String body, int statusCode) {
    String? code;
    String? detail;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, Object?>) {
        code = decoded['error_code'] as String?;
        final raw = decoded['msg'] ?? decoded['message'] ?? decoded['error'];
        if (raw is String) detail = raw;
      }
    } on FormatException {
      // Non JSON error body; fall through to the status text below.
    }
    switch (code) {
      case 'over_email_send_rate_limit':
        return '操作过于频繁，请约一小时后再试。';
      case 'user_banned':
        return '这个账号已被停用。';
      case 'otp_expired':
        return '登录链接已过期，请重新登录。';
      case 'invalid_credentials':
        return '邮箱或密码不正确。';
      case 'email_exists':
        return '这个邮箱已注册，请直接登录或换一个邮箱。';
      case 'weak_password':
        return '密码强度不足，请使用至少 8 位的密码。';
      case 'validation_failed':
        return detail?.contains('password') == true ? '密码至少 8 位。' : '邮箱格式不正确。';
    }
    if (statusCode == 429) return '请求过于频繁，请稍后再试。';
    if (statusCode >= 500) return '登录服务暂时不可用，请稍后重试。';
    final suffix = (detail ?? '').trim().isEmpty ? '' : '：${detail!.trim()}';
    return '登录未能完成（$statusCode）$suffix';
  }
}
