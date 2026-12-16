import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  final unsafeFailures = <(Object, String)>[
    (
      const FileSystemException('EACCES', r'C:\synthetic\private-entry.db'),
      'private-entry.db',
    ),
    (PlatformException(code: 'EXAMPLE_403', message: '拒绝读取'), 'EXAMPLE_403'),
    (
      const FormatException('读取异常', '{"internal_field":"example"}', 0),
      'internal_field',
    ),
    ('读取失败，服务错误码 503。', '503'),
    ('读取失败：/data/example/local.db', 'local.db'),
    (const RecordConflict('内容不一致，内部字段：source_id。'), 'source_id'),
  ];

  for (final (error, hiddenDetail) in unsafeFailures) {
    testWidgets('短提示隐藏 $hiddenDetail 并说明下一步', (tester) async {
      await _openFailureSnackBar(tester, error);
      expect(find.text('这次没能完成。请稍后再试。'), findsOneWidget);
      expect(find.textContaining(hiddenDetail), findsNothing);
    });

    testWidgets('读取失败隐藏 $hiddenDetail，重新读取后恢复', (tester) async {
      var attempts = 0;
      Future<String> load() async {
        if (++attempts == 1) throw error;
        return '已重新读到内容';
      }

      Future<String>? content;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => FutureBuilder<String>(
                future: content ??= load(),
                builder: (context, snapshot) => snapshot.hasError
                    ? LoadFailure(
                        error: snapshot.error!,
                        onRetry: () => setState(() {
                          content = load();
                        }),
                      )
                    : Text(snapshot.data ?? '正在读取'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('暂时无法读取'), findsOneWidget);
      expect(find.text('请点「重新读取」再试一次。'), findsOneWidget);
      expect(find.textContaining(hiddenDetail), findsNothing);
      await tester.tap(find.text('重新读取'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('已重新读到内容'), findsOneWidget);
      expect(find.byType(LoadFailure), findsNothing);
    });
  }

  testWidgets('保留备份副本的恢复提示', (tester) async {
    const guidance = '有原件找不到了。请找回缺少的照片、录音或视频，再保存副本。';
    await _openFailureSnackBar(tester, guidance);
    expect(find.text(guidance), findsOneWidget);
  });

  testWidgets('保留有业务含义的输入范围提示', (tester) async {
    const guidance = '收缩压需要在 60–250 mmHg 之间的整数。';
    await _openFailureSnackBar(tester, const RecordConflict(guidance));
    expect(find.text(guidance), findsOneWidget);
  });

  testWidgets('等待过久时给出具体提示并隐藏诊断内容', (tester) async {
    await _openFailureSnackBar(tester, TimeoutException('request_context'));
    expect(find.text('等候时间太长。请稍后再试。'), findsOneWidget);
    expect(find.textContaining('request_context'), findsNothing);
  });
}

Future<void> _openFailureSnackBar(WidgetTester tester, Object error) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFailure(context, error),
            child: const Text('保存'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('保存'));
  await tester.pumpAndSettle();
  expect(find.byType(SnackBar), findsOneWidget);
}
