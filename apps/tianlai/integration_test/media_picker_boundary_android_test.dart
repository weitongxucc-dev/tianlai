import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tianlai/media/attachment_device.dart';
import 'package:tianlai/media/attachment_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android 小米 8 照片与视频系统选择器边界', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('系统媒体选择器验收'))),
    );
    await tester.pump(const Duration(seconds: 1));
    debugPrint('MEDIA_PICKER_IMAGE_WINDOW_OPEN');
    MediaAttachment? image;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        image = await AttachmentDevice.pick(AttachmentKind.image).timeout(
          const Duration(seconds: 90),
        );
        break;
      } on MissingPluginException {
        if (attempt == 2) rethrow;
        await tester.pump(const Duration(seconds: 1));
      }
    }
    expect(image, isNotNull);
    expect(image!.kind, AttachmentKind.image);
    expect(image.bytes, greaterThan(0));
    debugPrint(
      'MEDIA_PICKER_IMAGE_CONFIRMED: name=${image.displayName} '
      'mime=${image.mime} bytes=${image.bytes}',
    );

    debugPrint('MEDIA_PICKER_VIDEO_WINDOW_OPEN');
    final video = await AttachmentDevice.pick(AttachmentKind.video).timeout(
      const Duration(seconds: 90),
    );
    expect(video, isNull);
    debugPrint('MEDIA_PICKER_VIDEO_CANCEL_CONFIRMED');
  });
}
