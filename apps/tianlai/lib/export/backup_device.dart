import 'package:flutter/services.dart';

class BackupDevice {
  const BackupDevice._();

  static const _channel = MethodChannel('app.yanzhen.tianlai/backup');

  static Future<String?> pickImport() =>
      _channel.invokeMethod<String>('pickImport');

  static Future<bool> saveExport(String path, String name) async =>
      await _channel.invokeMethod<bool>('saveExport', {
        'path': path,
        'name': name,
      }) ??
      false;
}
