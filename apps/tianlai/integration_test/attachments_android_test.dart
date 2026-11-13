import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

const syntheticPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android attachment original survives save, reopen and detail render', (
    tester,
  ) async {
    final directory = await getApplicationSupportDirectory();
    final databasePath = path.join(
      directory.path,
      'attachment-acceptance-${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    var repository = await RecordRepository.open(databasePath);
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final imageFile = File(path.join(originals.path, 'synthetic.png'))
      ..writeAsBytesSync(base64Decode(syntheticPng), flush: true);
    final image = await repository.attachments.registerCopied(
      id: 'android-image',
      filePath: imageFile.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '合成图片.png',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    final link = await repository.attachments.addLink('https://example.test/android');
    final draft = RecordDraft(
      id: 'android-attachment-operation',
      scope: 'android-attachment',
      kind: DraftKind.create,
      entryId: 'android-attachment-entry',
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime.now(),
      body: 'Android 原件闭环',
      attachmentIds: [image.id, link.id],
    );
    await repository.save(draft);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RecordDetail(
          repository: repository,
          entryId: 'android-attachment-entry',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('附件'), findsOneWidget);
    expect(find.text('合成图片.png'), findsOneWidget);
    expect(find.text('https://example.test/android'), findsOneWidget);
    await binding.convertFlutterSurfaceToImage();
    await tester.pumpAndSettle();
    await binding.takeScreenshot('android-attachments-detail');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await repository.close();
    repository = await RecordRepository.open(databasePath);
    final restored = await repository.attachments.forEntry(
      'android-attachment-entry',
    );
    expect(restored.map((item) => item.id), [image.id, link.id]);
    expect(await File(restored.first.path).exists(), isTrue);
    await repository.close();
    await File(databasePath).delete();
    await Directory(path.dirname(imageFile.path)).delete(recursive: true);
  });
}
