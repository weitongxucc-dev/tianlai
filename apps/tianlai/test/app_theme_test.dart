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
  tearDown(() => tianlaiReduceMotionOverride.value = false);

  test('三种视觉空间均可独立构建并区分深浅亮度', () {
    final daylight = buildTheme(space: TianlaiVisualSpace.daylight);
    final deepsea = buildTheme(space: TianlaiVisualSpace.deepsea);
    final tool = buildTheme(space: TianlaiVisualSpace.tool);

    final dayTokens = daylight.extension<TianlaiThemeTokens>()!;
    final deepTokens = deepsea.extension<TianlaiThemeTokens>()!;
    final toolTokens = tool.extension<TianlaiThemeTokens>()!;

    expect(daylight.brightness, Brightness.light);
    expect(tool.brightness, Brightness.light);
    expect(deepsea.brightness, Brightness.dark);

    expect(dayTokens.space, TianlaiVisualSpace.daylight);
    expect(deepTokens.space, TianlaiVisualSpace.deepsea);
    expect(toolTokens.space, TianlaiVisualSpace.tool);

    expect(dayTokens.surface, isNot(equals(deepTokens.surface)));
    expect(dayTokens.surface, isNot(equals(toolTokens.surface)));
    expect(
      dayTokens.ink.computeLuminance(),
      lessThan(dayTokens.surface.computeLuminance()),
    );
    expect(
      deepTokens.ink.computeLuminance(),
      greaterThan(deepTokens.surface.computeLuminance()),
    );
  });

  test('三种视觉空间的正文、次级文字与品牌色均满足 WCAG 对比度要求', () {
    for (final space in TianlaiVisualSpace.values) {
      final tokens = tokensForSpace(space);

      expect(
        _contrast(tokens.ink, tokens.surface),
        greaterThanOrEqualTo(7),
        reason: '$space 正文应满足 AAA',
      );
      expect(
        _contrast(tokens.muted, tokens.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$space 次级文字应满足 AA',
      );
      expect(
        _contrast(tokens.accentText, tokens.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$space 品牌文字应满足 AA',
      );
      expect(
        _contrast(tokens.onAccent, tokens.accent),
        greaterThanOrEqualTo(4.5),
        reason: '$space 主按钮前景应满足 AA',
      );
    }

    // 避免纯黑正文与纯黑背景，长文行高舒展。
    expect(tokensForSpace(TianlaiVisualSpace.daylight).ink, isNot(Colors.black));
    expect(tokensForSpace(TianlaiVisualSpace.deepsea).surface, isNot(Colors.black));
    final body = buildTheme().textTheme.bodyLarge;
    expect(body?.height, greaterThanOrEqualTo(1.65));
  });

  test('三级表面按亮度分层，深海沉浸最深', () {
    for (final space in TianlaiVisualSpace.values) {
      final tokens = tokensForSpace(space);
      final surface = tokens.surface.computeLuminance();
      final sunken = tokens.surfaceSunken.computeLuminance();
      final raised = tokens.surfaceRaised.computeLuminance();

      expect(sunken, lessThan(surface), reason: '$space 凹陷层应低于页面底');
      expect(surface, lessThan(raised), reason: '$space 悬浮层应高于页面底');
    }
    expect(
      tokensForSpace(TianlaiVisualSpace.daylight).player.computeLuminance(),
      lessThan(
        tokensForSpace(TianlaiVisualSpace.daylight).surfaceSunken.computeLuminance(),
      ),
    );
  });

  test('品牌主行动色与无框控件契约一致', () {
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
    expect(
      theme.filledButtonTheme.style?.foregroundColor?.resolve({}),
      tokens.onAccent,
    );
    expect(theme.inputDecorationTheme.filled, isFalse);
    expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
    expect(theme.cardTheme.elevation, 0);
  });

  testWidgets('TianlaiSpaceScaffold 与 TianlaiGlassCard 按空间渲染', (tester) async {
    late TianlaiThemeTokens toolTokens;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: TianlaiSpaceScaffold(
          space: TianlaiVisualSpace.tool,
          body: Builder(
            builder: (context) {
              toolTokens = context.tianlai;
              return const TianlaiGlassCard(child: Text('中性工具面'));
            },
          ),
        ),
      ),
    );

    expect(toolTokens.space, TianlaiVisualSpace.tool);
    expect(find.text('中性工具面'), findsOneWidget);
  });

  testWidgets('动效时长响应系统与设置页减少动态效果开关', (tester) async {
    late Duration standard;
    late Duration systemReduced;
    late Duration userReduced;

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
                  systemReduced = tianlaiMotionDuration(context);
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );

    tianlaiReduceMotionOverride.value = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) {
            userReduced = tianlaiMotionDuration(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(standard, TianlaiMotion.standard);
    expect(systemReduced, Duration.zero);
    expect(userReduced, Duration.zero);
  });
}
