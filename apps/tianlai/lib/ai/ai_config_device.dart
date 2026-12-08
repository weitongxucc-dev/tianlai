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
    } on Object {
      // Host-side tests, non-Android previews, and startup before the Flutter
      // binding exists have no secure store. Environment fallbacks still apply.
      value = null;
    }
    final map = value ?? const <Object?, Object?>{};
    const envMinimaxApiKey = String.fromEnvironment('MINIMAX_API_KEY');
    const envMinimaxBaseUrl = String.fromEnvironment('MINIMAX_BASE_URL');
    const envMinimaxModel = String.fromEnvironment('MINIMAX_MODEL');
    const envDeepseekApiKey = String.fromEnvironment('DEEPSEEK_API_KEY');
    const envDeepseekBaseUrl = String.fromEnvironment('DEEPSEEK_BASE_URL');
    const envDeepseekModel = String.fromEnvironment('DEEPSEEK_MODEL');

    String? key(String name) {
      final raw = map[name];
      if (raw is! String || raw.trim().isEmpty) return null;
      return raw;
    }

    String setting(String name, String fallback) {
      final raw = map[name];
      if (raw is! String || raw.trim().isEmpty) return fallback;
      return raw.trim();
    }

    final minimaxApiKey =
        key('minimaxApiKey') ??
        (envMinimaxApiKey.trim().isEmpty ? null : envMinimaxApiKey.trim());
    final minimaxBaseUrl = setting(
      'minimaxBaseUrl',
      envMinimaxBaseUrl.trim().isEmpty
          ? defaultMinimaxBaseUrl
          : envMinimaxBaseUrl.trim(),
    );
    final minimaxModel = setting(
      'minimaxPolishModel',
      envMinimaxModel.trim().isEmpty
          ? defaultMinimaxPolishModel
          : envMinimaxModel.trim(),
    );
    final deepseekApiKey =
        key('deepseekApiKey') ??
        (envDeepseekApiKey.trim().isEmpty ? null : envDeepseekApiKey.trim());
    final deepseekBaseUrl = setting(
      'deepseekBaseUrl',
      envDeepseekBaseUrl.trim().isEmpty
          ? defaultDeepseekBaseUrl
          : envDeepseekBaseUrl.trim(),
    );
    final deepseekModel = setting(
      'deepseekPolishModel',
      envDeepseekModel.trim().isEmpty
          ? defaultDeepseekPolishModel
          : envDeepseekModel.trim(),
    );

    final config = AiProviderConfig(
      minimaxApiKey: minimaxApiKey,
      minimaxCloneApiKey: key('minimaxCloneApiKey'),
      deepseekApiKey: deepseekApiKey,
      minimaxBaseUrl: minimaxBaseUrl,
      deepseekBaseUrl: deepseekBaseUrl,
      minimaxEndpoint: key('transcriptionEndpoint'),
      minimaxTranscriptionModel: setting(
        'transcriptionModel',
        defaultTranscriptionModel,
      ),
      minimaxPolishModel: minimaxModel,
      deepseekPolishModel: deepseekModel,
      minimaxTtsModel: setting('ttsModel', defaultTtsModel),
    );
    _cached = config;
    return config;
  }

  /// Null leaves a value unchanged. For settings (not credentials) an empty
  /// string clears the value, falling back to the built-in default.
  static Future<void> save({
    String? minimaxApiKey,
    String? minimaxCloneApiKey,
    String? deepseekApiKey,
    String? minimaxBaseUrl,
    String? deepseekBaseUrl,
    String? transcriptionEndpoint,
    String? transcriptionModel,
    String? minimaxPolishModel,
    String? deepseekPolishModel,
    String? minimaxTtsModel,
  }) async {
    final arguments = <String, String>{};
    void putKey(String name, String? value) {
      if (value != null && value.trim().isNotEmpty) {
        arguments[name] = value.trim();
      }
    }

    void putSetting(String name, String? value) {
      if (value != null) arguments[name] = value.trim();
    }

    putKey('minimaxApiKey', minimaxApiKey);
    putKey('minimaxCloneApiKey', minimaxCloneApiKey);
    putKey('deepseekApiKey', deepseekApiKey);
    putSetting('minimaxBaseUrl', minimaxBaseUrl);
    putSetting('deepseekBaseUrl', deepseekBaseUrl);
    putSetting('transcriptionEndpoint', transcriptionEndpoint);
    putSetting('transcriptionModel', transcriptionModel);
    putSetting('minimaxPolishModel', minimaxPolishModel);
    putSetting('deepseekPolishModel', deepseekPolishModel);
    putSetting('ttsModel', minimaxTtsModel);
    if (arguments.isEmpty) return;
    await _channel.invokeMethod<void>('save', arguments);
    _cached = null;
    await read();
  }

  static Future<void> clear() async {
    await _channel.invokeMethod<void>('clear');
    _cached = const AiProviderConfig();
  }
}
