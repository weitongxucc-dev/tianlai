import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../sync/archive_identity.dart';
import '../sync/local_sync.dart';
import '../sync/supabase_auth.dart';

/// A legacy installation can contain absolute paths to irreplaceable originals.
/// Keep that database in place. New identities get independent directories.
/// No global "last user" preference can silently redirect the offline bootstrap.
class ArchiveStorage {
  const ArchiveStorage(this.root);
  final Directory root;

  String get localPath => p.join(root.path, 'records.sqlite');

  Future<String> forLogin(VerifiedLogin login, DatabaseFactory factory) async {
    if (login.needsRefresh(DateTime.now())) {
      throw const SyncInputRejected('本次登录已过期，请重新登录。');
    }
    final name = archiveDirectoryName(login.projectId!, login.ownerId);
    final parent = Directory(p.join(root.path, 'accounts'));
    final directory = Directory(p.join(parent.path, name));
    final path = p.join(directory.path, 'records.sqlite');
    // Refuse link aliases to another account or to the local-only database.
    for (final entry in [localPath, parent.path, directory.path, path]) {
      if (await FileSystemEntity.isLink(entry)) {
        throw const SyncInputRejected('资料库路径异常，已停止打开。');
      }
    }
    if (await File(localPath).exists()) {
      final local = await factory.openDatabase(
        localPath,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        final hasSettings = await local.rawQuery(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_settings'",
        );
        if (hasSettings.isEmpty) {
          throw const SyncInputRejected('请先在本机打开旧资料并核对归属。');
        }
        final binding = await LocalSyncStore.readBinding(local);
        if (binding.owner == null || binding.project == null) {
          throw const SyncInputRejected('请先核对本机资料的归属。');
        }
        if (binding.owner == login.ownerId &&
            binding.project == login.projectId) {
          if (await File(path).exists()) {
            throw const SyncInputRejected('发现两份同账号资料，已停止打开，请先核对。');
          }
          return localPath;
        }
      } finally {
        await local.close();
      }
    }
    await directory.create(recursive: true);
    return path;
  }
}
