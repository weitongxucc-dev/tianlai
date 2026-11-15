import 'dart:convert';

import 'package:flutter/services.dart';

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
  static const _channel = MethodChannel('app.yanzhen.tianlai/supabase_session');

  @override
  Future<SupabaseAuthSession?> read() async {
    String? raw;
    try {
      raw = await _channel.invokeMethod<String>('read');
    } on MissingPluginException {
      // Host-side tests and non-Android builds have no secure store.
      return null;
    } on PlatformException {
      return null;
    }
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return SupabaseAuthSession.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> save(SupabaseAuthSession session) =>
      _channel.invokeMethod<void>('save', jsonEncode(session.toJson()));

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}

/// The app-wide session store backed by the encrypted native bridge.
final SupabaseSessionStore supabaseSessionDevice = _DeviceSupabaseSessionStore();
