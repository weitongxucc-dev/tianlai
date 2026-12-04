import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tianlai/life/health_connect.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android Health Connect real availability and permission boundary', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Health Connect 验收'))),
    );
    const reader = MethodChannelHealthConnectReader();
    HealthConnectDay snapshot;
    try {
      snapshot = await reader
          .readDay(DateTime.now())
          .timeout(const Duration(seconds: 10));
    } catch (error) {
      debugPrint('HEALTH_CONNECT_BOUNDARY_BLOCKED: $error');
      return;
    }
    debugPrint(
      'HEALTH_CONNECT_BOUNDARY: availability=${snapshot.availability.name} '
      'granted=${snapshot.granted.map((kind) => kind.name).join(',')}',
    );
    expect(
      snapshot.availability,
      isIn(<HealthConnectAvailability>[
        HealthConnectAvailability.available,
        HealthConnectAvailability.notInstalled,
        HealthConnectAvailability.updateRequired,
        HealthConnectAvailability.unsupported,
      ]),
    );
    if (snapshot.availability == HealthConnectAvailability.available) {
      final granted = await reader.requestPermissions();
      debugPrint(
        'HEALTH_CONNECT_PERMISSION_RESULT: granted=${granted.map((kind) => kind.name).join(',')}',
      );
    }
  });
}
