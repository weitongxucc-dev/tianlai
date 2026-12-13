import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record_repository.dart';
import 'support/everyday_walk.dart';

void main() {
  sqfliteFfiInit();
  everydayWalk(
    device: false,
    sandbox: () async => Directory.systemTemp.createTempSync('v4-host-walk-'),
    evidence: () async =>
        Directory('.dart_tool/v4-host-walk')..createSync(recursive: true),
    openDatabase: (_) => RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    ),
  );
}
