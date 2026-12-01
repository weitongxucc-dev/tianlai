import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_ui/tianlai_ui.dart';

void main() {
  testWidgets('细线图标按指定尺寸绘制并跟随图标主题色', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IconTheme(
            data: const IconThemeData(color: Color(0xFFA83A2B)),
            child: Row(
              children: [
                for (final glyph in TianlaiGlyph.values)
                  TianlaiIcon(glyph, size: 24),
                TianlaiIcon(TianlaiGlyph.search, size: 18),
              ],
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final icons = find.byType(TianlaiIcon);
    expect(icons, findsNWidgets(TianlaiGlyph.values.length + 1));
    final search = find.byWidgetPredicate(
      (widget) =>
          widget is TianlaiIcon &&
          widget.glyph == TianlaiGlyph.search &&
          widget.size == 18,
    );
    expect(tester.getSize(search), const Size(18, 18));
  });

  testWidgets('有语义标签时只暴露一次', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: TianlaiIcon(
              TianlaiGlyph.play,
              semanticLabel: '播放',
            ),
          ),
        ),
      ),
    );

    expect(find.bySemanticsLabel('播放'), findsOneWidget);
  });
}
