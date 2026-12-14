import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'package:sqflite/sqflite.dart';

import 'local_sync.dart';
import 'sync_queue.dart';

/// A local interface check also covers startup when the caller has no network
/// status yet. A link can be up while the server is unreachable.
Future<bool> hasCloudNetwork(String projectUrl) async {
  final uri = Uri.tryParse(projectUrl);
  if (uri == null ||
      uri.host.isEmpty ||
      !['http', 'https'].contains(uri.scheme)) {
    return false;
  }
  final host = uri.host;
  if (host == 'localhost' ||
      InternetAddress.tryParse(host)?.isLoopback == true) {
    return true;
  }
  try {
    return (await NetworkInterface.list()).isNotEmpty;
  } on SocketException {
    return false;
  }
}

class BackupOriginal {
  const BackupOriginal(this.id, this.label, this.path, this.digest, this.state);
  final String id;
  final String label;
  final String path;
  final String digest;
  // null means that the user has never selected (or has deselected) the file.
  final SyncMediaState? state;
}

/// Only an explicit upload selection or download call can access Storage.
/// Ordinary metadata synchronization never calls either method.
class MediaCloudSync {
  const MediaCloudSync(this.store, {this.config, HttpClient? client})
    : _client = client;

  final LocalSyncStore store;
  final SupabaseSyncConfig? config;
  final HttpClient? _client;
  static final _activeTransfers = <(Object, String), Future<void>>{};
  static const _idleTimeout = Duration(seconds: 30);

  // Legacy sync_media_states.ready can mean a local attachment is ready.
  // Only a row here represents the user's explicit cloud backup selection.
  static Future<List<BackupOriginal>> originalsOn(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS sync_media_selections (
      media_id TEXT PRIMARY KEY, digest TEXT NOT NULL, state TEXT NOT NULL)''');
    final rows = await db.rawQuery(
      '''SELECT m.id, m.display_name, m.path, m.sha256, m.kind, s.state
      FROM media_originals m LEFT JOIN sync_media_selections s
      ON s.media_id = m.id AND s.digest = m.sha256
      WHERE m.kind != 'link' ORDER BY m.created_at DESC, m.id''',
    );
    return rows.map((row) {
      final name = row['display_name'] as String;
      final fallback = switch (row['kind']) {
        'image' => '照片',
        'video' => '视频',
        'audio' => '录音',
        _ => '文件',
      };
      return BackupOriginal(
        row['id'] as String,
        name.isEmpty
            ? '$fallback · ${p.basename(row['path'] as String)}'
            : name,
        row['path'] as String,
        row['sha256'] as String,
        row['state'] == null
            ? null
            : SyncMediaState.values.byName(row['state'] as String),
      );
    }).toList();
  }

  Future<void> selectOriginal(
    String id,
    bool selected, {
    void Function()? checkActive,
  }) async {
    await store.database.transaction((txn) async {
      final originals = await originalsOn(txn);
      final item = originals.where((v) => v.id == id).firstOrNull;
      if (item == null) throw const SyncInputRejected('找不到这份本机原件。');
      if (!selected) {
        await txn.delete(
          'sync_media_selections',
          where: 'media_id = ?',
          whereArgs: [id],
        );
      } else if (item.state == null) {
        await txn.insert('sync_media_selections', {
          'media_id': id,
          'digest': item.digest,
          'state': SyncMediaState.pending.name,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      checkActive?.call();
    });
  }

  Future<void> uploadSelected({String? only}) async {
    final originals = await originalsOn(store.database);
    for (final item in originals) {
      config?.checkActive();
      if (item.state == null ||
          item.state == SyncMediaState.ready ||
          (only != null && only != item.id)) {
        continue;
      }
      final result = await upload(
        mediaId: item.id,
        original: File(item.path),
        expectedSha256: item.digest,
        selected: true,
      );
      if (result == null) return;
      await store.database.update(
        'sync_media_selections',
        {'state': result.state.name},
        where: 'media_id = ? AND digest = ?',
        whereArgs: [item.id, item.digest],
      );
    }
  }

  Future<SyncMediaStatus?> upload({
    required String mediaId,
    required File original,
    required String expectedSha256,
    bool selected = false,
    bool online = true,
  }) => _transfer(
    mediaId,
    expectedSha256,
    enabled: online && selected,
    transfer: (http, uri, digest) async {
      final staging = await Directory.systemTemp.createTemp('tianlai-upload-');
      try {
        // Send the very bytes that passed verification, even if the source
        // changes while the request is in progress.
        final snapshot = await original.copy(p.join(staging.path, 'original'));
        await _verify(snapshot, digest);
        final size = await snapshot.length();
        final request = await _request(http, 'POST', uri);
        request.headers.contentType = ContentType.binary;
        request.contentLength = size;
        await request.addStream(snapshot.openRead());
        final response = await _finish(request);
        if (await _alreadyUploaded(response)) {
          final existing = await _finish(await _request(http, 'GET', uri));
          await _checkDownload(existing);
          if ((await sha256.bind(existing.timeout(_idleTimeout)).single)
                  .toString() !=
              digest) {
            throw const SyncInputRejected('云端媒体摘要校验失败。');
          }
        } else if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException('媒体上传失败 HTTP ${response.statusCode}');
        }
        return size;
      } finally {
        await staging.delete(recursive: true);
      }
    },
  );

  Future<SyncMediaStatus?> download({
    required String mediaId,
    required File destination,
    required String expectedSha256,
    bool online = true,
  }) => _transfer(
    mediaId,
    expectedSha256,
    enabled: online,
    transfer: (http, uri, digest) async {
      final target = destination.absolute;
      if (await _destinationExists(target)) {
        await _verify(target, digest);
        return target.length();
      }
      await target.parent.create(recursive: true);
      final staging = await target.parent.createTemp('.tianlai-download-');
      try {
        final snapshot = File(p.join(staging.path, 'original'));
        final response = await _finish(await _request(http, 'GET', uri));
        await _checkDownload(response);
        final sink = snapshot.openWrite();
        try {
          await sink.addStream(response.timeout(_idleTimeout));
        } finally {
          await sink.close();
        }
        await _verify(snapshot, digest);
        final size = await snapshot.length();
        config!.checkActive();
        if (!_publishWithoutReplacing(snapshot, target)) {
          if (!await _destinationExists(target)) {
            throw const FileSystemException('无法原子保存媒体原件。');
          }
          await _verify(target, digest);
        }
        return size;
      } finally {
        await staging.delete(recursive: true);
      }
    },
  );

  Future<SyncMediaStatus?> _transfer(
    String mediaId,
    String expectedSha256, {
    required bool enabled,
    required Future<int> Function(HttpClient, Uri, String) transfer,
  }) async {
    final target = config;
    if (!enabled || target == null || !target.authenticated) return null;
    final digest = expectedSha256.trim().toLowerCase();
    if (!_safePathSegment(target.ownerId) ||
        !_safePathSegment(mediaId) ||
        mediaId.length + 'media-upload:'.length >
            maxOperationIdentifierLength ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      throw const SyncInputRejected('媒体标识或 SHA-256 摘要无效。');
    }
    if (!await hasCloudNetwork(target.projectUrl)) return null;
    final base = Uri.parse(target.projectUrl);
    final uri = base.replace(
      pathSegments: [
        ...base.pathSegments.where((part) => part.isNotEmpty),
        'storage',
        'v1',
        'object',
        'user-media',
        target.ownerId,
        mediaId,
      ],
    );
    await store.requireOwner(target.ownerId, projectUrl: target.projectUrl);
    final key = (store.database, mediaId);
    final previous = _activeTransfers[key];
    final finished = Completer<void>();
    _activeTransfers[key] = finished.future;
    try {
      if (previous != null) await previous;
      target.checkActive();
      return await _runTransfer(mediaId, digest, uri, transfer);
    } finally {
      finished.complete();
      if (identical(_activeTransfers[key], finished.future)) {
        _activeTransfers.remove(key);
      }
    }
  }

  Future<SyncMediaStatus> _runTransfer(
    String mediaId,
    String digest,
    Uri uri,
    Future<int> Function(HttpClient, Uri, String) transfer,
  ) async {
    final initial = await store.database.transaction((txn) async {
      final rows = await txn.query(
        'sync_media_states',
        where: 'media_id = ?',
        whereArgs: [mediaId],
      );
      final existing = rows.isEmpty
          ? null
          : SyncMediaStatus.fromRow(rows.single);
      return LocalSyncStore.setMediaStateOn(
        txn,
        mediaId: mediaId,
        operationId: existing?.operationId ?? 'media-upload:$mediaId',
        state: SyncMediaState.uploading,
        sha256: digest,
      );
    });
    final http = _client ?? HttpClient();
    try {
      final size = await transfer(http, uri, digest);
      return await store.setMediaState(
        mediaId: mediaId,
        operationId: initial.operationId,
        state: SyncMediaState.ready,
        bytes: size,
        sha256: digest,
      );
    } on SyncSessionEnded {
      await store.setMediaState(
        mediaId: mediaId,
        operationId: initial.operationId,
        state: SyncMediaState.pending,
        sha256: digest,
      );
      rethrow;
    } on IOException catch (error) {
      return _fail(initial, digest, error);
    } on TimeoutException catch (error) {
      return _fail(initial, digest, error);
    } on SyncInputRejected catch (error) {
      return _fail(initial, digest, error);
    } finally {
      if (_client == null) http.close(force: true);
    }
  }

  Future<SyncMediaStatus> _fail(
    SyncMediaStatus initial,
    String digest,
    Object error,
  ) => store.setMediaState(
    mediaId: initial.mediaId,
    operationId: initial.operationId,
    state: SyncMediaState.failed,
    sha256: digest,
    error: error is FileSystemException
        ? '媒体文件无法读取或保存。'
        : storeFailureText(error),
  );

  Future<HttpClientRequest> _request(
    HttpClient http,
    String method,
    Uri uri,
  ) async {
    config!.checkActive();
    final request = await http.openUrl(method, uri).timeout(_idleTimeout);
    config!.checkActive(request);
    request.followRedirects = false;
    request.headers
      ..set('apikey', config!.publishableKey)
      ..set(HttpHeaders.authorizationHeader, 'Bearer ${config!.accessToken}')
      ..set(HttpHeaders.acceptEncodingHeader, 'identity');
    return request;
  }

  static Future<HttpClientResponse> _finish(HttpClientRequest request) =>
      request.close().timeout(
        _idleTimeout,
        onTimeout: () {
          final error = TimeoutException('媒体请求超时。');
          request.abort(error);
          throw error;
        },
      );

  static Future<bool> _alreadyUploaded(HttpClientResponse response) async {
    if (response.statusCode == HttpStatus.badRequest) {
      final body = await response
          .timeout(_idleTimeout)
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      try {
        final error = jsonDecode(body);
        return error is Map &&
            [
              'Duplicate',
              'ResourceAlreadyExists',
            ].contains(error['error'] ?? error['code']);
      } on FormatException {
        return false;
      }
    }
    await response.timeout(_idleTimeout).drain<void>();
    return response.statusCode == HttpStatus.conflict;
  }

  static Future<void> _checkDownload(HttpClientResponse response) async {
    if (response.statusCode == HttpStatus.ok) return;
    await response.timeout(_idleTimeout).drain<void>();
    throw HttpException('媒体下载失败 HTTP ${response.statusCode}');
  }

  static Future<void> _verify(File file, String digest) async {
    if ((await sha256.bind(file.openRead()).single).toString() != digest) {
      throw const SyncInputRejected('媒体 SHA-256 摘要校验失败。');
    }
  }

  static bool _safePathSegment(String value) =>
      value.isNotEmpty &&
      value != '.' &&
      value != '..' &&
      !RegExp(r'[/\\\x00-\x1f]').hasMatch(value);

  static Future<bool> _destinationExists(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return false;
    if (type != FileSystemEntityType.file) {
      throw const FileSystemException('媒体目标不是普通文件。');
    }
    return true;
  }
}

// Dart's File.rename can replace an existing destination. A hard link from
// the verified sibling file publishes the complete file atomically and fails
// if anybody has already written the destination. Removing staging only
// unlinks this transfer's temporary name.
bool _publishWithoutReplacing(File source, File destination) {
  final windows = Platform.isWindows;
  final libc = windows
      ? ffi.DynamicLibrary.open('msvcrt.dll')
      : Platform.isAndroid
      ? ffi.DynamicLibrary.open('libc.so')
      : ffi.DynamicLibrary.process();
  final malloc = libc
      .lookupFunction<
        ffi.Pointer<ffi.Void> Function(ffi.IntPtr),
        ffi.Pointer<ffi.Void> Function(int)
      >('malloc');
  final free = libc
      .lookupFunction<
        ffi.Void Function(ffi.Pointer<ffi.Void>),
        void Function(ffi.Pointer<ffi.Void>)
      >('free');

  ffi.Pointer<ffi.Void> nativePath(String path) {
    final units = windows ? path.codeUnits : utf8.encode(path);
    final pointer = malloc((units.length + 1) * (windows ? 2 : 1));
    if (pointer == ffi.nullptr) throw const FileSystemException('媒体路径内存分配失败。');
    final buffer = windows
        ? pointer.cast<ffi.Uint16>().asTypedList(units.length + 1)
        : pointer.cast<ffi.Uint8>().asTypedList(units.length + 1);
    buffer.setAll(0, units);
    buffer[units.length] = 0;
    return pointer;
  }

  final from = nativePath(source.path);
  try {
    final to = nativePath(destination.path);
    try {
      if (windows) {
        final createLink = ffi.DynamicLibrary.open('kernel32.dll')
            .lookupFunction<
              ffi.Int32 Function(
                ffi.Pointer<ffi.Void>,
                ffi.Pointer<ffi.Void>,
                ffi.Pointer<ffi.Void>,
              ),
              int Function(
                ffi.Pointer<ffi.Void>,
                ffi.Pointer<ffi.Void>,
                ffi.Pointer<ffi.Void>,
              )
            >('CreateHardLinkW');
        return createLink(to, from, ffi.nullptr) != 0;
      }
      final link = libc
          .lookupFunction<
            ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>),
            int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>)
          >('link');
      return link(from, to) == 0;
    } finally {
      free(to);
    }
  } finally {
    free(from);
  }
}
