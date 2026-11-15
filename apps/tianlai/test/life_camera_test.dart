import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/life/diet_photo_picker.dart';

const _channel = MethodChannel('app.yanzhen.tianlai/attachments');

Map<String, Object?> photoMap(String id) => {
  'id': id,
  'kind': 'image',
  'mime': 'image/jpeg',
  'bytes': 3,
  'sha256': 'abc123',
  'displayName': 'photo.jpg',
  'path': '/app/media-originals/$id.jpg',
  'width': 10,
  'height': 10,
  'durationMs': 0,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];

  void install({Object? Function(String method)? respond}) {
    calls.clear();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      final result = respond?.call(call.method);
      if (result is PlatformException) throw result;
      return result;
    });
  }

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('拍照成功：直接用相机回来的照片，不再打开相册', () async {
    install(
      respond: (method) => method == 'capture' ? photoMap('cam-1') : null,
    );
    final pick = await pickDietPhoto();
    expect(pick.photo!.id, 'cam-1');
    expect(pick.note, isNull);
    expect(pick.error, isNull);
    expect(calls, ['capture']);
  });

  test('没有相机权限：自动降级到选图，并说明可以去设置里允许', () async {
    install(
      respond: (method) => method == 'capture'
          ? PlatformException(code: 'permission', message: 'Permission denied')
          : photoMap('picked-1'),
    );
    final pick = await pickDietPhoto();
    expect(pick.photo!.id, 'picked-1');
    expect(pick.note, contains('没有相机权限'));
    expect(pick.note, contains('系统设置'));
    expect(pick.error, isNull);
    expect(calls, ['capture', 'pick']);
  });

  test('设备没有相机应用：同样退回选图', () async {
    install(
      respond: (method) => method == 'capture'
          ? PlatformException(code: 'no_camera', message: '没有相机')
          : photoMap('picked-2'),
    );
    final pick = await pickDietPhoto();
    expect(pick.photo!.id, 'picked-2');
    expect(pick.note, contains('没有可用的相机'));
    expect(calls, ['capture', 'pick']);
  });

  test('相机和选图都不成：给出可操作说明，不暴露技术错误', () async {
    install(
      respond: (method) => method == 'capture'
          ? PlatformException(code: 'permission', message: 'denied')
          : PlatformException(code: 'permission', message: 'denied'),
    );
    final pick = await pickDietPhoto();
    expect(pick.photo, isNull);
    expect(pick.note, contains('没有相机权限'));
    expect(pick.error, contains('系统设置'));
    expect(pick.error, isNot(contains('PlatformException')));
  });

  test('保存照片失败：不降级，提示可以重试', () async {
    install(
      respond: (method) =>
          PlatformException(code: 'copy_failed', message: 'disk'),
    );
    final pick = await pickDietPhoto();
    expect(pick.photo, isNull);
    expect(pick.error, contains('重试'));
    expect(calls, ['capture']);
  });

  test('用户取消拍照：什么都不发生', () async {
    install(respond: (method) => null);
    final pick = await pickDietPhoto();
    expect(pick.photo, isNull);
    expect(pick.note, isNull);
    expect(pick.error, isNull);
  });

  test('没有原生通道时只用选图', () async {
    messenger.setMockMethodCallHandler(_channel, null);
    final pick = await pickDietPhoto();
    // 测试环境下没有原生实现：两条路径都缺通道，最终只给一句说明。
    expect(pick.photo, isNull);
    expect(pick.note, contains('相机'));
    expect(pick.error, isNotNull);
  });
}
