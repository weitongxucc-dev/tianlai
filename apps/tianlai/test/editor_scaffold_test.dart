import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/ui/editor_scaffold.dart';

void main() {
  for (final changed in [false, true]) {
    testWidgets('保存中不能退回或重复保存，失败后按修改状态退出 changed=$changed', (tester) async {
      final saving = ValueNotifier(true);
      addTearDown(saving.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ValueListenableBuilder<bool>(
                      valueListenable: saving,
                      builder: (_, pending, _) => TianlaiEditorScaffold(
                        title: '编辑',
                        saving: pending,
                        changed: changed,
                        onSave: () => fail('不能重复保存'),
                        errorText: pending ? null : '保存失败',
                        body: const Text('保留内容'),
                      ),
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('保留内容'), findsOneWidget);
      saving.value = false;
      await tester.pumpAndSettle();
      expect(find.text('保存失败'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      if (changed) {
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('保留内容'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃修改'));
        await tester.pumpAndSettle();
      }
      expect(find.text('打开').hitTestable(), findsOneWidget);
      expect(find.text('保存失败'), findsNothing);
    });
  }
}
