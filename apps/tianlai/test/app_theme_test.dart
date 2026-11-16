import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/ui/app_theme.dart';

/// WCAG 对比度。
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('暗色是默认主题，浅色路径仍可构造', () {
    final theme = buildTheme();
    final light = buildTheme(brightness: Brightness.light);
    final tokens = theme.extension<TianlaiThemeTokens>();
    final lightTokens = light.extension<TianlaiThemeTokens>();

    expect(theme.brightness, Brightness.dark);
    expect(light.brightness, Brightness.light);
    expect(tokens, isNotNull);
    expect(lightTokens, isNotNull);
    expect(tokens!.surface, isNot(equals(lightTokens!.surface)));
  });

  test('暗色正文不用纯白，正文与辅助文字满足对比度', () {
    final tokens = tokensFor(Brightness.dark);

    expect(tokens.ink, isNot(equals(Colors.white)));
    // 正文目标 AAA；辅助说明与暗底红字至少 AA。
    expect(_contrast(tokens.ink, tokens.surface), greaterThanOrEqualTo(7));
    expect(_contrast(tokens.muted, tokens.surface), greaterThanOrEqualTo(4.5));
    expect(
      _contrast(tokens.accentText, tokens.surface),
      greaterThanOrEqualTo(4.5),
    );
    // 红色填充上的前景。
    expect(
      _contrast(tokens.onAccent, tokens.accent),
      greaterThanOrEqualTo(4.5),
    );
    // 长文阅读：正文字号不变，行高更松。
    final body = buildTheme().textTheme.bodyLarge;
    expect(body?.height, greaterThanOrEqualTo(1.65));
  });

  test('暗色三级表面靠亮度分层，播放器比页面底更深', () {
    final tokens = tokensFor(Brightness.dark);

    expect(
      tokens.surfaceSunken.computeLuminance(),
      lessThan(tokens.surface.computeLuminance()),
    );
    expect(
      tokens.surface.computeLuminance(),
      lessThan(tokens.surfaceRaised.computeLuminance()),
    );
    expect(
      tokens.player.computeLuminance(),
      lessThan(tokens.surface.computeLuminance()),
    );
  });

  test('红色是唯一强调色，信号蓝只留在系统状态', () {
    final theme = buildTheme();
    final tokens = theme.extension<TianlaiThemeTokens>()!;
    final scheme = theme.colorScheme;

    expect(scheme.primary, tokens.accent);
    expect(scheme.onPrimary, tokens.onAccent);
    expect(scheme.primaryContainer, tokens.accentSoft);
    expect(
      theme.filledButtonTheme.style?.backgroundColor?.resolve({}),
      tokens.accent,
    );
    expect(theme.floatingActionButtonTheme.backgroundColor, tokens.accent);
    // 导航不再用选中色块，只靠字重与亮度区分选中项。
    expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
    expect(
      theme.navigationBarTheme.iconTheme?.resolve({
        WidgetState.selected,
      })?.color,
      tokens.ink,
    );
    expect(theme.chipTheme.selectedColor, tokens.accentSoft);
    expect(
      theme.textButtonTheme.style?.foregroundColor?.resolve({}),
      tokens.accentText,
    );
    expect(
      theme.inputDecorationTheme.focusedBorder?.borderSide.color,
      tokens.accent,
    );
    // 蓝色退役：不再是 primary，也不占选中底。
    expect(tokens.signal, isNot(tokens.accent));
    expect(scheme.primary, isNot(tokens.signal));
    expect(scheme.primaryContainer, isNot(tokens.signalSoft));
  });

  test('输入、对话框与浮动提示都使用暗色表面 token', () {
    final theme = buildTheme();
    final tokens = theme.extension<TianlaiThemeTokens>()!;

    expect(theme.scaffoldBackgroundColor, tokens.surface);
    expect(theme.inputDecorationTheme.fillColor, tokens.surfaceRaised);
    expect(theme.dialogTheme.backgroundColor, tokens.surfaceRaised);
    expect(theme.bottomSheetTheme.backgroundColor, tokens.surfaceRaised);
    expect(theme.snackBarTheme.backgroundColor, tokens.surfaceRaised);
    expect(theme.snackBarTheme.contentTextStyle?.color, tokens.ink);
    expect(theme.cardTheme.color, tokens.surfaceRaised);
  });

  testWidgets('页面通过 context.tianlai 读到当前亮度 token', (tester) async {
    late TianlaiThemeTokens tokens;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) {
            tokens = context.tianlai;
            return const TianlaiPage(child: Text('暗色页面'));
          },
        ),
      ),
    );

    expect(tokens.surface, tokensFor(Brightness.dark).surface);
    expect(find.text('暗色页面'), findsOneWidget);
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
