import 'package:flutter/services.dart';

class BackupDevice {
  const BackupDevice._();

  static const _channel = MethodChannel('app.yanzhen.tianlai/backup');

  /// Android hands over a private copy, never the selected document itself.
  static Future<void> withPickedImport(
    Future<void> Function(String) use,
  ) async {
    final path = await _channel.invokeMethod<String>('pickImport');
    if (path == null) return;
    try {
      await use(path);
    } finally {
      await _channel.invokeMethod<void>('releaseImport', {'path': path});
    }
  }

  static Future<bool> saveExport(String path, String name) async =>
      await saveFile(path, name, 'application/zip');

  static Future<bool> saveFile(String path, String name, String mime) async =>
      await _channel.invokeMethod<bool>('saveFile', {
        'path': path,
        'name': name,
        'mime': mime,
      }) ??
      false;
}
