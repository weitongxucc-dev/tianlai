import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as paths;

import '../records/record.dart';
import '../records/record_repository.dart';

enum AlbumShareTemplate { clear, dark, filmPaper, vinyl }

enum AlbumShareRatio {
  square('1:1'),
  portrait('3:4'),
  story('9:16');

  const AlbumShareRatio(this.label);
  final String label;
}

abstract interface class AlbumShareRenderer {
  Future<void> render({
    required String sourcePath,
    required String outputPath,
    required String quote,
    required String? signature,
    required String? date,
    required AlbumShareTemplate template,
    required AlbumShareRatio ratio,
    bool waveform = false,
  });
}

class AndroidAlbumShareRenderer implements AlbumShareRenderer {
  const AndroidAlbumShareRenderer();
  static const _channel = MethodChannel('app.yanzhen.tianlai/album_share');

  @override
  Future<void> render({
    required String sourcePath,
    required String outputPath,
    required String quote,
    required String? signature,
    required String? date,
    required AlbumShareTemplate template,
    required AlbumShareRatio ratio,
    bool waveform = false,
  }) async {
    await _channel.invokeMethod<void>('render', {
      'sourcePath': sourcePath,
      'outputPath': outputPath,
      'quote': quote,
      'signature': signature,
      'date': date,
      'template': template.name,
      'ratio': ratio.name,
      'waveform': waveform,
    });
  }
}

class AlbumShareResult {
  const AlbumShareResult({
    required this.file,
    required this.template,
    required this.ratio,
  });
  final File file;
  final AlbumShareTemplate template;
  final AlbumShareRatio ratio;
}

class AlbumShareStore {
  AlbumShareStore(this.repository, {AlbumShareRenderer? renderer})
    : renderer = renderer ?? const AndroidAlbumShareRenderer();

  final RecordRepository repository;
  final AlbumShareRenderer renderer;

  Future<AlbumShareResult> create({
    required String photoId,
    required String quote,
    required String? signature,
    required String? date,
    required AlbumShareTemplate template,
    required AlbumShareRatio ratio,
    bool waveform = false,
  }) async {
    final cleanedQuote = quote.trim();
    if (cleanedQuote.isEmpty) throw const RecordConflict('金句不能为空。');
    final photo = await repository.album.get(photoId);
    final source = File(photo.media.path);
    if (!await source.exists()) throw const RecordConflict('照片原件不存在，未生成分享图。');
    final before = (await sha256.bind(source.openRead()).first).toString();
    final id = DateTime.now().microsecondsSinceEpoch;
    final output = File(
      paths.join(
        repository.supportDirectory.path,
        'album-shares',
        '$id-${template.name}-${ratio.name}.png',
      ),
    );
    await output.parent.create(recursive: true);
    try {
      await renderer.render(
        sourcePath: source.path,
        outputPath: output.path,
        quote: cleanedQuote,
        signature: signature?.trim().isEmpty ?? true ? null : signature!.trim(),
        date: date?.trim().isEmpty ?? true ? null : date!.trim(),
        template: template,
        ratio: ratio,
        waveform: waveform,
      );
      if (!await output.exists() || await output.length() == 0) {
        throw const RecordConflict('分享图生成失败，未得到有效 PNG。');
      }
      final header = await output
          .openRead(0, 8)
          .fold<List<int>>([], (all, chunk) => all..addAll(chunk));
      const png = [137, 80, 78, 71, 13, 10, 26, 10];
      if (header.length != png.length ||
          !List.generate(
            png.length,
            (index) => header[index] == png[index],
          ).every((value) => value)) {
        throw const RecordConflict('分享图不是有效 PNG，原照片未改动。');
      }
      final after = (await sha256.bind(source.openRead()).first).toString();
      if (before != after) throw const RecordConflict('原照片在生成过程中发生变化，已拒绝分享图。');
      return AlbumShareResult(file: output, template: template, ratio: ratio);
    } catch (_) {
      if (await output.exists()) await output.delete();
      rethrow;
    }
  }
}
