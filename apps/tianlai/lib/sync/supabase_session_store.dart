import 'dart:convert';

import 'package:flutter/services.dart';

import 'archive_identity.dart';
import 'supabase_auth.dart';

/// Persists the signed-in Supabase session through the Android Keystore
/// bridge. Tokens only live in the encrypted native store; the repository and
/// logs never hold them.
abstract interface class SupabaseSessionStore {
  Future<SupabaseAuthSession?> read();
  Future<void> save(SupabaseAuthSession session);
  Future<void> clear();
}

class _DeviceSupabaseSessionStore implements SupabaseSessionStore {
  _DeviceSupabaseSessionStore(this.scope);
  final String? scope;
  bool _accepts(SupabaseAuthSession value) =>
      scope == null ||
      (value.projectId != null &&
          archiveDirectoryName(value.projectId!, value.ownerId) == scope);

  static const _channel = MethodChannel('app.yanzhen.tianlai/supabase_session');

  @override
  Future<SupabaseAuthSession?> read() async {
    String? raw;
    try {
      raw = scope == null
          ? await _channel.invokeMethod<String>('read')
          : await _channel.invokeMethod<String>('readAccount', {
              'scope': scope,
            });
    } on MissingPluginException {
      // Host-side tests and non-Android builds have no secure store.
      return null;
    } on PlatformException {
      return null;
    }
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final session = SupabaseAuthSession.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
      return _accepts(session) ? session : null;
    } on TypeError {
      return null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> save(SupabaseAuthSession session) async {
    if (!_accepts(session)) throw const SupabaseAuthError('登录账号与本机资料不符。');
    final json = jsonEncode(session.toJson());
    if (scope == null) {
      await _channel.invokeMethod<void>('save', json);
    } else {
      await _channel.invokeMethod<void>('saveAccount', {
        'scope': scope,
        'session': json,
      });
    }
  }

  @override
  Future<void> clear() => scope == null
      ? _channel.invokeMethod<void>('clear')
      : _channel.invokeMethod<void>('clearAccount', {'scope': scope});
}

/// One object per native slot so all callers share the same logout barrier.
/// This map contains only opaque directory names and channel adapters.
final _stores = <String?, SupabaseSessionStore>{};
SupabaseSessionStore sessionStoreForArchive(String? scope) =>
    _stores.putIfAbsent(scope, () => _DeviceSupabaseSessionStore(scope));

final SupabaseSessionStore supabaseSessionDevice = sessionStoreForArchive(null);
