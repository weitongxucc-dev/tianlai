import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../ai/ai_services.dart' show defaultTtsModel;

/// MiniMax 官方预设音色中适合家庭陪伴的一小组。供应商可能调整可用范围，
/// 不可用时会由合成请求返回明确原因，不在这里假装成功。
class StandardVoice {
  const StandardVoice(this.id, this.name, this.description);
  final String id;
  final String name;
  final String description;

  String get selection => 'standard:$id';
}

const standardVoices = <StandardVoice>[
  StandardVoice('female-shaonv', '少女', '清澈、轻快'),
  StandardVoice('female-tianmei', '甜美女性', '柔和、亲近'),
  StandardVoice('female-chengshu', '成熟女性', '平稳、温和'),
  StandardVoice('male-qn-qingse', '青涩青年', '自然、日常'),
  StandardVoice('male-qn-jingying', '精英青年', '沉稳、清楚'),
  StandardVoice('presenter_female', '女性主持人', '端正、明亮'),
  StandardVoice('presenter_male', '男性主持人', '端正、厚重'),
  StandardVoice('lovely_girl', '萌萌女童', '稚气、活泼'),
  StandardVoice('clever_boy', '聪明男童', '清亮、机灵'),
];

class VoiceNotConfigured implements Exception {
  const VoiceNotConfigured();
  @override
  String toString() => 'MiniMax 尚未配置，无法合成或克隆声音';
}

/// 语音服务的可读失败。带上供应商状态码，界面能区分“套餐不支持”
/// 和一般的网络/参数问题，而不是一律显示“失败”。
class VoiceFailure implements Exception {
  const VoiceFailure(this.message, {this.code});
  final String message;
  final int? code;
  @override
  String toString() => message;
}

/// 用户能听懂的失败说明。供应商原文附在后面，便于排查而不丢证据。
/// 2061 既可能出现在克隆请求，也可能是合成模型不在套餐内，按动作区分。
String describeVoiceCode(
  int? code,
  String? providerMessage, {
  bool cloning = false,
}) {
  final detail = (providerMessage ?? '').trim();
  switch (code) {
    case 2061:
      if (cloning) {
        return '当前 MiniMax 套餐不支持语音克隆（voice_clone）。'
            '请在 MiniMax 控制台开通「语音克隆」的按量付费 API key，再回到这里重试。';
      }
      return '当前 MiniMax 套餐不支持这个语音合成模型。'
          '请到 AI 配置更换「语音合成模型」，或升级套餐后再试。';
    case 1004:
      return 'MiniMax 拒绝了当前 key（鉴权失败），请到 AI 配置检查。';
    case 1008:
      return 'MiniMax 账户余额不足，本次没有生成声音。';
    case 1002:
      return '请求过于频繁，稍后再试。';
    case 1000:
      return '供应商处理超时，本次没有生成声音。';
    default:
      if (detail.isEmpty) return '语音服务没有返回可用结果。';
      return '语音服务未完成：$detail';
  }
}

/// 把「原文 → 拼音」映射转成 t2a_v2 的 `pronunciation_dict.tone` 条目。
/// 拼音按空格分词，每个音节自动加半角括号；已带括号的音标原样保留。
/// 只影响朗读发音，合成文字仍是正确写法。
List<String> pronunciationEntries(Map<String, String> rules) {
  final entries = <String>[];
  for (final entry in rules.entries) {
    final word = entry.key.trim();
    final tokens = entry.value
        .trim()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty);
    if (word.isEmpty || tokens.isEmpty) continue;
    final phones = tokens
        .map((token) => token.startsWith('(') ? token : '($token)')
        .join();
    entries.add('$word/$phones');
  }
  return entries;
}

class VoiceService {
  VoiceService({
    required this.apiKey,
    this.cloneApiKey,
    this.fallbackSynthesisKey,
    required this.baseUrl,
    this.model = defaultTtsModel,
  });

  final String? apiKey;

  /// 克隆专用的第二把 key；为空时沿用 [apiKey]。
  final String? cloneApiKey;

  /// 合成失败（余额不足）时换用的另一把 key。同一账号的两把 key 能力会变化：
  /// token plan 有时能合成克隆音色，按量付费 key 也可能临时没余额。
  final String? fallbackSynthesisKey;
  final String baseUrl;
  final String model;

  bool get configured => apiKey?.trim().isNotEmpty ?? false;
  bool get cloneConfigured =>
      (cloneApiKey?.trim().isNotEmpty ?? false) || configured;
  String get _cloneKey => (cloneApiKey?.trim().isNotEmpty ?? false)
      ? cloneApiKey!.trim()
      : apiKey!.trim();

  String get _root {
    final value = baseUrl.trim();
    return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  }

  Uri get ttsUrl => Uri.parse('$_root/t2a_v2');
  Uri get uploadUrl => Uri.parse('$_root/files/upload');
  Uri get cloneUrl => Uri.parse('$_root/voice_clone');

  /// 合成一段话，返回可保存的音频字节（mp3）。[speed] 与 [pitch]
  /// 只改变朗读方式，不改变克隆音色本身。
  ///
  /// 首选 key 报余额不足时，用 [fallbackSynthesisKey] 再试一次。
  /// 1008 表示供应商没有生成音频，重试不会重复扣费。
  Future<Uint8List> synthesize({
    required String text,
    required String voiceId,
    double speed = 1,
    int pitch = 0,
    Map<String, String> pronunciation = const {},
  }) async {
    if (!configured) throw const VoiceNotConfigured();
    final content = text.trim();
    if (content.isEmpty) throw const VoiceFailure('没有可合成的文字。');
    if (content.length > 2000) {
      throw const VoiceFailure('一次最多合成 2000 字，请缩短后再试。');
    }
    final safeSpeed = speed.clamp(0.5, 2.0).toDouble();
    final safePitch = pitch.clamp(-12, 12).toInt();
    try {
      return await _synthesizeWith(
        key: apiKey!.trim(),
        content: content,
        voiceId: voiceId,
        speed: safeSpeed,
        pitch: safePitch,
        pronunciation: pronunciation,
      );
    } on VoiceFailure catch (error) {
      final fallback = fallbackSynthesisKey?.trim();
      if (error.code != 1008 ||
          fallback == null ||
          fallback.isEmpty ||
          fallback == apiKey!.trim()) {
        rethrow;
      }
      return _synthesizeWith(
        key: fallback,
        content: content,
        voiceId: voiceId,
        speed: safeSpeed,
        pitch: safePitch,
        pronunciation: pronunciation,
      );
    }
  }

  Future<Uint8List> _synthesizeWith({
    required String key,
    required String content,
    required String voiceId,
    required double speed,
    required int pitch,
    required Map<String, String> pronunciation,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.postUrl(ttsUrl);
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $key',
      );
      request.headers.contentType = ContentType.json;
      final payload = <String, Object>{
        'model': model,
        'text': content,
        'stream': false,
        'voice_setting': {
          'voice_id': voiceId,
          'speed': speed,
          'vol': 1,
          'pitch': pitch,
        },
        'audio_setting': {
          'sample_rate': 32000,
          'bitrate': 128000,
          'format': 'mp3',
          'channel': 1,
        },
      };
      final entries = pronunciationEntries(pronunciation);
      if (entries.isNotEmpty) {
        payload['pronunciation_dict'] = {'tone': entries};
      }
      request.write(jsonEncode(payload));
      final response = await request.close().timeout(
        const Duration(minutes: 2),
      );
      final body = await response.transform(utf8.decoder).join();
      final decoded = _decodeJson(body);
      final code = _statusCode(decoded);
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          (code != null && code != 0)) {
        throw VoiceFailure(
          describeVoiceCode(code, _statusMessage(decoded)),
          code: code,
        );
      }
      final data = decoded is Map ? decoded['data'] : null;
      final encoded = data is Map ? data['audio'] : null;
      if (encoded is! String || encoded.trim().isEmpty) {
        throw const VoiceFailure('语音服务返回了空音频，未保存。');
      }
      final bytes = decodeAudioPayload(encoded);
      if (bytes.isEmpty) throw const VoiceFailure('语音服务返回了空音频，未保存。');
      return bytes;
    } on SocketException catch (error) {
      throw VoiceFailure('网络不可用，声音没有生成：${error.message}');
    } finally {
      client.close(force: true);
    }
  }

  /// 上传素材并建立克隆音色，返回供应商音色 ID。
  /// 调用方负责确认授权与素材时长；这里只做请求和可读错误。
  Future<String> cloneVoice({
    required String sourcePath,
    required String voiceId,
  }) async {
    if (!cloneConfigured) throw const VoiceNotConfigured();
    final file = File(sourcePath);
    if (!await file.exists()) {
      throw const VoiceFailure('克隆素材不存在，未上传。');
    }
    final size = await file.length();
    if (size > 20 * 1024 * 1024) {
      throw const VoiceFailure('克隆素材超过 20MB，请换一段更短的录音。');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final fileId = await _upload(client, file);
      final request = await client.postUrl(cloneUrl);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_cloneKey');
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'file_id': fileId,
          'voice_id': voiceId,
          'need_noise_reduction': true,
          'need_volume_normalization': true,
        }),
      );
      final response = await request.close().timeout(
        const Duration(minutes: 3),
      );
      final body = await response.transform(utf8.decoder).join();
      final decoded = _decodeJson(body);
      final code = _statusCode(decoded);
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          (code != null && code != 0)) {
        throw VoiceFailure(
          describeVoiceCode(code, _statusMessage(decoded), cloning: true),
          code: code,
        );
      }
      final returned = decoded is Map ? decoded['voice_id'] : null;
      if (returned is String && returned.trim().isNotEmpty) return returned;
      return voiceId;
    } on SocketException catch (error) {
      throw VoiceFailure('网络不可用，音色没有建立：${error.message}');
    } finally {
      client.close(force: true);
    }
  }

  Future<Object?> _upload(HttpClient client, File file) async {
    final boundary =
        'tianlai-voice-${DateTime.now().microsecondsSinceEpoch}';
    final request = await client.postUrl(uploadUrl);
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_cloneKey');
    request.headers.contentType = ContentType(
      'multipart',
      'form-data',
      parameters: {'boundary': boundary},
    );
    request.add(
      utf8.encode(
        '--$boundary\r\nContent-Disposition: form-data; name="purpose"\r\n\r\nvoice_clone\r\n',
      ),
    );
    request.add(
      utf8.encode(
        '--$boundary\r\nContent-Disposition: form-data; name="file"; '
        'filename="${file.uri.pathSegments.last}"\r\n'
        'Content-Type: audio/wav\r\n\r\n',
      ),
    );
    request.add(await file.readAsBytes());
    request.add(utf8.encode('\r\n--$boundary--\r\n'));
    final response = await request.close().timeout(
      const Duration(minutes: 2),
    );
    final body = await response.transform(utf8.decoder).join();
    final decoded = _decodeJson(body);
    final code = _statusCode(decoded);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        (code != null && code != 0)) {
      throw VoiceFailure(
        describeVoiceCode(code, _statusMessage(decoded), cloning: true),
        code: code,
      );
    }
    final upload = decoded is Map ? decoded['file'] : null;
    final id = upload is Map ? upload['file_id'] : null;
    if (id == null) throw const VoiceFailure('素材上传成功但没有返回文件标识。');
    return id;
  }
}

Object? _decodeJson(String body) {
  try {
    return jsonDecode(body);
  } on FormatException {
    return null;
  }
}

int? _statusCode(Object? decoded) {
  final base = decoded is Map ? decoded['base_resp'] : null;
  final code = base is Map ? base['status_code'] : null;
  return code is num ? code.toInt() : null;
}

String? _statusMessage(Object? decoded) {
  final base = decoded is Map ? decoded['base_resp'] : null;
  final message = base is Map ? base['status_msg'] : null;
  return message is String ? message : null;
}

/// `data.audio` 在官方接口里是十六进制；部分兼容代理返回 base64。
/// 按内容判断，避免把 base64 当十六进制解得半截音频。
Uint8List decodeAudioPayload(String encoded) {
  final value = encoded.trim();
  final isHex =
      value.length.isEven && RegExp(r'^[0-9a-fA-F]+$').hasMatch(value);
  if (isHex) {
    final bytes = Uint8List(value.length ~/ 2);
    for (var index = 0; index < bytes.length; index++) {
      bytes[index] = int.parse(
        value.substring(index * 2, index * 2 + 2),
        radix: 16,
      );
    }
    return bytes;
  }
  try {
    return base64Decode(value);
  } on FormatException {
    throw const VoiceFailure('语音服务返回的音频无法识别。');
  }
}

/// 拼接多段原生 WAV（同一录音会话的片段）为一段，供克隆上传。
/// 只接受本应用录制的标准 44 字节头 PCM，不做重采样；格式不一致直接拒绝。
Future<File> mergeWavSegments(List<String> paths, File target) async {
  if (paths.isEmpty) throw const VoiceFailure('没有可上传的原音片段。');
  final first = await File(paths.first).readAsBytes();
  if (first.length < 44) throw const VoiceFailure('原音文件不完整，未上传。');
  final header = first.sublist(0, 44);
  bool ascii(int offset, String value) =>
      String.fromCharCodes(header.sublist(offset, offset + value.length)) ==
      value;
  if (!ascii(0, 'RIFF') || !ascii(8, 'WAVE') || !ascii(36, 'data')) {
    throw const VoiceFailure('原音不是可上传的 WAV，未上传。');
  }
  final pcm = BytesBuilder(copy: false);
  for (final filePath in paths) {
    final bytes = await File(filePath).readAsBytes();
    if (bytes.length < 44) throw const VoiceFailure('原音片段不完整，未上传。');
    if (!_sameFormat(header, bytes.sublist(0, 44))) {
      throw const VoiceFailure('原音片段格式不一致，未上传。');
    }
    pcm.add(bytes.sublist(44));
  }
  final merged = BytesBuilder();
  final mergedHeader = Uint8List.fromList(header);
  final mergedData = pcm.toBytes();
  ByteData.sublistView(mergedHeader).setUint32(
    4,
    36 + mergedData.length,
    Endian.little,
  );
  ByteData.sublistView(mergedHeader).setUint32(
    40,
    mergedData.length,
    Endian.little,
  );
  merged.add(mergedHeader);
  merged.add(mergedData);
  await target.parent.create(recursive: true);
  await target.writeAsBytes(merged.toBytes(), flush: true);
  return target;
}

bool _sameFormat(Uint8List first, Uint8List other) {
  final a = ByteData.sublistView(first);
  final b = ByteData.sublistView(other);
  return a.getUint16(20, Endian.little) == b.getUint16(20, Endian.little) &&
      a.getUint16(22, Endian.little) == b.getUint16(22, Endian.little) &&
      a.getUint32(24, Endian.little) == b.getUint32(24, Endian.little) &&
      a.getUint16(34, Endian.little) == b.getUint16(34, Endian.little);
}
