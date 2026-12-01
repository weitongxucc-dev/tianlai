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
  test('浅色是默认外壳，暗色播放器路径仍可构造', () {
    final theme = buildTheme();
    final dark = buildTheme(brightness: Brightness.dark);
    final tokens = theme.extension<TianlaiThemeTokens>();
    final darkTokens = dark.extension<TianlaiThemeTokens>();

    expect(theme.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(tokens, isNotNull);
    expect(darkTokens, isNotNull);
    expect(tokens!.surface, isNot(equals(darkTokens!.surface)));
    // 浅色外壳上的文字必须比底深，暗色播放器反之。
    expect(
      tokens.ink.computeLuminance(),
      lessThan(tokens.surface.computeLuminance()),
    );
    expect(
      darkTokens.ink.computeLuminance(),
      greaterThan(darkTokens.surface.computeLuminance()),
    );
  });

  test('浅色与播放器暗色的正文、辅助文字都满足对比度', () {
    for (final brightness in Brightness.values) {
      final tokens = tokensFor(brightness);

      // 正文目标 AAA；辅助说明与红色文字至少 AA。
      expect(
        _contrast(tokens.ink, tokens.surface),
        greaterThanOrEqualTo(7),
        reason: '$brightness 正文对比度',
      );
      expect(
        _contrast(tokens.muted, tokens.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$brightness 辅助文字对比度',
      );
      expect(
        _contrast(tokens.accentText, tokens.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$brightness 红色文字对比度',
      );
      expect(
        _contrast(tokens.onAccent, tokens.accent),
        greaterThanOrEqualTo(4.5),
        reason: '$brightness 红色填充前景对比度',
      );
    }
    // 浅色正文刻意不用纯黑，长文行高保持舒展。
    expect(tokensFor(Brightness.light).ink, isNot(equals(Colors.black)));
    final body = buildTheme().textTheme.bodyLarge;
    expect(body?.height, greaterThanOrEqualTo(1.65));
  });

  test('三级表面按亮度分层，播放器比页面底更深', () {
    for (final brightness in Brightness.values) {
      final tokens = tokensFor(brightness);
      final surface = tokens.surface.computeLuminance();
      final sunken = tokens.surfaceSunken.computeLuminance();
      final raised = tokens.surfaceRaised.computeLuminance();

      expect(
        (surface - sunken).abs(),
        greaterThan(0),
        reason: '$brightness 凹陷层应与页面底区分',
      );
      expect(
        (raised - surface).abs(),
        greaterThan(0),
        reason: '$brightness 卡片层应与页面底区分',
      );
      expect(sunken, lessThan(surface));
      expect(surface, lessThan(raised));
      if (brightness == Brightness.dark) {
        expect(tokens.player.computeLuminance(), lessThan(surface));
      }
    }
    // 播放器背景在两个亮度下都是最深的表面。
    expect(
      tokensFor(Brightness.light).player.computeLuminance(),
      lessThan(tokensFor(Brightness.light).surfaceSunken.computeLuminance()),
    );
  });

  test('印泥红只做状态与确认，主操作是墨色填充', () {
    final theme = buildTheme();
    final tokens = theme.extension<TianlaiThemeTokens>()!;
    final scheme = theme.colorScheme;

    // 强调色仍然是同一枚印泥：播放指针、当前日期、破坏性确认。
    expect(scheme.primary, tokens.accent);
    expect(scheme.onPrimary, tokens.onAccent);
    expect(scheme.primaryContainer, tokens.accentSoft);
    // 主操作不再铺整块红：墨色填充，红色退回“盖章”的位置。
    expect(
      theme.filledButtonTheme.style?.backgroundColor?.resolve({}),
      tokens.ink,
    );
    expect(
      theme.filledButtonTheme.style?.foregroundColor?.resolve({}),
      tokens.surface,
    );
    expect(theme.floatingActionButtonTheme.backgroundColor, tokens.ink);
    // 导航不再用选中色块，只靠字重与亮度区分选中项。
    expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
    expect(theme.chipTheme.selectedColor, tokens.ink);
    expect(theme.chipTheme.side, isA<BorderSide>());
    expect(theme.chipTheme.side, BorderSide.none);
    expect(
      theme.textButtonTheme.style?.foregroundColor?.resolve({}),
      tokens.ink,
    );
    // 输入聚焦用墨色下划线，不再用红框。
    expect(
      theme.inputDecorationTheme.focusedBorder?.borderSide.color,
      tokens.ink,
    );
    // 蓝色退役：不再是 primary，也不占选中底。
    expect(tokens.signal, isNot(tokens.accent));
    expect(scheme.primary, isNot(tokens.signal));
    expect(scheme.primaryContainer, isNot(tokens.signalSoft));
  });

  test('输入、对话框与浮动提示都使用当前亮度的表面 token', () {
    final theme = buildTheme();
    final tokens = theme.extension<TianlaiThemeTokens>()!;

    expect(theme.scaffoldBackgroundColor, tokens.surface);
    // 输入是纸上一行字：无填充、下划线，不再铺白块。
    expect(theme.inputDecorationTheme.filled, isFalse);
    expect(theme.dialogTheme.backgroundColor, tokens.surfaceRaised);
    expect(theme.bottomSheetTheme.backgroundColor, tokens.surfaceRaised);
    // 浮动提示是盖在纸上的墨块，正文用纸色。
    expect(theme.snackBarTheme.backgroundColor, tokens.ink);
    expect(theme.snackBarTheme.contentTextStyle?.color, tokens.surface);
    expect(theme.cardTheme.color, tokens.surfaceRaised);
    expect(theme.cardTheme.elevation, 0);
  });

  testWidgets('页面通过 context.tianlai 读到当前亮度 token', (tester) async {
    late TianlaiThemeTokens tokens;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) {
            tokens = context.tianlai;
            return const TianlaiPage(child: Text('浅色页面'));
          },
        ),
      ),
    );

    expect(tokens.surface, tokensFor(Brightness.light).surface);
    expect(find.text('浅色页面'), findsOneWidget);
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
