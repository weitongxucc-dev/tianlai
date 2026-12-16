import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  for (final space in TianlaiVisualSpace.values) {
    testWidgets('$space 透明标题栏沿用页面的状态栏对比度', (tester) async {
      tester.view.padding = FakeViewPadding(top: 72);
      addTearDown(tester.view.resetPadding);
      await tester.pumpWidget(
        MaterialApp(
          home: TianlaiSpaceScaffold(
            space: space,
            appBar: AppBar(title: const Text('陪伴')),
            body: const SizedBox.expand(),
          ),
        ),
      );
      final layer = tester.binding.renderViews.first.debugLayer!;
      final style = layer.find<SystemUiOverlayStyle>(const Offset(120, 10));
      expect(style?.statusBarColor, Colors.transparent);
      expect(
        style?.statusBarIconBrightness,
        space == TianlaiVisualSpace.deepsea
            ? Brightness.light
            : Brightness.dark,
      );
    });
  }
}
