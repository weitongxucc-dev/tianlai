import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/ui/mosaic_memory_hero.dart';

void main() {
  testWidgets('shows the mosaic memory hero with accessible meaning', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SizedBox(
            height: 250,
            child: MosaicMemoryHero(
              title: '小桐的成长',
              subtitle: '2020 年 · 3 张',
              progress: .25,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.bySemanticsLabel(RegExp('小桐的成长')), findsOneWidget);
    expect(find.text('小桐的成长'), findsOneWidget);
    semantics.dispose();
  });
}
