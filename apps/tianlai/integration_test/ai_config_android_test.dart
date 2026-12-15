import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tianlai/ai/ai_config_device.dart';
import 'package:tianlai/sync/archive_identity.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android AI config uses separate Keystore slots and survives reopening',
    (tester) async {
      final project = syncProjectId('https://fixture.test');
      final first = archiveDirectoryName(project, 'first');
      final second = archiveDirectoryName(project, 'second');
      final local = AiConfigDevice(archiveScope: null);
      final a = AiConfigDevice(archiveScope: first);
      final b = AiConfigDevice(archiveScope: second);
      for (final device in [local, a, b]) {
        await device.clear();
        addTearDown(device.clear);
        final config = await device.read();
        expect(config.minimaxApiKey, isNull);
        expect(config.deepseekApiKey, isNull);
      }
      await local.save(
        minimaxApiKey: 'local-test-minimax-key',
        deepseekApiKey: 'local-test-deepseek-key',
      );
      await a.save(
        minimaxApiKey: 'first-test-key',
        minimaxCloneApiKey: 'first-test-clone',
        deepseekBaseUrl: 'https://first.test',
        deepseekPolishModel: 'first-model',
        minimaxTtsModel: 'first-voice',
      );
      expect((await b.read()).minimaxApiKey, isNull);
      await b.save(deepseekApiKey: 'second-test-key');
      final reopened = await AiConfigDevice(archiveScope: first).read();
      expect(reopened.minimaxApiKey, 'first-test-key');
      expect(reopened.deepseekApiKey, isNull);
      expect(reopened.minimaxCloneApiKey, 'first-test-clone');
      expect(reopened.deepseekPolishModel, 'first-model');
      expect(reopened.minimaxTtsModel, 'first-voice');
      expect(reopened.deepseekBaseUrl, 'https://first.test');
      const bridge = MethodChannel('app.yanzhen.tianlai/ai_config');
      for (final scope in [null, '', '../local']) {
        await expectLater(
          bridge.invokeMethod<void>('clearAccount', {'scope': scope}),
          throwsA(isA<PlatformException>()),
        );
      }
      await a.clear();
      expect((await a.read()).minimaxApiKey, isNull);
      expect((await b.read()).deepseekApiKey, 'second-test-key');
      expect((await local.read()).deepseekApiKey, 'local-test-deepseek-key');
      expect((await local.read()).minimaxApiKey, 'local-test-minimax-key');
      await local.clear();
      expect((await local.read()).minimaxApiKey, isNull);
      expect((await local.read()).deepseekApiKey, isNull);
      expect((await b.read()).deepseekApiKey, 'second-test-key');
    },
  );
}
