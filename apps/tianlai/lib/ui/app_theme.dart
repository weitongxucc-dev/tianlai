import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'user_failure.dart';

abstract final class TianlaiType {
  static const family = 'MiSans';
  static const digits = FontWeight(150);
  static const title = FontWeight.w200;
  static const body = FontWeight(250);
  static const emphasis = FontWeight(305);
}

const _sans = TianlaiType.family;

abstract final class TianlaiLifeColors {
  static const lake = Color(0xff0569c3);
  static const path = Color(0xff007657);
  static const dusk = Color(0xff6c47a6);
}

/// 三种视觉空间：
/// - [daylight]：清透日常（陪伴、生活与手札、记忆、成长相册、曲库首页）
/// - [deepsea]：深海沉浸（全屏黑胶播放器、同步歌词、无框深海书写面、沉浸语音层）
/// - [tool]：中性工具（我的、设置、AI 配置、账号同步、连接器与备份）
enum TianlaiVisualSpace { daylight, deepsea, tool }

/// 统一归档的语义 3D 物件资产路径（Blender 5.2.3 Cycles 透明渲染 + FFmpeg 动效）。
abstract final class TianlaiVisualAssets {
  static const agentOrb = 'assets/visuals/orb-idle.png';
  static const orbIdle = 'assets/visuals/orb-idle.png';
  static const orbIdleLoop = 'assets/visuals/orb-idle-loop.webp';
  static const orbListening = 'assets/visuals/orb-listening.png';
  static const orbThinking = 'assets/visuals/orb-thinking.png';
  static const orbSpeaking = 'assets/visuals/orb-speaking.png';
  static const orbWaiting = 'assets/visuals/orb-waiting.png';
  static const orbExecuting = 'assets/visuals/orb-executing.png';

  static const objectVoiceJournal = 'assets/visuals/object-voice-journal.png';
  static const objectHealthDiet = 'assets/visuals/object-health-diet.png';
  static const objectGrowthAlbum = 'assets/visuals/object-growth-album.png';
  static const objectMemoryEnvelope =
      'assets/visuals/object-memory-envelope.png';

  static const musicVinylDisc = 'assets/visuals/music-vinyl-disc.png';
  static const musicTonearm = 'assets/visuals/music-tonearm.png';
  static const musicCoverNeutral = 'assets/visuals/music-cover-neutral.png';
}

// 语义基准色（新代码请统一通过 `context.tianlai` 读取）。
const paper = Color(0xfff6fafd);
const paperRaised = Color(0xffffffff);
const paperSunken = Color(0xffeaf6fd);
const inkColor = Color(0xff122033);
const mutedColor = Color(0xff41566d);
const lineColor = Color(0x14122033);

// 兼容既有页面别名的导出；值已统一迁至三空间无框色板。
const ink = inkColor;
const muted = mutedColor;
const line = lineColor;
const sealRed = Color(0xffba1a1a);
const playerBlack = Color(0xff040c18);
const playerPaper = Color(0xfff0f7fc);

abstract final class TianlaiSpacing {
  static const page = 20.0;

  /// 正文栏缩进（与页面边距对齐）。
  static const column = 20.0;
  static const compactPage = 16.0;
  static const section = 24.0;
  static const item = 14.0;
  static const tight = 8.0;
}

abstract final class TianlaiRadii {
  static const page = BorderRadius.zero;
  static const surface = BorderRadius.all(Radius.circular(16));
  static const feature = BorderRadius.all(Radius.circular(24));
  static const control = BorderRadius.all(Radius.circular(12));
  static const small = BorderRadius.all(Radius.circular(10));
  static const pill = BorderRadius.all(Radius.circular(999));
}

/// 柔和单层投影：日常磨砂与输入胶囊不叠外描边，只靠微弱蓝灰阴影浮起。
abstract final class TianlaiElevation {
  static const card = <BoxShadow>[
    BoxShadow(
      color: Color(0x1a123862),
      blurRadius: 20,
      spreadRadius: -10,
      offset: Offset(0, 6),
    ),
  ];
  static const floating = <BoxShadow>[
    BoxShadow(
      color: Color(0x29123862),
      blurRadius: 28,
      spreadRadius: -10,
      offset: Offset(0, 10),
    ),
  ];
  static const toolCard = <BoxShadow>[
    BoxShadow(color: Color(0x0a122033), blurRadius: 4, offset: Offset(0, 1)),
  ];
}

abstract final class TianlaiMotion {
  static const standard = Duration(milliseconds: 240);
  static const emphasized = Duration(milliseconds: 320);
  static const spatial = Duration(milliseconds: 340);
  static const curve = Cubic(0.22, 1.0, 0.36, 1.0);
  static const expressiveSpring = Cubic(0.34, 1.48, 0.64, 1.0);
}

/// Let Android back gestures drive the same translation in reverse.
class TianlaiPageTransitions extends PageTransitionsBuilder {
  const TianlaiPageTransitions();
  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);
  @override
  Duration get reverseTransitionDuration => TianlaiMotion.standard;
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (tianlaiReduceMotionOf(context)) return child;
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, page) {
        final incoming = TianlaiMotion.curve.transform(animation.value);
        final covered = TianlaiMotion.curve.transform(secondaryAnimation.value);
        final direction = Directionality.of(context) == TextDirection.rtl
            ? -1
            : 1;
        final dx = direction * (32 * (1 - incoming) - 9 * covered);
        return Transform.translate(
          key: const Key('tianlai-route-offset'),
          offset: Offset(dx, 0),
          child: Opacity(opacity: incoming, child: page),
        );
      },
    );
  }
}

/// 全局应用内减少动态效果开关（与系统 Reduce Motion 叠加生效）。
final ValueNotifier<bool> tianlaiReduceMotionOverride = ValueNotifier<bool>(
  false,
);

bool tianlaiReduceMotionOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    tianlaiReduceMotionOverride.value;

Duration tianlaiMotionDuration(
  BuildContext context, {
  Duration duration = TianlaiMotion.standard,
}) => tianlaiReduceMotionOf(context) ? Duration.zero : duration;

/// 原位展开，不保留已经撤回的旧内容，也不推迟热区关闭。
class TianlaiReveal extends StatelessWidget {
  const TianlaiReveal({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (tianlaiReduceMotionOf(context)) return child;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: TianlaiMotion.standard,
      curve: TianlaiMotion.curve,
      child: child,
    );
  }
}

/// 仅在日常空间的日期和读数后衬入景色。文字始终在遮罩之外。
class TianlaiSceneBand extends StatelessWidget {
  const TianlaiSceneBand({super.key, required this.asset, required this.child});
  final String asset;
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: IgnorePointer(
          child: ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Color(0x55ffffff),
                Color(0x24ffffff),
                Colors.transparent,
              ],
              stops: [0, .36, .68, 1],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: Image.asset(
              asset,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

/// 唯一视觉与交互语义 token。
@immutable
class TianlaiThemeTokens extends ThemeExtension<TianlaiThemeTokens> {
  const TianlaiThemeTokens({
    this.space = TianlaiVisualSpace.daylight,
    this.canvasGradient = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0xffd8eefd),
        Color(0xffecf6fe),
        Color(0xfff6fafd),
        Color(0xfff8fbfd),
      ],
      stops: [0.0, 0.32, 0.68, 1.0],
    ),
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    this.surfaceGlass = const Color(0xdbffffff),
    this.surfaceInput = const Color(0xf0ffffff),
    this.surfaceTint = const Color(0xffeaf6fd),
    required this.ink,
    required this.muted,
    this.placeholder = const Color(0xff8496aa),
    required this.line,
    required this.accent,
    required this.accentSoft,
    required this.accentText,
    required this.onAccent,
    this.brandCyan = const Color(0xff22a6c7),
    required this.memory,
    required this.signal,
    required this.signalSoft,
    this.success = const Color(0xff178a68),
    this.successSurface = const Color(0xffe6f6f1),
    this.error = const Color(0xffba1a1a),
    required this.player,
    required this.playerText,
    this.glassShadow = TianlaiElevation.card,
    this.inputShadow = TianlaiElevation.floating,
  });

  final TianlaiVisualSpace space;

  /// 页面空间底层渐变（tool 空间为纯色渐变）。
  final LinearGradient canvasGradient;

  /// 页面基础背景色（用于纯色回退、对照与对比度基线）。
  final Color surface;

  /// 悬浮内容面 / 对话框 / 工具白卡。
  final Color surfaceRaised;

  /// 凹陷层：进度槽、图片占位、次级按钮底。
  final Color surfaceSunken;

  /// 轻透磨砂悬浮面（86% 白或深海磨砂）。
  final Color surfaceGlass;

  /// 底部自适应悬浮输入胶囊表面（94% 白或深海无框透明）。
  final Color surfaceInput;

  /// 图标轻底与弱高亮背景。
  final Color surfaceTint;

  /// 主标题与正文。
  final Color ink;

  /// 次级正文与说明。
  final Color muted;

  /// 占位符与最弱辅助信息。
  final Color placeholder;

  /// 极细分隔线。
  final Color line;

  /// 品牌主行动色（daylight/tool 为 `#1B76D2`，deepsea 为 `#67CCF2`）。
  final Color accent;

  /// 品牌极淡底色。
  final Color accentSoft;

  /// 满足 AA 对比度的品牌文字色。
  final Color accentText;

  /// 品牌主色上的前景色。
  final Color onAccent;

  /// 水青强调色（播放进度环、声纹、活跃光晕）。
  final Color brandCyan;

  /// 相册与记忆点缀色。
  final Color memory;

  /// 系统/来源次级信号色。
  final Color signal;

  /// 系统/来源弱底色。
  final Color signalSoft;

  /// 确认完成状态色。
  final Color success;

  /// 确认后收拢单行底色。
  final Color successSurface;

  /// 错误、破坏性确认和失败状态色。
  final Color error;

  /// 深海沉浸最深背景色。
  final Color player;

  /// 深海沉浸主前景色。
  final Color playerText;

  /// 常规悬浮面投影。
  final List<BoxShadow> glassShadow;

  /// 底部悬浮输入胶囊投影。
  final List<BoxShadow> inputShadow;

  static TianlaiThemeTokens of(BuildContext context) =>
      Theme.of(context).extension<TianlaiThemeTokens>() ??
      tokensFor(Theme.of(context).brightness);

  @override
  TianlaiThemeTokens copyWith({
    TianlaiVisualSpace? space,
    LinearGradient? canvasGradient,
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceSunken,
    Color? surfaceGlass,
    Color? surfaceInput,
    Color? surfaceTint,
    Color? ink,
    Color? muted,
    Color? placeholder,
    Color? line,
    Color? accent,
    Color? accentSoft,
    Color? accentText,
    Color? onAccent,
    Color? brandCyan,
    Color? memory,
    Color? signal,
    Color? signalSoft,
    Color? success,
    Color? successSurface,
    Color? error,
    Color? player,
    Color? playerText,
    List<BoxShadow>? glassShadow,
    List<BoxShadow>? inputShadow,
  }) => TianlaiThemeTokens(
    space: space ?? this.space,
    canvasGradient: canvasGradient ?? this.canvasGradient,
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    surfaceSunken: surfaceSunken ?? this.surfaceSunken,
    surfaceGlass: surfaceGlass ?? this.surfaceGlass,
    surfaceInput: surfaceInput ?? this.surfaceInput,
    surfaceTint: surfaceTint ?? this.surfaceTint,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    placeholder: placeholder ?? this.placeholder,
    line: line ?? this.line,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    accentText: accentText ?? this.accentText,
    onAccent: onAccent ?? this.onAccent,
    brandCyan: brandCyan ?? this.brandCyan,
    memory: memory ?? this.memory,
    signal: signal ?? this.signal,
    signalSoft: signalSoft ?? this.signalSoft,
    success: success ?? this.success,
    successSurface: successSurface ?? this.successSurface,
    error: error ?? this.error,
    player: player ?? this.player,
    playerText: playerText ?? this.playerText,
    glassShadow: glassShadow ?? this.glassShadow,
    inputShadow: inputShadow ?? this.inputShadow,
  );

  @override
  TianlaiThemeTokens lerp(
    covariant ThemeExtension<TianlaiThemeTokens>? other,
    double t,
  ) {
    if (other is! TianlaiThemeTokens) return this;
    return TianlaiThemeTokens(
      space: t < 0.5 ? space : other.space,
      canvasGradient:
          LinearGradient.lerp(canvasGradient, other.canvasGradient, t) ??
          canvasGradient,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      surfaceSunken: Color.lerp(surfaceSunken, other.surfaceSunken, t)!,
      surfaceGlass: Color.lerp(surfaceGlass, other.surfaceGlass, t)!,
      surfaceInput: Color.lerp(surfaceInput, other.surfaceInput, t)!,
      surfaceTint: Color.lerp(surfaceTint, other.surfaceTint, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      placeholder: Color.lerp(placeholder, other.placeholder, t)!,
      line: Color.lerp(line, other.line, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      brandCyan: Color.lerp(brandCyan, other.brandCyan, t)!,
      memory: Color.lerp(memory, other.memory, t)!,
      signal: Color.lerp(signal, other.signal, t)!,
      signalSoft: Color.lerp(signalSoft, other.signalSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSurface: Color.lerp(successSurface, other.successSurface, t)!,
      error: Color.lerp(error, other.error, t)!,
      player: Color.lerp(player, other.player, t)!,
      playerText: Color.lerp(playerText, other.playerText, t)!,
      glassShadow: t < 0.5 ? glassShadow : other.glassShadow,
      inputShadow: t < 0.5 ? inputShadow : other.inputShadow,
    );
  }
}

/// 按视觉空间取语义 token。
TianlaiThemeTokens tokensForSpace(TianlaiVisualSpace space) {
  switch (space) {
    case TianlaiVisualSpace.deepsea:
      return const TianlaiThemeTokens(
        space: TianlaiVisualSpace.deepsea,
        canvasGradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff0e2847), Color(0xff07172c), Color(0xff040c18)],
          stops: [0.0, 0.52, 1.0],
        ),
        surface: Color(0xff07172c),
        surfaceRaised: Color(0xff0e2847),
        surfaceSunken: Color(0xff040c18),
        surfaceGlass: Color(0xdb08162a),
        surfaceInput: Color(0x00000000),
        surfaceTint: Color(0xf2153152),
        ink: Color(0xfff0f7fc),
        muted: Color(0xff8fb9d9),
        placeholder: Color(0x998fb9d9),
        line: Color(0x1affffff),
        accent: Color(0xff67ccf2),
        accentSoft: Color(0xff153152),
        accentText: Color(0xff67ccf2),
        onAccent: Color(0xff040c18),
        brandCyan: Color(0xff67ccf2),
        memory: Color(0xff9ad6f5),
        signal: Color(0xff9ad6f5),
        signalSoft: Color(0xff153152),
        success: Color(0xff67ccf2),
        successSurface: Color(0xff153152),
        error: Color(0xffffb4ab),
        player: Color(0xff040c18),
        playerText: Color(0xfff0f7fc),
        glassShadow: <BoxShadow>[],
        inputShadow: <BoxShadow>[],
      );
    case TianlaiVisualSpace.tool:
      return const TianlaiThemeTokens(
        space: TianlaiVisualSpace.tool,
        canvasGradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xfff4f6f8), Color(0xfff4f6f8)],
        ),
        surface: Color(0xfff4f6f8),
        surfaceRaised: Color(0xffffffff),
        surfaceSunken: Color(0xffe8eef5),
        surfaceGlass: Color(0xffffffff),
        surfaceInput: Color(0xffffffff),
        surfaceTint: Color(0xffe8eef5),
        ink: Color(0xff122033),
        muted: Color(0xff41566d),
        placeholder: Color(0xff50657a),
        line: Color(0x0f122033),
        accent: Color(0xff1b76d2),
        accentSoft: Color(0xffd9eefc),
        accentText: Color(0xff155fa8),
        onAccent: Color(0xffffffff),
        brandCyan: Color(0xff22a6c7),
        memory: Color(0xff22a6c7),
        signal: Color(0xff155fa8),
        signalSoft: Color(0xffeaf6fd),
        success: Color(0xff178a68),
        successSurface: Color(0xffe6f6f1),
        error: Color(0xffba1a1a),
        player: Color(0xff040c18),
        playerText: Color(0xfff0f7fc),
        glassShadow: TianlaiElevation.toolCard,
        inputShadow: TianlaiElevation.toolCard,
      );
    case TianlaiVisualSpace.daylight:
      return const TianlaiThemeTokens(
        space: TianlaiVisualSpace.daylight,
        canvasGradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xffe0f0ff),
            Color(0xffedf5fc),
            Color(0xfff4f8fc),
            Color(0xfff6f9fc),
          ],
          stops: [0.0, 0.32, 0.68, 1.0],
        ),
        surface: Color(0xfff6fafd),
        surfaceRaised: Color(0xffffffff),
        surfaceSunken: Color(0xffeaf6fd),
        surfaceGlass: Color(0xfffcfdff),
        surfaceInput: Color(0xf0ffffff),
        surfaceTint: Color(0xffeaf6fd),
        ink: Color(0xff122033),
        muted: Color(0xff41566d),
        placeholder: Color(0xff465f77),
        line: Color(0x0f122033),
        accent: Color(0xff1b76d2),
        accentSoft: Color(0xffd9eefc),
        accentText: Color(0xff155fa8),
        onAccent: Color(0xffffffff),
        brandCyan: Color(0xff22a6c7),
        memory: Color(0xff22a6c7),
        signal: Color(0xff155fa8),
        signalSoft: Color(0xffeaf6fd),
        success: Color(0xff178a68),
        successSurface: Color(0xffe6f6f1),
        error: Color(0xffba1a1a),
        player: Color(0xff040c18),
        playerText: Color(0xfff0f7fc),
        glassShadow: TianlaiElevation.card,
        inputShadow: TianlaiElevation.floating,
      );
  }
}

/// 按亮度取语义 token：浅色对应清透日常，深色对应深海沉浸。
TianlaiThemeTokens tokensFor(Brightness brightness) =>
    brightness == Brightness.dark
    ? tokensForSpace(TianlaiVisualSpace.deepsea)
    : tokensForSpace(TianlaiVisualSpace.daylight);

extension TianlaiThemeAccess on BuildContext {
  TianlaiThemeTokens get tianlai => TianlaiThemeTokens.of(this);
}

/// Same title baseline on all four destinations. Pushed pages keep Android's
/// own back button and reserve its space before the title.
AppBar tianlaiSectionBar(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
}) {
  final nested = ModalRoute.of(context)?.canPop ?? false;
  return AppBar(
    titleSpacing: nested ? 4 : TianlaiSpacing.page,
    toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 22 ? 76 : 64,
    title: Text(title, style: Theme.of(context).textTheme.headlineLarge),
    actions: [...actions, const SizedBox(width: 8)],
  );
}

AppBar tianlaiDetailBar(
  BuildContext context,
  String title, {
  List<Widget>? actions,
}) => AppBar(
  actions: actions,
  toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 22 ? 104 : 56,
  title: Text(
    title,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: MediaQuery.textScalerOf(context).scale(16) > 22
        ? Theme.of(context).textTheme.titleLarge
        : Theme.of(context).textTheme.headlineLarge,
  ),
);

/// 等宽数字：日期、时长、生理指标统一使用 MiSans 与等宽数字特性。
TextStyle numerals(TextStyle style, {bool tabular = true}) => style.copyWith(
  fontFamily: _sans,
  fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
);

TextTheme _textTheme(TianlaiThemeTokens tokens) {
  return TextTheme(
    displayMedium: const TextStyle(fontWeight: TianlaiType.title),
    displaySmall: const TextStyle(fontWeight: TianlaiType.title),
    headlineMedium: const TextStyle(fontWeight: TianlaiType.title),
    titleSmall: const TextStyle(fontWeight: TianlaiType.body),
    displayLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 28,
      height: 1.25,
      letterSpacing: -0.3,
      color: tokens.ink,
      fontWeight: TianlaiType.title,
    ),
    headlineLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 26,
      height: 1.3,
      letterSpacing: -0.2,
      color: tokens.ink,
      fontWeight: TianlaiType.title,
    ),
    headlineSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 22,
      height: 1.35,
      letterSpacing: -0.1,
      color: tokens.ink,
      fontWeight: TianlaiType.title,
    ),
    titleLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 20,
      height: 1.35,
      color: tokens.ink,
      fontWeight: TianlaiType.title,
    ),
    titleMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 17,
      height: 1.4,
      color: tokens.ink,
      fontWeight: TianlaiType.body,
    ),
    bodyLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 15,
      height: 1.68,
      color: tokens.ink,
      fontWeight: TianlaiType.body,
    ),
    bodyMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 1.6,
      color: tokens.ink,
      fontWeight: TianlaiType.body,
    ),
    bodySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.45,
      color: tokens.muted,
      fontWeight: TianlaiType.body,
    ),
    labelLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 13.5,
      height: 1.25,
      color: tokens.ink,
      fontWeight: TianlaiType.body,
    ),
    labelMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.25,
      color: tokens.muted,
      fontWeight: TianlaiType.body,
    ),
    labelSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 11,
      height: 1.25,
      color: tokens.muted,
      fontWeight: TianlaiType.body,
    ),
  );
}

ColorScheme _schemeFor(TianlaiThemeTokens tokens, Brightness brightness) {
  final base = ColorScheme.fromSeed(
    seedColor: tokens.accent,
    brightness: brightness,
  );
  return base.copyWith(
    primary: tokens.accent,
    onPrimary: tokens.onAccent,
    primaryContainer: tokens.accentSoft,
    onPrimaryContainer: tokens.accentText,
    secondary: tokens.brandCyan,
    onSecondary: tokens.onAccent,
    secondaryContainer: tokens.surfaceTint,
    onSecondaryContainer: tokens.ink,
    surface: tokens.surface,
    onSurface: tokens.ink,
    surfaceContainerLowest: tokens.surface,
    surfaceContainerLow: tokens.surface,
    surfaceContainer: tokens.surfaceSunken,
    surfaceContainerHigh: tokens.surfaceRaised,
    surfaceContainerHighest: tokens.surfaceRaised,
    onSurfaceVariant: tokens.muted,
    outline: tokens.line,
    outlineVariant: tokens.line,
    error: tokens.error,
    surfaceTint: Colors.transparent,
  );
}

/// 构造三空间应用主题。默认清透日常；深海沉浸传 `brightness: Brightness.dark`
/// 或显式传入 `space: TianlaiVisualSpace.deepsea` / `tool`。
ThemeData buildTheme({
  Brightness brightness = Brightness.light,
  TianlaiVisualSpace? space,
}) {
  final resolvedSpace =
      space ??
      (brightness == Brightness.dark
          ? TianlaiVisualSpace.deepsea
          : TianlaiVisualSpace.daylight);
  final resolvedBrightness = resolvedSpace == TianlaiVisualSpace.deepsea
      ? Brightness.dark
      : Brightness.light;
  final tokens = tokensForSpace(resolvedSpace);
  final text = _textTheme(tokens);
  final scheme = _schemeFor(tokens, resolvedBrightness);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: resolvedBrightness,
    fontFamily: _sans,
    fontFamilyFallback: const ['Noto Sans SC'],
    primaryTextTheme: text,
    scaffoldBackgroundColor: tokens.surface,
    canvasColor: tokens.surface,
    dividerColor: tokens.line,
    splashFactory: InkSparkle.splashFactory,
    highlightColor: Colors.transparent,
    visualDensity: VisualDensity.standard,
    textTheme: text,
    iconTheme: IconThemeData(color: tokens.ink, size: 22),
    extensions: [tokens],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: TianlaiPageTransitions()},
    ),
    appBarTheme: AppBarTheme(
      // A transparent AppBar otherwise infers contrast from transparent black.
      systemOverlayStyle:
          (resolvedBrightness == Brightness.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
      backgroundColor: Colors.transparent,
      foregroundColor: tokens.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      toolbarHeight: 56,
      titleTextStyle: text.titleLarge,
      iconTheme: IconThemeData(color: tokens.ink),
      actionsIconTheme: IconThemeData(color: tokens.ink),
    ),
    listTileTheme: ListTileThemeData(
      minVerticalPadding: 10,
      horizontalTitleGap: 12,
      minLeadingWidth: 22,
      titleTextStyle: text.titleMedium,
      subtitleTextStyle: text.bodySmall,
      iconColor: tokens.muted,
    ),
    cardTheme: CardThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(
        borderRadius: TianlaiRadii.surface,
        side: BorderSide.none,
      ),
    ),
    dividerTheme: DividerThemeData(color: tokens.line, thickness: 1, space: 1),
    // 无框书写默认：去掉笨重外框与灰块，保持轻盈下划线或纯无框输入。
    inputDecorationTheme: InputDecorationTheme(
      filled: false,
      isDense: true,
      hintStyle: text.bodyMedium?.copyWith(color: tokens.placeholder),
      prefixIconColor: tokens.muted,
      suffixIconColor: tokens.muted,
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
      border: UnderlineInputBorder(borderSide: BorderSide(color: tokens.line)),
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.line),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.accent, width: 1.5),
      ),
      errorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.error),
      ),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.error, width: 1.5),
      ),
      errorStyle: text.bodySmall?.copyWith(color: tokens.error),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: const StadiumBorder(),
        textStyle: text.labelLarge,
        backgroundColor: tokens.accent,
        foregroundColor: tokens.onAccent,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        side: BorderSide(color: tokens.line),
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
        foregroundColor: tokens.ink,
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.small),
        foregroundColor: tokens.accentText,
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: tokens.ink,
        disabledForegroundColor: tokens.muted.withValues(alpha: .4),
        shape: const CircleBorder(),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: tokens.accent,
      foregroundColor: tokens.onAccent,
      elevation: 2,
      focusElevation: 3,
      hoverElevation: 3,
      highlightElevation: 1,
      shape: const CircleBorder(),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: tokens.surfaceTint,
      selectedColor: tokens.accent,
      disabledColor: Colors.transparent,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: text.labelLarge,
      secondaryLabelStyle: text.labelLarge?.copyWith(color: tokens.onAccent),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      showCheckmark: false,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) => Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? tokens.accent
            : const Color(0xffcbd5e1),
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: tokens.accent),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: tokens.surfaceRaised.withValues(alpha: 0.94),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 64,
      indicatorColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelSmall?.copyWith(
          fontSize: 11,
          fontWeight: TianlaiType.body,
          color: states.contains(WidgetState.selected)
              ? tokens.accent
              : tokens.placeholder,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 20,
          color: states.contains(WidgetState.selected)
              ? tokens.accent
              : tokens.placeholder,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: tokens.surface,
      indicatorColor: tokens.accentSoft,
      selectedIconTheme: IconThemeData(color: tokens.accent),
      unselectedIconTheme: IconThemeData(color: tokens.muted),
      selectedLabelTextStyle: text.labelLarge?.copyWith(color: tokens.accent),
      unselectedLabelTextStyle: text.labelMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: tokens.surfaceRaised,
      showDragHandle: true,
      dragHandleColor: tokens.placeholder.withValues(alpha: 0.35),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyLarge,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      cancelButtonStyle: TextButton.styleFrom(foregroundColor: tokens.muted),
      confirmButtonStyle: TextButton.styleFrom(
        foregroundColor: tokens.accentText,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      textStyle: text.bodyMedium,
      shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xff122033),
      contentTextStyle: text.bodySmall?.copyWith(
        color: Colors.white,
        fontWeight: TianlaiType.body,
      ),
      actionTextColor: const Color(0xff67ccf2),
      shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
    ),
  );
}

/// 三空间统一容器：自动铺设空间渐变/底色并设置对应状态栏深浅图标。
class TianlaiSpaceScaffold extends StatelessWidget {
  const TianlaiSpaceScaffold({
    super.key,
    required this.body,
    this.space = TianlaiVisualSpace.daylight,
    this.appBar,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.extendBodyBehindAppBar = false,
  });

  final TianlaiVisualSpace space;
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final bool extendBodyBehindAppBar;

  @override
  Widget build(BuildContext context) {
    final theme = buildTheme(space: space);
    final tokens = theme.extension<TianlaiThemeTokens>()!;
    final overlay = theme.appBarTheme.systemOverlayStyle!;
    return Theme(
      data: theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlay.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: tokens.canvasGradient),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            extendBodyBehindAppBar: extendBodyBehindAppBar,
            appBar: appBar,
            body: body,
            bottomNavigationBar: bottomNavigationBar,
            floatingActionButton: floatingActionButton,
          ),
        ),
      ),
    );
  }
}

/// 轻透磨砂悬浮面：无外描边，仅凭高不透明浅色面与单层蓝灰投影浮起。
class TianlaiGlassCard extends StatelessWidget {
  const TianlaiGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = TianlaiRadii.surface,
    this.blur = false,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final bool blur;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? tokens.surfaceGlass,
        borderRadius: borderRadius,
        boxShadow: tokens.glassShadow,
      ),
      child: child,
    );
    if (!blur || tianlaiReduceMotionOf(context)) return box;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: box,
      ),
    );
  }
}

/// 中性工具空间纯白分组容器，自动在子项间插入细分隔线。
class TianlaiToolGroup extends StatelessWidget {
  const TianlaiToolGroup({
    super.key,
    required this.children,
    this.borderRadius = TianlaiRadii.surface,
  });

  final List<Widget> children;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        borderRadius: borderRadius,
        boxShadow: TianlaiElevation.toolCard,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: tokens.line),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// M3 Expressive 空间弹簧按压反馈（按下缩放至 0.96，Reduce Motion 自动降级）。
class TianlaiSpatialTap extends StatefulWidget {
  const TianlaiSpatialTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = TianlaiRadii.surface,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final bool haptic;

  @override
  State<TianlaiSpatialTap> createState() => _TianlaiSpatialTapState();
}

class _TianlaiSpatialTapState extends State<TianlaiSpatialTap> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = tianlaiReduceMotionOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => _setPressed(true),
      onTapUp: widget.onTap == null ? null : (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onLongPress: widget.onLongPress,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) HapticFeedback.selectionClick();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: (!reduce && _pressed) ? 0.96 : 1.0,
        duration: tianlaiMotionDuration(
          context,
          duration: _pressed
              ? const Duration(milliseconds: 85)
              : TianlaiMotion.standard,
        ),
        curve: _pressed ? Curves.easeOut : TianlaiMotion.expressiveSpring,
        child: widget.child,
      ),
    );
  }
}

/// 兼容既有页面的基础安全区画布：默认铺设当前空间渐变。
class TianlaiPage extends StatelessWidget {
  const TianlaiPage({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(gradient: context.tianlai.canvasGradient),
    child: SafeArea(
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    ),
  );
}

class TianlaiSurface extends StatelessWidget {
  const TianlaiSurface({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: padding ?? const EdgeInsets.all(16), child: child);
}

/// 横向极细分隔线。
class TianlaiRule extends StatelessWidget {
  const TianlaiRule({super.key, this.indent = 0, this.color});
  final double indent;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: indent),
    child: Container(height: 1, color: color ?? context.tianlai.line),
  );
}

/// 小节标题：干净无冗余框线。
class TianlaiSectionHeader extends StatelessWidget {
  const TianlaiSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
  });
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tianlai;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (subtitle != null &&
            MediaQuery.textScalerOf(context).scale(16) >= 20.8) ...[
          Text(title, style: text.titleLarge),
          Text(
            subtitle!,
            style: text.labelMedium?.copyWith(color: tokens.muted),
          ),
          ?action,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: Text(title, style: text.titleLarge)),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: text.labelMedium?.copyWith(color: tokens.muted),
                ),
              ..._optionalWidget(action),
            ],
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}

List<Widget> _optionalWidget(Widget? value) =>
    value == null ? const [] : [value];

String dateLabel(DateTime date, {bool time = false}) {
  final value = date.toLocal();
  final day = '${value.year}年${value.month}月${value.day}日';
  return time
      ? '$day ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}'
      : day;
}

String shortDate(DateTime date) {
  final value = date.toLocal();
  return '${value.month}月${value.day}日';
}

void showFailure(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(userFailureGuidance(error) ?? '这次没能完成。请稍后再试。'),
      duration: const Duration(seconds: 6),
    ),
  );
}

class LoadFailure extends StatelessWidget {
  const LoadFailure({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        TianlaiSpacing.page,
        48,
        TianlaiSpacing.page,
        48,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('暂时无法读取', style: text.headlineSmall),
          const SizedBox(height: 10),
          Container(height: 1, color: tokens.line),
          const SizedBox(height: 16),
          Text(
            userFailureGuidance(error) ?? '请点「重新读取」再试一次。',
            style: text.bodyMedium?.copyWith(color: tokens.muted),
          ),
          const SizedBox(height: 20),
          TextButton(onPressed: onRetry, child: const Text('重新读取')),
        ],
      ),
    );
  }
}
