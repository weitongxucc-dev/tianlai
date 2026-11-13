import 'package:flutter/services.dart';

class BackupDevice {
  const BackupDevice._();

  static const _channel = MethodChannel('app.yanzhen.tianlai/backup');

  static Future<String?> pickImport() =>
      _channel.invokeMethod<String>('pickImport');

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
