import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/agent/phone_sources_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('核对系统日历编辑器和无效时间拒绝，不创建日程', (tester) async {
    expect(
      p.basename((await getApplicationSupportDirectory()).parent.path),
      'app.yanzhen.tianlai.uitest',
    );
    expect(await phoneChannel.invokeMethod<bool>('calendarAvailable'), isTrue);
    await expectLater(
      phoneChannel.invokeMethod<void>('calendarDraft', {
        'title': '样例',
        'start': 0,
      }),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'invalid'),
      ),
    );
  });
  testWidgets('隔离包未授权，拒绝读取。原生过滤只使用合成文字', (tester) async {
    final dir = await getApplicationSupportDirectory();
    expect(p.basename(dir.parent.path), 'app.yanzhen.tianlai.uitest');
    final status = await phoneChannel.invokeMapMethod<String, bool>('status');
    for (final method in ['sms', 'notices']) {
      expect(status?[method], false);
      await expectLater(
        phoneChannel.invokeMethod<Object?>(method, '测试'),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'denied'),
        ),
      );
    }
    for (final line in [
      '测试 验 证 码 abc',
      '测试 OTP abc',
      '测试 １２３４',
      '测试 12-34 56',
      '无关的消息',
    ]) {
      expect(
        await phoneChannel.invokeMethod<Object?>('testPreview', line),
        isNull,
      );
    }
    expect(await phoneChannel.invokeMethod<Object?>('testPreview', '测试 明天开会'), {
      'text': '测试 明天开会',
      'time': 0,
    });
  });

  testWidgets('本机中文朗读结束或明确报告音色不可用', (tester) async {
    const speech = MethodChannel('app.yanzhen.tianlai/local_speech');
    try {
      await speech
          .invokeMethod<void>('readToEnd', '你好')
          .timeout(const Duration(seconds: 20));
      debugPrint('Offline speech completed');
    } on PlatformException catch (error) {
      expect(error.code, 'unavailable');
      debugPrint('Offline speech unavailable');
    } finally {
      await speech.invokeMethod<void>('stopReading');
    }
  });
}
