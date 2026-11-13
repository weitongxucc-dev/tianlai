import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tianlai/ai/ai_config_device.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android AI config is encrypted-backed and can be cleared', (
    tester,
  ) async {
    await AiConfigDevice.clear();
    var config = await AiConfigDevice.read();
    expect(config.minimaxApiKey, isNull);
    expect(config.deepseekApiKey, isNull);

    await AiConfigDevice.save(
      minimaxApiKey: 'isolated-test-minimax-key',
      deepseekApiKey: 'isolated-test-deepseek-key',
    );
    config = await AiConfigDevice.read();
    expect(config.minimaxApiKey, 'isolated-test-minimax-key');
    expect(config.deepseekApiKey, 'isolated-test-deepseek-key');

    await AiConfigDevice.clear();
    config = await AiConfigDevice.read();
    expect(config.minimaxApiKey, isNull);
    expect(config.deepseekApiKey, isNull);
  });
}
