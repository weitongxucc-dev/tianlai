import 'dart:io';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/records/record_repository.dart';
import '../test/support/everyday_walk.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  everydayWalk(
    device: true,
    sandbox: () async =>
        (await getTemporaryDirectory()).createTemp('v4-device-walk-'),
    evidence: () async => Directory(
      '${(await getTemporaryDirectory()).path}/v4-walk',
    ).create(recursive: true),
    openDatabase: RecordRepository.open,
  );
}
