import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/ai/ai_config_device.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/sync/archive_identity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.yanzhen.tianlai/ai_config');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  final scope = archiveDirectoryName(
    syncProjectId('https://example.test'),
    'A',
  );

  test('分区库不继承安装包的密钥、服务地址或模型，原库清除后也不能恢复', () async {
    var allowDefaults = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'clear') {
        allowDefaults = false;
        return null;
      }
      return {'useBuildDefaults': allowDefaults};
    });
    final account = await AiConfigDevice(archiveScope: scope).read();
    expect(account.minimaxConfigured, isFalse);
    expect(account.deepseekConfigured, isFalse);
    expect(account.deepseekBaseUrl, defaultDeepseekBaseUrl);
    expect(account.minimaxPolishModel, defaultMinimaxPolishModel);
    final local = AiConfigDevice(archiveScope: null);
    const supplied = String.fromEnvironment('DEEPSEEK_API_KEY');
    expect((await local.read()).deepseekConfigured, supplied.trim().isNotEmpty);
    final snapshot = await local.read();
    expect(snapshot.isCurrent!(), isTrue);
    await local.clear();
    expect(snapshot.isCurrent!(), isFalse);
    final reopened = await AiConfigDevice(archiveScope: null).read();
    expect(reopened.deepseekConfigured, isFalse);
    expect(reopened.minimaxConfigured, isFalse);
    expect(reopened.deepseekBaseUrl, defaultDeepseekBaseUrl);
  });

  test('旧库关闭后延迟返回的结果失效，不能再写入或清除', () async {
    final response = Completer<Map<String, String>>();
    final started = Completer<void>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      started.complete();
      return response.future;
    });
    final device = AiConfigDevice(archiveScope: scope);
    final read = device.read();
    await started.future;
    device.close();
    response.complete({'minimaxApiKey': 'fixture-only'});
    await expectLater(read, throwsA(isA<AiConfigUnavailable>()));
    await expectLater(device.clear(), throwsA(isA<AiConfigUnavailable>()));
    await expectLater(
      device.save(minimaxApiKey: 'invalid'),
      throwsA(isA<AiConfigUnavailable>()),
    );
    expect(calls, ['readAccount']);
  });

  test('安全存储失败不回退本机，也不回显原生错误详情', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      throw PlatformException(code: 'unavailable', message: 'private-fixture');
    });
    final device = AiConfigDevice(archiveScope: scope);
    final safe = throwsA(
      isA<AiConfigUnavailable>().having(
        (e) => e.toString(),
        'message',
        isNot(contains('private-fixture')),
      ),
    );
    await expectLater(device.read(), safe);
    await expectLater(device.clear(), safe);
    await expectLater(device.save(deepseekApiKey: 'fixture-only'), safe);
    expect(calls, ['readAccount', 'clearAccount', 'saveAccount']);
  });

  test('清除时正在读取的旧配置不能恢复旧密钥', () async {
    final response = Completer<Map<String, String>>();
    final started = Completer<void>();
    var cleared = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'clear') {
        cleared = true;
        return null;
      }
      if (cleared) return <String, String>{};
      started.complete();
      return response.future;
    });
    final device = AiConfigDevice(archiveScope: null);
    final pending = device.read();
    await started.future;
    await device.clear();
    response.complete({'deepseekApiKey': 'fixture-only'});
    await expectLater(pending, throwsA(isA<AiConfigUnavailable>()));
    expect((await device.read()).deepseekConfigured, isFalse);
  });
}
