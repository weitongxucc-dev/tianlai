import 'package:flutter/material.dart';

/// Shared visual language for the Tianlai app.
///
/// 2026-11-15 视觉方向：全站暗色底 + 红色强调（PRD §15.1）。
/// 暗色为默认；浅色主题保留代码路径，用于系统强制浅色或后续明暗切换，
/// 但不再是产品主视觉。
///
/// 页面只读 [TianlaiThemeTokens]（`context.tianlai`），不写 raw hex，
/// 也不要用 [Colors.white] 之类的固定前景色：语义 tokens 已按亮度各自给值。
/// 下面的顶层常量仅保留给浅色 token 表内部使用，页面不再直接引用。

// 浅色 token 表内部使用的值（页面请用 context.tianlai）。
const ink = Color(0xff172033);
const muted = Color(0xff6f788a);
const blue = Color(0xff365be8);
const paleBlue = Color(0xffeaf0ff);
const line = Color(0xffe5e8ee);
const appSurface = Color(0xfff6f7fa);
const raisedSurface = Color(0xffffffff);
const memory = Color(0xffc47768);
const player = Color(0xff111823);
const playerText = Color(0xfff5f7fc);

const _sans = 'sans-serif';

abstract final class TianlaiSpacing {
  static const page = 22.0;
  static const compactPage = 18.0;
  static const section = 30.0;
  static const item = 16.0;
  static const tight = 8.0;
}

abstract final class TianlaiRadii {
  static const page = BorderRadius.all(Radius.circular(24));
  static const surface = BorderRadius.all(Radius.circular(18));
  static const control = BorderRadius.all(Radius.circular(14));
  static const small = BorderRadius.all(Radius.circular(10));
}

abstract final class TianlaiMotion {
  static const standard = Duration(milliseconds: 220);
  static const emphasized = Duration(milliseconds: 380);
  static const curve = Curves.easeOutCubic;
}

Duration tianlaiMotionDuration(
  BuildContext context, {
  Duration duration = TianlaiMotion.standard,
}) => MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

/// 语义颜色 token。
///
/// 三层表面：`surface`（页面底）< `surfaceSunken`（凹陷/占位）<
/// `surfaceRaised`（卡片、输入、浮层）。暗色下靠亮度差分层，不靠阴影。
///
/// 红色是唯一强调色：`accent` 用于填充动作与选中底，`accentText` 用于
/// 暗底上的红色文字/图标。原信号蓝退役为 `signal`，只表示同步、网络等
/// 系统状态，不得再用作主按钮或选中态。
@immutable
class TianlaiThemeTokens extends ThemeExtension<TianlaiThemeTokens> {
  const TianlaiThemeTokens({
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.ink,
    required this.muted,
    required this.line,
    required this.accent,
    required this.accentSoft,
    required this.accentText,
    required this.onAccent,
    required this.memory,
    required this.signal,
    required this.signalSoft,
    required this.player,
    required this.playerText,
  });

  /// 第一级表面：页面底色。
  final Color surface;

  /// 第二级表面：卡片、输入框、底部导航、对话框。
  final Color surfaceRaised;

  /// 凹陷层：图片占位、进度槽等不承载文字的底色。
  final Color surfaceSunken;

  /// 主文案；暗色下刻意不用纯白，避免长时间阅读疲劳。
  final Color ink;

  /// 辅助说明文字。
  final Color muted;

  /// 分隔线与边框。
  final Color line;

  /// 唯一强调色（红）：主要动作、选中、播放、删除确认。
  final Color accent;

  /// 红色柔和底：选中 chip、导航指示、轻提示。
  final Color accentSoft;

  /// 暗底上的红色文字与图标；比 [accent] 更亮以保证对比度。
  final Color accentText;

  /// 红色填充上的前景色。
  final Color onAccent;

  /// 相册记忆标签与少量强调。
  final Color memory;

  /// 退役的信号蓝，仅同步/网络等系统状态。
  final Color signal;

  /// 系统状态柔和底。
  final Color signalSoft;

  /// 播放器沉浸背景。
  final Color player;

  /// 播放器前景。
  final Color playerText;

  /// 语义 token 的唯一读取入口。
  static TianlaiThemeTokens of(BuildContext context) =>
      Theme.of(context).extension<TianlaiThemeTokens>() ??
      tokensFor(Theme.of(context).brightness);

  @override
  TianlaiThemeTokens copyWith({
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceSunken,
    Color? ink,
    Color? muted,
    Color? line,
    Color? accent,
    Color? accentSoft,
    Color? accentText,
    Color? onAccent,
    Color? memory,
    Color? signal,
    Color? signalSoft,
    Color? player,
    Color? playerText,
  }) => TianlaiThemeTokens(
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    surfaceSunken: surfaceSunken ?? this.surfaceSunken,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    line: line ?? this.line,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    accentText: accentText ?? this.accentText,
    onAccent: onAccent ?? this.onAccent,
    memory: memory ?? this.memory,
    signal: signal ?? this.signal,
    signalSoft: signalSoft ?? this.signalSoft,
    player: player ?? this.player,
    playerText: playerText ?? this.playerText,
  );

  @override
  TianlaiThemeTokens lerp(
    covariant ThemeExtension<TianlaiThemeTokens>? other,
    double t,
  ) {
    if (other is! TianlaiThemeTokens) return this;
    return TianlaiThemeTokens(
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      surfaceSunken: Color.lerp(surfaceSunken, other.surfaceSunken, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      line: Color.lerp(line, other.line, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      memory: Color.lerp(memory, other.memory, t)!,
      signal: Color.lerp(signal, other.signal, t)!,
      signalSoft: Color.lerp(signalSoft, other.signalSoft, t)!,
      player: Color.lerp(player, other.player, t)!,
      playerText: Color.lerp(playerText, other.playerText, t)!,
    );
  }
}

/// 按亮度取语义 token。暗色为产品默认。
TianlaiThemeTokens tokensFor(Brightness brightness) {
  if (brightness == Brightness.dark) {
    return const TianlaiThemeTokens(
      surface: Color(0xff0b0d11),
      surfaceRaised: Color(0xff161a20),
      surfaceSunken: Color(0xff07090c),
      ink: Color(0xffeceef2),
      muted: Color(0xff9aa2ad),
      line: Color(0xff242a32),
      accent: Color(0xffd93b33),
      accentSoft: Color(0xff331715),
      accentText: Color(0xffff7a6e),
      onAccent: Color(0xffffffff),
      memory: Color(0xffe39b88),
      signal: Color(0xffa9bbff),
      signalSoft: Color(0xff1b2540),
      player: Color(0xff07090c),
      playerText: Color(0xffedeff3),
    );
  }
  return const TianlaiThemeTokens(
    surface: appSurface,
    surfaceRaised: raisedSurface,
    surfaceSunken: Color(0xffedeff4),
    ink: ink,
    muted: muted,
    line: line,
    accent: Color(0xffd93b33),
    accentSoft: Color(0xfffdecea),
    accentText: Color(0xffb3261e),
    onAccent: Color(0xffffffff),
    memory: memory,
    signal: blue,
    signalSoft: paleBlue,
    player: player,
    playerText: playerText,
  );
}

/// 页面读取语义 token 的简写：`context.tianlai.ink`。
extension TianlaiThemeAccess on BuildContext {
  TianlaiThemeTokens get tianlai => TianlaiThemeTokens.of(this);
}

TextTheme _textTheme(TianlaiThemeTokens tokens) {
  return TextTheme(
    displayLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 34,
      height: 1.12,
      letterSpacing: -.8,
      color: tokens.ink,
      fontWeight: FontWeight.w700,
    ),
    headlineLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 30,
      height: 1.18,
      letterSpacing: -.5,
      color: tokens.ink,
      fontWeight: FontWeight.w700,
    ),
    headlineSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 22,
      height: 1.25,
      letterSpacing: -.3,
      color: tokens.ink,
      fontWeight: FontWeight.w700,
    ),
    titleLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 18,
      height: 1.35,
      letterSpacing: -.1,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 15.5,
      height: 1.4,
      letterSpacing: 0,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    // 长文阅读优先：正文行高比浅色方案更松，暗底上不挤行。
    bodyLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 1.75,
      color: tokens.ink,
      fontWeight: FontWeight.w400,
    ),
    bodyMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 1.65,
      color: tokens.ink,
      fontWeight: FontWeight.w400,
    ),
    bodySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.5,
      letterSpacing: 0,
      color: tokens.muted,
      fontWeight: FontWeight.w400,
    ),
    labelLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 1.2,
      letterSpacing: .1,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    labelMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.2,
      letterSpacing: .1,
      color: tokens.muted,
      fontWeight: FontWeight.w500,
    ),
  );
}

/// 用语义 token 构造 ColorScheme。
///
/// 显式指定表面与强调角色，避免 `fromSeed` 生成的色调偏移把红色泛化到
/// 大面积背景，也避免暗色下 M3 默认的纯白 onSurface。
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
    secondary: tokens.memory,
    onSecondary: const Color(0xff2a1512),
    secondaryContainer: tokens.accentSoft,
    onSecondaryContainer: tokens.accentText,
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
    surfaceTint: Colors.transparent,
  );
}

/// 应用主题。默认暗色；浅色路径保留给系统强制浅色和后续切换。
ThemeData buildTheme({Brightness brightness = Brightness.dark}) {
  final tokens = tokensFor(brightness);
  final text = _textTheme(tokens);
  final scheme = _schemeFor(tokens, brightness);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    fontFamily: _sans,
    scaffoldBackgroundColor: tokens.surface,
    canvasColor: tokens.surface,
    dividerColor: tokens.line,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    textTheme: text,
    iconTheme: IconThemeData(color: tokens.ink),
    extensions: [tokens],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: tokens.surface,
      foregroundColor: tokens.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 20,
      toolbarHeight: 60,
      titleTextStyle: text.headlineSmall,
      iconTheme: IconThemeData(color: tokens.ink),
      actionsIconTheme: IconThemeData(color: tokens.ink),
    ),
    cardTheme: CardThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.surface),
    ),
    dividerTheme: DividerThemeData(color: tokens.line, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.surfaceRaised,
      hintStyle: text.bodyMedium?.copyWith(color: tokens.muted),
      prefixIconColor: tokens.muted,
      suffixIconColor: tokens.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: TianlaiRadii.control,
        borderSide: BorderSide(color: tokens.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: TianlaiRadii.control,
        borderSide: BorderSide(color: tokens.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: TianlaiRadii.control,
        borderSide: BorderSide(color: tokens.accent, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: TianlaiRadii.control,
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: TianlaiRadii.control,
        borderSide: BorderSide(color: scheme.error, width: 1.4),
      ),
      errorStyle: text.bodySmall?.copyWith(color: scheme.error),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
        textStyle: text.labelLarge,
        backgroundColor: tokens.accent,
        foregroundColor: tokens.onAccent,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: BorderSide(color: tokens.line),
        shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
        foregroundColor: tokens.ink,
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.small),
        foregroundColor: tokens.accentText,
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: tokens.ink,
        disabledForegroundColor: tokens.muted.withValues(alpha: .42),
        shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: tokens.accent,
      foregroundColor: tokens.onAccent,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.surface),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: tokens.surfaceRaised,
      selectedColor: tokens.accentSoft,
      disabledColor: tokens.surfaceSunken,
      side: BorderSide(color: tokens.line),
      shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.small),
      labelStyle: text.labelMedium!,
      secondaryLabelStyle: text.labelMedium!.copyWith(color: tokens.accentText),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? tokens.onAccent
            : tokens.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? tokens.accent
            : tokens.surfaceSunken,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : tokens.line,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: tokens.accent),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 62,
      indicatorColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          fontSize: 11,
          letterSpacing: .2,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? tokens.ink
              : tokens.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          size: 23,
          color: states.contains(WidgetState.selected)
              ? tokens.ink
              : tokens.muted,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: tokens.surfaceRaised,
      indicatorColor: tokens.accentSoft,
      selectedIconTheme: IconThemeData(color: tokens.accentText),
      unselectedIconTheme: IconThemeData(color: tokens.muted),
      selectedLabelTextStyle: text.labelMedium?.copyWith(
        color: tokens.accentText,
      ),
      unselectedLabelTextStyle: text.labelMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: tokens.surfaceRaised,
      showDragHandle: true,
      dragHandleColor: tokens.line,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.page),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      textStyle: text.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: TianlaiRadii.control,
        side: BorderSide(color: tokens.line),
      ),
    ),
    // 浮动提示用二级表面 + 正文色，不做 ink 反色块：暗色下反色会闪成白底。
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tokens.surfaceRaised,
      contentTextStyle: text.bodyMedium?.copyWith(color: tokens.ink),
      actionTextColor: tokens.accentText,
      shape: RoundedRectangleBorder(
        borderRadius: TianlaiRadii.control,
        side: BorderSide(color: tokens.line),
      ),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
  );
}

class TianlaiPage extends StatelessWidget {
  const TianlaiPage({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.tianlai.surface,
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
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    return Container(
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        borderRadius: TianlaiRadii.surface,
        border: Border.fromBorderSide(BorderSide(color: tokens.line)),
      ),
      child: child,
    );
  }
}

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
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
      ..._optionalWidget(action),
    ],
  );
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

void showFailure(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('未能完成：$error'),
      duration: const Duration(seconds: 7),
    ),
  );
}

class LoadFailure extends StatelessWidget {
  const LoadFailure({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: TianlaiSurface(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              color: context.tianlai.muted,
              size: 32,
            ),
            const SizedBox(height: 14),
            Text('暂时无法读取', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            TextButton(onPressed: onRetry, child: const Text('重新读取')),
          ],
        ),
      ),
    ),
  );
}
