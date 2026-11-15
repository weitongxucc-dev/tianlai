import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  test('light and dark themes expose the same semantic token surface', () {
    final light = buildTheme();
    final dark = buildTheme(brightness: Brightness.dark);
    final lightTokens = light.extension<TianlaiThemeTokens>();
    final darkTokens = dark.extension<TianlaiThemeTokens>();

    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(lightTokens, isNotNull);
    expect(darkTokens, isNotNull);
    expect(lightTokens!.surface, appSurface);
    expect(darkTokens!.surface, isNot(equals(appSurface)));
    expect(lightTokens.signal, blue);
    expect(darkTokens.signal, isNot(equals(blue)));
  });

  testWidgets('motion duration respects Android reduce animations', (
    tester,
  ) async {
    late Duration standard;
    late Duration reduced;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) {
            standard = tianlaiMotionDuration(context);
            return MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Builder(
                builder: (context) {
                  reduced = tianlaiMotionDuration(context);
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );

    expect(standard, TianlaiMotion.standard);
    expect(reduced, Duration.zero);
  });

  test('interactive theme controls keep the platform touch target', () {
    final theme = buildTheme();
    final button = theme.filledButtonTheme.style;
    final iconButton = theme.iconButtonTheme.style;

    expect(button?.minimumSize?.resolve({}), const Size(48, 48));
    expect(iconButton?.minimumSize?.resolve({}), const Size(48, 48));
  });
}
