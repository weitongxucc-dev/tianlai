import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test/support/task_delivery_walk.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('隔离包离线查找、任务中断续办与手札回链', (tester) async {
    final root = await getApplicationSupportDirectory();
    expect(path.basename(root.parent.path), 'app.yanzhen.tianlai.uitest');
    debugPrint('TL48 start isolated delivery');
    await taskDeliveryWalk(
      tester,
      factory: databaseFactory,
      root: root,
      checkEncoder: true,
    );
    debugPrint('TL48 delivery complete');
  });
}
