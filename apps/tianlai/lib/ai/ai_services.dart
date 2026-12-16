import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:sqflite/sqflite.dart';

import '../records/record.dart';
import '../records/record_repository.dart';

/// 推理型模型会把思考过程写进 `content`（如 MiniMax 的
/// `<think>…</think>`）。这段内容不是润色结果，必须剥离；未闭合的
/// 思考块说明响应被截断，同样不能当成正文。
final _thinkBlock = RegExp(
  r'<think[^>]*>[\s\S]*?</think\s*>',
  caseSensitive: false,
);
final _openThink = RegExp(r'<think[^>]*>', caseSensitive: false);

String cleanModelText(String raw) {
  var text = raw.replaceAll(_thinkBlock, '');
  final open = _openThink.firstMatch(text);
  if (open != null) text = text.substring(0, open.start);
  return text.trim();
}

class AiNotConfigured implements Exception {
  const AiNotConfigured(this.provider);
  final String provider;
  @override
  String toString() => '$provider 尚未配置';
}

/// 默认地址按 OpenAI 兼容协议组织：文本走 `<baseUrl>/chat/completions`。
/// MiniMax 的语音识别尚未提供该标准路径，默认指向它自己的
/// `/speech_to_text`；换成其他 OpenAI 兼容 ASR 时可直接填完整转写地址。
const defaultMinimaxBaseUrl = 'https://api.minimaxi.com/v1';
const defaultDeepseekBaseUrl = 'https://api.deepseek.com/v1';
const defaultTranscriptionModel = 'asr-1.0';
const defaultMinimaxPolishModel = 'MiniMax-M3';
const defaultDeepseekPolishModel = 'deepseek-flash';
const defaultTtsModel = 'speech-02-hd';

String _withoutTrailingSlash(String value) =>
    value.endsWith('/') ? value.substring(0, value.length - 1) : value;

class AiProviderConfig {
  const AiProviderConfig({
    this.isCurrent,
    this.minimaxApiKey,
    this.minimaxCloneApiKey,
    this.deepseekApiKey,
    this.minimaxBaseUrl = defaultMinimaxBaseUrl,
    this.deepseekBaseUrl = defaultDeepseekBaseUrl,
    this.minimaxEndpoint,
    this.minimaxPolishEndpoint,
    this.deepseekEndpoint,
    this.minimaxTranscriptionModel = defaultTranscriptionModel,
    this.minimaxPolishModel = defaultMinimaxPolishModel,
    String deepseekPolishModel = defaultDeepseekPolishModel,
    this.minimaxTtsModel = defaultTtsModel,
  }) : _storedDeepseekModel = deepseekPolishModel;

  /// A provider built from this snapshot must stop when its archive closes
  /// or its settings change. Explicitly injected configurations are static.
  final bool Function()? isCurrent;
  final String? minimaxApiKey;

  /// 仅用于语音克隆的第二把 key：部分套餐含语音合成但不含 voice_clone。
  final String? minimaxCloneApiKey;
  final String? deepseekApiKey;
  final String minimaxBaseUrl;
  final String deepseekBaseUrl;

  /// 完整地址覆盖项：留空时按 baseUrl 派生。测试和专有端点用它。
  final String? minimaxEndpoint;
  final String? minimaxPolishEndpoint;
  final String? deepseekEndpoint;

  final String minimaxTranscriptionModel;
  final String minimaxPolishModel;
  final String _storedDeepseekModel;

  // Keep the release preference intact when the same archive is used in a
  // developer build. A custom gateway retains its own model aliases.
  bool get _officialDeepseek {
    final uri = Uri.tryParse(deepseekEndpoint ?? deepseekBaseUrl);
    return uri?.scheme == 'https' &&
        uri?.host == 'api.deepseek.com' &&
        uri?.port == 443 &&
        uri?.userInfo == '';
  }

  bool get useDevelopmentFlash =>
      !kReleaseMode &&
      (_officialDeepseek ||
          _storedDeepseekModel.trim().toLowerCase() == 'deepseek-v4-pro');
  bool get preferFlashForAgent =>
      !kReleaseMode && _officialDeepseek && deepseekConfigured;

  String get deepseekPolishModel =>
      useDevelopmentFlash ? defaultDeepseekPolishModel : _storedDeepseekModel;
  final String minimaxTtsModel;

  String get minimaxTranscriptionUrl =>
      minimaxEndpoint ??
      '${_withoutTrailingSlash(minimaxBaseUrl)}/speech_to_text';
  String get minimaxPolishUrl =>
      minimaxPolishEndpoint ??
      '${_withoutTrailingSlash(minimaxBaseUrl)}/chat/completions';
  String get deepseekPolishUrl =>
      deepseekEndpoint ??
      '${_withoutTrailingSlash(deepseekBaseUrl)}/chat/completions';

  bool get minimaxConfigured => minimaxApiKey?.trim().isNotEmpty ?? false;
  bool get minimaxCloneConfigured =>
      minimaxCloneApiKey?.trim().isNotEmpty ?? false;
  String? get effectiveCloneApiKey =>
      minimaxCloneConfigured ? minimaxCloneApiKey : minimaxApiKey;

  /// 合成用的 key：克隆音色只在建立它的那把 key 上可合成，
  /// 配置了克隆 key 时优先用它；标准音色沿用主 key。
  String? effectiveTtsApiKey({bool clonedVoice = false}) =>
      clonedVoice && minimaxCloneConfigured
      ? minimaxCloneApiKey
      : minimaxApiKey;
  bool get deepseekConfigured => deepseekApiKey?.trim().isNotEmpty ?? false;
}

abstract interface class AiTranscriptionService {
  String get provider;
  bool get configured;
  Future<String> transcribe({
    required String entryId,
    required List<String> audioPaths,
  });
}

abstract interface class AiPolishService {
  String get provider;
  bool get configured;
  Future<String> polish({required String entryId, required String sourceText});
}

abstract interface class AiGrowthService {
  String get provider;
  bool get configured;
  Future<GrowthFragmentSuggestion> generate({
    required String sourceText,
    required SongSnapshot? song,
    required DateTime occurredAt,
  });
}

class FakeGrowthService implements AiGrowthService {
  const FakeGrowthService(this.suggestion, {this.provider = 'fake'});

  final GrowthFragmentSuggestion suggestion;
  @override
  final String provider;
  @override
  bool get configured => true;
  @override
  Future<GrowthFragmentSuggestion> generate({
    required String sourceText,
    required SongSnapshot? song,
    required DateTime occurredAt,
  }) async => suggestion;
}

class FakeTranscriptionService implements AiTranscriptionService {
  const FakeTranscriptionService(this.text, {this.provider = 'fake'});
  final String text;
  @override
  final String provider;
  @override
  bool get configured => true;
  @override
  Future<String> transcribe({
    required String entryId,
    required List<String> audioPaths,
  }) async => text;
}

class FakePolishService implements AiPolishService {
  const FakePolishService(this.text, {this.provider = 'fake'});
  final String text;
  @override
  final String provider;
  @override
  bool get configured => true;
  @override
  Future<String> polish({
    required String entryId,
    required String sourceText,
  }) async => text;
}

class AiServices {
  const AiServices({
    required this.transcription,
    required this.polish,
    this.growth = const _UnconfiguredGrowth(),
  });

  factory AiServices.unconfigured() => const AiServices(
    transcription: _UnconfiguredTranscription(),
    polish: _UnconfiguredPolish(),
  );

  factory AiServices.fromConfig(AiProviderConfig config) => AiServices(
    transcription: _TranscriptionChain(
      primary: MiniMaxTranscriptionService(
        apiKey: config.minimaxApiKey,
        endpoint: config.minimaxTranscriptionUrl,
        modelName: config.minimaxTranscriptionModel,
      ),
      fallback: DeepSeekTranscriptionService(apiKey: config.deepseekApiKey),
    ),
    polish: _PolishChain(
      primary: MiniMaxPolishService(
        apiKey: config.minimaxApiKey,
        endpoint: config.minimaxPolishUrl,
        modelName: config.minimaxPolishModel,
      ),
      fallback: DeepSeekPolishService(
        apiKey: config.deepseekApiKey,
        endpoint: config.deepseekPolishUrl,
        modelName: config.deepseekPolishModel,
      ),
    ),
    growth: _GrowthChain(
      primary: MiniMaxGrowthService(
        apiKey: config.minimaxApiKey,
        endpoint: config.minimaxPolishUrl,
        modelName: config.minimaxPolishModel,
      ),
      fallback: DeepSeekGrowthService(
        apiKey: config.deepseekApiKey,
        endpoint: config.deepseekPolishUrl,
        modelName: config.deepseekPolishModel,
      ),
    ),
  );

  final AiTranscriptionService transcription;
  final AiPolishService polish;
  final AiGrowthService growth;
}

class AiTextState {
  const AiTextState({
    required this.entryId,
    required this.originalText,
    required this.correctedText,
    required this.pendingPolish,
    required this.confirmedPolish,
    required this.jobs,
  });

  final String entryId;
  final String? originalText;
  final String? correctedText;
  final String? pendingPolish;
  final String? confirmedPolish;
  final List<AiJob> jobs;

  String? get editableText => correctedText ?? originalText;

  static String? _optionalText(Object? value) {
    final text = value as String?;
    return text == null || text.isEmpty ? null : text;
  }
}

class AiJob {
  const AiJob({
    required this.id,
    required this.entryId,
    required this.kind,
    required this.operationId,
    required this.status,
    required this.provider,
    required this.error,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String entryId;
  final String kind;
  final String operationId;
  final String status;
  final String? provider;
  final String? error;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory AiJob.fromRow(Map<String, Object?> row) => AiJob(
    id: row['id'] as String,
    entryId: row['entry_id'] as String,
    kind: row['kind'] as String,
    operationId: row['operation_id'] as String,
    status: row['status'] as String,
    provider: row['provider'] as String?,
    error: row['error'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );
}

class AiStore {
  AiStore(this.database);
  final Database database;

  Future<AiTextState?> get(String entryId) async {
    final rows = await database.query(
      'ai_texts',
      where: 'entry_id = ?',
      whereArgs: [entryId],
    );
    final jobs = await database.query(
      'ai_jobs',
      where: 'entry_id = ?',
      whereArgs: [entryId],
      orderBy: 'created_at DESC',
    );
    if (rows.isEmpty && jobs.isEmpty) return null;
    final row = rows.isEmpty ? <String, Object?>{} : rows.single;
    return AiTextState(
      entryId: entryId,
      originalText: row['original_text'] as String?,
      correctedText: row['corrected_text'] as String?,
      pendingPolish: AiTextState._optionalText(row['pending_polish']),
      confirmedPolish: AiTextState._optionalText(row['confirmed_polish']),
      jobs: jobs.map(AiJob.fromRow).toList(),
    );
  }

  Future<void> saveText(
    String entryId, {
    String? original,
    String? corrected,
    String? pending,
    String? confirmed,
    String? expectedSource,
  }) => database.transaction((txn) async {
    final current = await txn.query(
      'ai_texts',
      where: 'entry_id = ?',
      whereArgs: [entryId],
    );
    final old = current.isEmpty ? <String, Object?>{} : current.single;
    final source = (old['corrected_text'] ?? old['original_text']) as String?;
    if (expectedSource != null && expectedSource != source?.trim()) {
      throw const RecordConflict('原文已修正，请重新润色。');
    }
    if (confirmed != null && old['pending_polish'] != confirmed) {
      throw const RecordConflict('待确认版本已变化，请重新核对。');
    }
    if (original != null || pending?.isNotEmpty == true) {
      final allowed = await txn.rawQuery(
        'SELECT e.id FROM entries e LEFT JOIN entries p ON p.id = e.parent_id WHERE e.id = ? AND e.allow_ai = 1 AND (e.parent_id IS NULL OR p.allow_ai = 1)',
        [entryId],
      );
      if (allowed.isEmpty) throw const RecordConflict('AI 参考权限已撤回，本次结果未保存。');
    }
    final changed = corrected != null && corrected.trim() != source?.trim();
    await txn.insert('ai_texts', {
      'entry_id': entryId,
      'original_text': old['original_text'] ?? original,
      'corrected_text': corrected ?? old['corrected_text'],
      'pending_polish': pending ?? (changed ? null : old['pending_polish']),
      'confirmed_polish': confirmed ?? old['confirmed_polish'],
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  Future<AiJob?> job(String operationId) async {
    final rows = await database.query(
      'ai_jobs',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    return rows.isEmpty ? null : AiJob.fromRow(rows.single);
  }

  Future<void> saveJob({
    required String entryId,
    required String kind,
    required String operationId,
    required String status,
    String? provider,
    String? error,
    String? sourceText,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = await job(operationId);
    await database.insert('ai_jobs', {
      'id': current?.id ?? operationId,
      'entry_id': entryId,
      'kind': kind,
      'operation_id': operationId,
      'status': status,
      'provider': provider,
      'error': error,
      'source_text': sourceText,
      'created_at': current == null
          ? now
          : current.createdAt.millisecondsSinceEpoch,
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

class AiCoordinator {
  AiCoordinator(this.repository, {AiServices? services})
    : services = services ?? AiServices.unconfigured();
  final RecordRepository repository;
  final AiServices services;

  Future<AiTextState?> state(String entryId) => repository.ai.get(entryId);

  Future<AiTextState?> requestTranscription(String entryId) async {
    await _ensureAllowed(entryId);
    final recordings = await repository.recordings.forEntry(entryId);
    final paths = recordings
        .expand((item) => item.segments.map((segment) => segment.path))
        .toList();
    if (paths.isEmpty) throw const RecordConflict('这条记录没有可转写的原音。');
    const kind = 'transcription';
    final operationId = 'ai-transcription:$entryId';
    final existing = await repository.ai.job(operationId);
    if (existing?.status == 'succeeded') return state(entryId);
    if (!services.transcription.configured) {
      await repository.ai.saveJob(
        entryId: entryId,
        kind: kind,
        operationId: operationId,
        status: 'not_configured',
        provider: services.transcription.provider,
        error: '${services.transcription.provider} 尚未配置',
      );
      repository.notifyChanged();
      return state(entryId);
    }
    await repository.ai.saveJob(
      entryId: entryId,
      kind: kind,
      operationId: operationId,
      status: 'running',
      provider: services.transcription.provider,
    );
    try {
      final text = await services.transcription.transcribe(
        entryId: entryId,
        audioPaths: paths,
      );
      await repository.ai.saveText(entryId, original: text);
      await repository.ai.saveJob(
        entryId: entryId,
        kind: kind,
        operationId: operationId,
        status: 'succeeded',
        provider: services.transcription.provider,
      );
    } catch (error) {
      await repository.ai.saveJob(
        entryId: entryId,
        kind: kind,
        operationId: operationId,
        status: 'failed',
        provider: services.transcription.provider,
        error: '$error',
      );
    }
    repository.notifyChanged();
    return state(entryId);
  }

  Future<AiTextState?> saveCorrection(String entryId, String text) async {
    await repository.ai.saveText(entryId, corrected: text);
    repository.notifyChanged();
    return state(entryId);
  }

  Future<AiTextState?> requestPolish(String entryId) async {
    await _ensureAllowed(entryId);
    final current = await state(entryId);
    final source = current?.editableText?.trim();
    if (source == null || source.isEmpty) {
      throw const RecordConflict('请先取得或修正转写原文。');
    }
    final operationId =
        'ai-polish:$entryId:${sha256.convert(utf8.encode(source)).toString()}';
    final existing = await repository.ai.job(operationId);
    if (existing?.status == 'succeeded' && current?.pendingPolish != null) {
      return current;
    }
    if (!services.polish.configured) {
      await repository.ai.saveJob(
        entryId: entryId,
        kind: 'polish',
        operationId: operationId,
        status: 'not_configured',
        provider: services.polish.provider,
        error: '${services.polish.provider} 尚未配置',
        sourceText: source,
      );
      repository.notifyChanged();
      return state(entryId);
    }
    await repository.ai.saveJob(
      entryId: entryId,
      kind: 'polish',
      operationId: operationId,
      status: 'running',
      provider: services.polish.provider,
      sourceText: source,
    );
    try {
      final text = await services.polish.polish(
        entryId: entryId,
        sourceText: source,
      );
      await repository.ai.saveText(
        entryId,
        pending: text,
        expectedSource: source,
      );
      await repository.ai.saveJob(
        entryId: entryId,
        kind: 'polish',
        operationId: operationId,
        status: 'succeeded',
        provider: services.polish.provider,
        sourceText: source,
      );
    } catch (error) {
      await repository.ai.saveJob(
        entryId: entryId,
        kind: 'polish',
        operationId: operationId,
        status: 'failed',
        provider: services.polish.provider,
        error: '$error',
        sourceText: source,
      );
    }
    repository.notifyChanged();
    return state(entryId);
  }

  Future<AiTextState?> confirmPolish(String entryId) async {
    final current = await state(entryId);
    final pending = current?.pendingPolish;
    if (pending == null || pending.isEmpty) {
      throw const RecordConflict('没有待确认的润色版本。');
    }
    await repository.ai.saveText(entryId, confirmed: pending, pending: '');
    repository.notifyChanged();
    return state(entryId);
  }

  Future<GrowthFragmentSuggestion> requestGrowthSuggestion({
    required String sourceText,
    required SongSnapshot? song,
    required DateTime occurredAt,
  }) async {
    if (!services.growth.configured) {
      throw AiNotConfigured(services.growth.provider);
    }
    return services.growth.generate(
      sourceText: sourceText,
      song: song,
      occurredAt: occurredAt,
    );
  }

  Future<void> _ensureAllowed(String entryId) async {
    if (!await repository.effectiveAiPermission(entryId)) {
      throw const RecordConflict('这条记录已排除 AI 参考，未发起请求。');
    }
  }
}

class _UnconfiguredGrowth implements AiGrowthService {
  const _UnconfiguredGrowth();
  @override
  String get provider => 'MiniMax/DeepSeek';
  @override
  bool get configured => false;
  @override
  Future<GrowthFragmentSuggestion> generate({
    required String sourceText,
    required SongSnapshot? song,
    required DateTime occurredAt,
  }) => throw AiNotConfigured(provider);
}

class _GrowthChain implements AiGrowthService {
  const _GrowthChain({required this.primary, required this.fallback});
  final AiGrowthService primary;
  final AiGrowthService fallback;
  @override
  String get provider => '${primary.provider}/${fallback.provider}';
  @override
  bool get configured => primary.configured || fallback.configured;
  @override
  Future<GrowthFragmentSuggestion> generate({
    required String sourceText,
    required SongSnapshot? song,
    required DateTime occurredAt,
  }) async {
    Object? primaryError;
    if (primary.configured) {
      try {
        return await primary.generate(
          sourceText: sourceText,
          song: song,
          occurredAt: occurredAt,
        );
      } catch (error) {
        primaryError = error;
      }
    }
    if (fallback.configured) {
      return fallback.generate(
        sourceText: sourceText,
        song: song,
        occurredAt: occurredAt,
      );
    }
    if (primaryError != null) throw primaryError;
    throw AiNotConfigured(provider);
  }
}

class _UnconfiguredTranscription implements AiTranscriptionService {
  const _UnconfiguredTranscription();
  @override
  String get provider => 'MiniMax/DeepSeek';
  @override
  bool get configured => false;
  @override
  Future<String> transcribe({
    required String entryId,
    required List<String> audioPaths,
  }) => throw AiNotConfigured(provider);
}

class _UnconfiguredPolish implements AiPolishService {
  const _UnconfiguredPolish();
  @override
  String get provider => 'MiniMax/DeepSeek';
  @override
  bool get configured => false;
  @override
  Future<String> polish({
    required String entryId,
    required String sourceText,
  }) => throw AiNotConfigured(provider);
}

class _TranscriptionChain implements AiTranscriptionService {
  const _TranscriptionChain({required this.primary, required this.fallback});
  final AiTranscriptionService primary;
  final AiTranscriptionService fallback;
  @override
  String get provider => '${primary.provider}/${fallback.provider}';
  @override
  bool get configured => primary.configured || fallback.configured;
  @override
  Future<String> transcribe({
    required String entryId,
    required List<String> audioPaths,
  }) async {
    Object? primaryError;
    if (primary.configured) {
      try {
        return await primary.transcribe(
          entryId: entryId,
          audioPaths: audioPaths,
        );
      } catch (error) {
        primaryError = error;
      }
    }
    if (fallback.configured) {
      return fallback.transcribe(entryId: entryId, audioPaths: audioPaths);
    }
    final error = primaryError;
    if (error != null) throw error;
    throw AiNotConfigured(provider);
  }
}

class _PolishChain implements AiPolishService {
  const _PolishChain({required this.primary, required this.fallback});
  final AiPolishService primary;
  final AiPolishService fallback;
  @override
  String get provider => '${primary.provider}/${fallback.provider}';
  @override
  bool get configured => primary.configured || fallback.configured;
  @override
  Future<String> polish({
    required String entryId,
    required String sourceText,
  }) async {
    Object? primaryError;
    if (primary.configured) {
      try {
        return await primary.polish(entryId: entryId, sourceText: sourceText);
      } catch (error) {
        primaryError = error;
      }
    }
    if (fallback.configured) {
      return fallback.polish(entryId: entryId, sourceText: sourceText);
    }
    final error = primaryError;
    if (error != null) throw error;
    throw AiNotConfigured(provider);
  }
}

class MiniMaxTranscriptionService extends _HttpTranscriptionService {
  MiniMaxTranscriptionService({
    super.apiKey,
    String? endpoint,
    String? modelName,
  }) : super(
         providerName: 'MiniMax',
         endpoint: endpoint ?? 'https://api.minimaxi.com/v1/speech_to_text',
         modelName: modelName ?? defaultTranscriptionModel,
       );
}

class DeepSeekTranscriptionService extends _HttpTranscriptionService {
  DeepSeekTranscriptionService({super.apiKey, String? endpoint})
    : super(
        providerName: 'DeepSeek',
        endpoint: endpoint ?? '',
        modelName: 'deepseek-chat',
      );

  @override
  bool get configured => false;

  @override
  Future<String> transcribe({
    required String entryId,
    required List<String> audioPaths,
  }) => throw const AiNotConfigured('DeepSeek 不提供本地音频转写适配');
}

class MiniMaxPolishService extends _HttpPolishService {
  MiniMaxPolishService({super.apiKey, String? endpoint, String? modelName})
    : super(
        providerName: 'MiniMax',
        endpoint: endpoint ?? 'https://api.minimaxi.com/v1/chat/completions',
        modelName: modelName ?? defaultMinimaxPolishModel,
      );
}

class DeepSeekPolishService extends _HttpPolishService {
  DeepSeekPolishService({super.apiKey, String? endpoint, String? modelName})
    : super(
        providerName: 'DeepSeek',
        endpoint: endpoint ?? 'https://api.deepseek.com/v1/chat/completions',
        modelName: modelName ?? defaultDeepseekPolishModel,
      );
}

class MiniMaxGrowthService extends _HttpGrowthService {
  MiniMaxGrowthService({super.apiKey, String? endpoint, String? modelName})
    : super(
        providerName: 'MiniMax',
        endpoint: endpoint ?? 'https://api.minimaxi.com/v1/chat/completions',
        modelName: modelName ?? defaultMinimaxPolishModel,
      );
}

class DeepSeekGrowthService extends _HttpGrowthService {
  DeepSeekGrowthService({super.apiKey, String? endpoint, String? modelName})
    : super(
        providerName: 'DeepSeek',
        endpoint: endpoint ?? 'https://api.deepseek.com/v1/chat/completions',
        modelName: modelName ?? defaultDeepseekPolishModel,
      );
}

abstract class _HttpGrowthService implements AiGrowthService {
  _HttpGrowthService({
    required this.providerName,
    this.apiKey,
    required this.endpoint,
    required this.modelName,
  });

  final String providerName;
  final String? apiKey;
  final String endpoint;
  final String modelName;

  @override
  String get provider => providerName;

  @override
  bool get configured => apiKey?.trim().isNotEmpty ?? false;

  @override
  Future<GrowthFragmentSuggestion> generate({
    required String sourceText,
    required SongSnapshot? song,
    required DateTime occurredAt,
  }) async {
    if (!configured) throw AiNotConfigured(provider);
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(endpoint));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $apiKey')
        ..contentType = ContentType.json;
      final songText = song == null
          ? '没有关联歌曲'
          : '${song.title} - ${song.artist}';
      request.write(
        jsonEncode({
          'model': modelName,
          'messages': [
            {
              'role': 'system',
              'content':
                  '你负责整理亲子成长记录。只根据用户原话生成 JSON，不能补造事实。'
                  '返回对象必须只有 title、summary、keywords 三个字段。'
                  'title 是不超过 24 字的标题，summary 是不超过 80 字的摘要，'
                  'keywords 是 3 到 5 个简短中文关键词。',
            },
            {
              'role': 'user',
              'content':
                  '发生时间：${occurredAt.toIso8601String()}\n'
                  '歌曲：$songText\n用户原话：$sourceText',
            },
          ],
          'temperature': 0.2,
        }),
      );
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('AI HTTP ${response.statusCode}: $body');
      }
      final decoded = jsonDecode(body);
      String? raw;
      if (decoded is Map && decoded['text'] is String) {
        raw = decoded['text'] as String;
      } else if (decoded is Map &&
          decoded['choices'] is List &&
          (decoded['choices'] as List).isNotEmpty) {
        final first = (decoded['choices'] as List).first;
        if (first is Map &&
            first['message'] is Map &&
            (first['message'] as Map)['content'] is String) {
          raw = (first['message'] as Map)['content'] as String;
        }
      }
      if (raw == null) throw const FormatException('AI 响应缺少 JSON 内容');
      var text = cleanModelText(raw).trim();
      if (text.startsWith('```')) {
        text = text.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
        text = text.replaceFirst(RegExp(r'\s*```$'), '');
      }
      final value = jsonDecode(text);
      if (value is! Map) throw const FormatException('AI 返回的成长片段不是对象');
      final title = value['title'];
      final summary = value['summary'];
      final keywords = value['keywords'];
      if (title is! String || summary is! String || keywords is! List) {
        throw const FormatException('AI 返回的成长片段字段不完整');
      }
      final normalizedKeywords = keywords
          .whereType<String>()
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .take(5)
          .toList();
      if (title.trim().isEmpty ||
          summary.trim().isEmpty ||
          normalizedKeywords.isEmpty) {
        throw const FormatException('AI 返回的成长片段内容为空');
      }
      return GrowthFragmentSuggestion(
        title: title.trim(),
        summary: summary.trim(),
        keywords: normalizedKeywords,
      );
    } finally {
      client.close(force: true);
    }
  }
}

abstract class _HttpTranscriptionService implements AiTranscriptionService {
  _HttpTranscriptionService({
    required this.providerName,
    this.apiKey,
    required this.endpoint,
    required this.modelName,
  });
  final String providerName;
  final String? apiKey;
  final String endpoint;
  final String modelName;
  @override
  String get provider => providerName;
  @override
  bool get configured => apiKey?.trim().isNotEmpty ?? false;
  @override
  Future<String> transcribe({
    required String entryId,
    required List<String> audioPaths,
  }) async {
    if (!configured) throw AiNotConfigured(provider);
    final client = HttpClient();
    try {
      Future<String> transcribeFile(String audioPath) async {
        final file = File(audioPath);
        if (!await file.exists()) {
          throw const RecordConflict('原音文件缺失，未发起 AI 请求。');
        }
        final boundary =
            'tianlai-${DateTime.now().microsecondsSinceEpoch}-${audioPath.hashCode}';
        final request = await client.postUrl(Uri.parse(endpoint));
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
        request.headers.set('language', 'zh');
        request.headers.contentType = ContentType(
          'multipart',
          'form-data',
          parameters: {'boundary': boundary},
        );
        request.add(
          utf8.encode(
            '--$boundary\r\nContent-Disposition: form-data; name="model"\r\n\r\n$modelName\r\n',
          ),
        );
        request.add(
          utf8.encode(
            '--$boundary\r\nContent-Disposition: form-data; name="response_format"\r\n\r\njson\r\n',
          ),
        );
        request.add(
          utf8.encode(
            '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="${file.uri.pathSegments.last}"\r\nContent-Type: audio/wav\r\n\r\n',
          ),
        );
        request.add(await file.readAsBytes());
        request.add(utf8.encode('\r\n'));
        request.add(utf8.encode('--$boundary--\r\n'));
        final response = await request.close();
        final body = await response.transform(utf8.decoder).join();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException('AI HTTP ${response.statusCode}: $body');
        }
        final decoded = jsonDecode(body);
        if (decoded is Map && decoded['text'] is String) {
          final text = cleanModelText(decoded['text'] as String);
          if (text.isEmpty) {
            throw const FormatException(
              '没有识别到语音。可能是录音太轻、离麦克风太远或只有环境声；'
              '靠近麦克风重录后再试，或改用其他 OpenAI 兼容的转写地址。',
            );
          }
          return text;
        }
        throw const FormatException('AI 转写响应缺少 text');
      }

      final texts = <String>[];
      for (final audioPath in audioPaths) {
        final text = cleanModelText(await transcribeFile(audioPath));
        if (text.isNotEmpty) texts.add(text);
      }
      if (texts.isEmpty) {
        throw const FormatException('转写结果为空，未保存原文。');
      }
      return texts.join('\n');
    } finally {
      client.close(force: true);
    }
  }
}

abstract class _HttpPolishService implements AiPolishService {
  _HttpPolishService({
    required this.providerName,
    this.apiKey,
    required this.endpoint,
    required this.modelName,
  });
  final String providerName;
  final String? apiKey;
  final String endpoint;
  final String modelName;
  @override
  String get provider => providerName;
  @override
  bool get configured => apiKey?.trim().isNotEmpty ?? false;
  @override
  Future<String> polish({
    required String entryId,
    required String sourceText,
  }) async {
    if (!configured) throw AiNotConfigured(provider);
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(endpoint));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'model': modelName,
          'messages': [
            {'role': 'system', 'content': '请只润色用户原话，保持事实、口吻和情绪，不新增未表达的信息。'},
            {'role': 'user', 'content': sourceText},
          ],
          'temperature': 0.3,
        }),
      );
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('AI HTTP ${response.statusCode}: $body');
      }
      final decoded = jsonDecode(body);
      String? raw;
      if (decoded is Map && decoded['text'] is String) {
        raw = decoded['text'] as String;
      } else if (decoded is Map &&
          decoded['choices'] is List &&
          (decoded['choices'] as List).isNotEmpty) {
        final first = (decoded['choices'] as List).first;
        if (first is Map &&
            first['message'] is Map &&
            (first['message'] as Map)['content'] is String) {
          raw = (first['message'] as Map)['content'] as String;
        }
      }
      if (raw == null) throw const FormatException('AI 响应缺少 text');
      final text = cleanModelText(raw);
      if (text.isEmpty) {
        throw const FormatException('模型只返回了思考过程，没有给出润色正文。');
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }
}
