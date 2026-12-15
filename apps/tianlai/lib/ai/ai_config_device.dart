import 'package:flutter/services.dart';

import 'ai_services.dart';

class AiConfigUnavailable implements Exception {
  const AiConfigUnavailable();
  @override
  String toString() => '当前资料库的在线服务设置不可用，请重新打开后再试。';
}

/// One adapter per open repository. No process-wide copy of decrypted keys.
class AiConfigDevice {
  AiConfigDevice({required this.archiveScope});

  final String? archiveScope;
  static const _channel = MethodChannel('app.yanzhen.tianlai/ai_config');
  int _version = 0;
  bool _closed = false;
  bool _updating = false;

  void close() {
    _closed = true;
    _version++;
  }

  void _check(int version) {
    if (_closed || _updating || version != _version) {
      throw const AiConfigUnavailable();
    }
  }

  Future<T?> _invoke<T>(String method, [Map<String, String>? fields]) async {
    final scope = archiveScope;
    try {
      if (scope == null) return await _channel.invokeMethod<T>(method, fields);
      return await _channel.invokeMethod<T>('${method}Account', {
        'scope': scope,
        ...?fields,
      });
    } on PlatformException {
      // Native details can include inputs. Never fall back to another slot.
      throw const AiConfigUnavailable();
    } on MissingPluginException {
      if (method == 'read' && scope == null) return null;
      throw const AiConfigUnavailable();
    }
  }

  Future<AiProviderConfig> read() async {
    final version = _version;
    _check(version);
    final value = await _invoke<Map<Object?, Object?>>('read');
    _check(version);
    if (value == null && archiveScope != null) {
      throw const AiConfigUnavailable();
    }
    final map = value ?? const <Object?, Object?>{};
    // Existing local developer installs may use build defaults. Account
    // archives never inherit provider keys, endpoints or models from the APK.
    final defaults = archiveScope == null && map['useBuildDefaults'] == true;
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
        (!defaults || envMinimaxApiKey.trim().isEmpty
            ? null
            : envMinimaxApiKey.trim());
    final minimaxBaseUrl = setting(
      'minimaxBaseUrl',
      !defaults || envMinimaxBaseUrl.trim().isEmpty
          ? defaultMinimaxBaseUrl
          : envMinimaxBaseUrl.trim(),
    );
    final minimaxModel = setting(
      'minimaxPolishModel',
      !defaults || envMinimaxModel.trim().isEmpty
          ? defaultMinimaxPolishModel
          : envMinimaxModel.trim(),
    );
    final deepseekApiKey =
        key('deepseekApiKey') ??
        (!defaults || envDeepseekApiKey.trim().isEmpty
            ? null
            : envDeepseekApiKey.trim());
    final deepseekBaseUrl = setting(
      'deepseekBaseUrl',
      !defaults || envDeepseekBaseUrl.trim().isEmpty
          ? defaultDeepseekBaseUrl
          : envDeepseekBaseUrl.trim(),
    );
    final deepseekModel = setting(
      'deepseekPolishModel',
      !defaults || envDeepseekModel.trim().isEmpty
          ? defaultDeepseekPolishModel
          : envDeepseekModel.trim(),
    );

    return AiProviderConfig(
      isCurrent: () => !_closed && version == _version,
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
  }

  /// Null leaves a value unchanged. For settings (not credentials) an empty
  /// string clears the value, falling back to the built-in default.
  Future<void> save({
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
    await _update('save', arguments);
  }

  Future<void> clear() => _update('clear');

  Future<void> _update(String method, [Map<String, String>? values]) async {
    _check(_version);
    _version++;
    _updating = true;
    try {
      await _invoke<void>(method, values);
    } finally {
      _updating = false;
    }
    _check(_version);
  }
}
