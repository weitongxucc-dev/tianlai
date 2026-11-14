import 'package:flutter/services.dart';

import 'ai_services.dart';

/// Reads and writes provider credentials through the Android Keystore bridge.
/// The Dart side only holds the values in memory while a request is running.
class AiConfigDevice {
  static const _channel = MethodChannel('app.yanzhen.tianlai/ai_config');
  static AiProviderConfig? _cached;

  static Future<AiProviderConfig> read() async {
    final cached = _cached;
    if (cached != null) return cached;
    Map<Object?, Object?>? value;
    try {
      value = await _channel.invokeMethod<Map<Object?, Object?>>('read');
    } on MissingPluginException {
      // Host-side tests and non-Android previews have no secure store.
      value = null;
    }
    final map = value ?? const <Object?, Object?>{};
    String? key(String name) {
      final raw = map[name];
      if (raw is! String || raw.trim().isEmpty) return null;
      return raw;
    }

    final config = AiProviderConfig(
      minimaxApiKey: key('minimaxApiKey'),
      deepseekApiKey: key('deepseekApiKey'),
    );
    _cached = config;
    return config;
  }

  /// Null leaves an existing credential unchanged. Use [clear] to remove all.
  static Future<void> save({
    String? minimaxApiKey,
    String? deepseekApiKey,
  }) async {
    final arguments = <String, String>{};
    if (minimaxApiKey != null && minimaxApiKey.trim().isNotEmpty) {
      arguments['minimaxApiKey'] = minimaxApiKey.trim();
    }
    if (deepseekApiKey != null && deepseekApiKey.trim().isNotEmpty) {
      arguments['deepseekApiKey'] = deepseekApiKey.trim();
    }
    if (arguments.isEmpty) return;
    await _channel.invokeMethod<void>('save', arguments);
    final current = await read();
    _cached = AiProviderConfig(
      minimaxApiKey: minimaxApiKey?.trim().isNotEmpty == true
          ? minimaxApiKey!.trim()
          : current.minimaxApiKey,
      deepseekApiKey: deepseekApiKey?.trim().isNotEmpty == true
          ? deepseekApiKey!.trim()
          : current.deepseekApiKey,
    );
  }

  static Future<void> clear() async {
    await _channel.invokeMethod<void>('clear');
    _cached = const AiProviderConfig();
  }
}
