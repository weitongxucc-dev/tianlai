import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/export/backup_device.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android ACTION_CREATE_DOCUMENT 保存位置边界', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('系统保存位置验收'))),
    );
    final support = await getApplicationSupportDirectory();
    final source = File(path.join(support.path, 'save-boundary.png'))
      ..writeAsBytesSync(<int>[137, 80, 78, 71, 13, 10, 26, 10]);
    debugPrint('SAVE_BOUNDARY_WINDOW_OPEN');
    final saved = await BackupDevice.saveFile(
      source.path,
      '天籁系统保存验收.png',
      'image/png',
    ).timeout(const Duration(seconds: 120));
    expect(saved, isTrue);
    debugPrint('SAVE_BOUNDARY_CONFIRMED: callback=true name=天籁系统保存验收.png');
  });
}
