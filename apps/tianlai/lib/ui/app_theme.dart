import 'package:flutter/material.dart';

const _serif = 'Noto Serif SC';
const _sans = 'Noto Sans SC';
const _mono = 'JetBrains Mono';

// 浅色 token 表内部使用的值（页面请用 context.tianlai）。
const paper = Color(0xfffaf9f6);
const paperRaised = Color(0xffffffff);
const paperSunken = Color(0xfff1efea);
const inkColor = Color(0xff141413);
const mutedColor = Color(0xff6e6d68);
const lineColor = Color(0xffe6e3dc);

// 旧代码仍在直接引用这三个名字；保留别名，新代码统一用 context.tianlai。
const ink = inkColor;
const muted = mutedColor;
const line = lineColor;
const sealRed = Color(0xffa83222);
const playerBlack = Color(0xff121110);
const playerPaper = Color(0xffe9e3d6);

abstract final class TianlaiSpacing {
  static const page = 24.0;

  /// 正文栏的起点：比页面边距再缩进 4dp，形成书页的订口。
  static const column = 28.0;
  static const compactPage = 18.0;
  static const section = 34.0;
  static const item = 16.0;
  static const tight = 8.0;
}

abstract final class TianlaiRadii {
  static const page = BorderRadius.all(Radius.circular(16));
  static const surface = BorderRadius.all(Radius.circular(16));
  static const control = BorderRadius.all(Radius.circular(999));
  static const small = BorderRadius.all(Radius.circular(8));
}

/// 不再使用阴影。保留空表是为了让旧调用点继续编译，新增代码不要再用。
abstract final class TianlaiElevation {
  static const card = <BoxShadow>[];
  static const floating = <BoxShadow>[];
}

abstract final class TianlaiMotion {
  static const standard = Duration(milliseconds: 180);
  static const emphasized = Duration(milliseconds: 320);
  static const curve = Curves.easeOutCubic;
}

Duration tianlaiMotionDuration(
  BuildContext context, {
  Duration duration = TianlaiMotion.standard,
}) => MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

/// 语义颜色 token。
///
/// 纸、墨、印泥三层：`surface` 是纸，`ink` 是墨，`line` 是铅字行的细线。
/// `surfaceRaised` 只给弹层和输入用，颜色比纸更亮一点，靠亮度差而不是阴影
/// 离开页面。`accent` 是印泥红，只用于当前状态和破坏性确认。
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

  /// 纸面底色。
  final Color surface;

  /// 弹层与输入：比纸略亮，靠这一点亮度差浮起。
  final Color surfaceRaised;

  /// 凹陷层：图片占位、进度槽。
  final Color surfaceSunken;

  /// 墨色正文。
  final Color ink;

  /// 次要文字：日期、单位、说明。
  final Color muted;

  /// 细线与分隔。
  final Color line;

  /// 印泥红：当前状态、播放指针、破坏性确认。
  final Color accent;

  /// 极淡的红色纸底，只用于需要被看见的一小块提示。
  final Color accentSoft;

  /// 浅纸上的红色文字，比 [accent] 略深以保证对比度。
  final Color accentText;

  /// 红色填充上的前景。
  final Color onAccent;

  /// 相册记忆标签。
  final Color memory;

  /// 系统状态（同步、网络、离线）。
  final Color signal;

  /// 系统状态的淡底。
  final Color signalSoft;

  /// 播放器沉浸背景：偏暖的近黑，不是冷黑。
  final Color player;

  /// 播放器前景。
  final Color playerText;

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

/// 按亮度取语义 token。浅色是书的纸面，暗色是播放器与内嵌记录面板。
TianlaiThemeTokens tokensFor(Brightness brightness) {
  if (brightness == Brightness.dark) {
    return const TianlaiThemeTokens(
      surface: Color(0xff1a1815),
      surfaceRaised: Color(0xff24211d),
      surfaceSunken: Color(0xff100f0d),
      ink: Color(0xffe9e3d6),
      muted: Color(0xff9c948a),
      line: Color(0xff2e2a25),
      accent: Color(0xffd2684c),
      accentSoft: Color(0xff3a1f18),
      accentText: Color(0xffe08a72),
      onAccent: Color(0xff121110),
      memory: Color(0xffc98a76),
      signal: Color(0xff9aacbe),
      signalSoft: Color(0xff1c242c),
      player: Color(0xff0b0a09),
      playerText: playerPaper,
    );
  }
  return const TianlaiThemeTokens(
    surface: paper,
    surfaceRaised: paperRaised,
    surfaceSunken: paperSunken,
    ink: inkColor,
    muted: mutedColor,
    line: lineColor,
    accent: sealRed,
    accentSoft: Color(0xfffbece9),
    accentText: Color(0xffa83222),
    onAccent: paperRaised,
    memory: Color(0xff8e4a38),
    signal: Color(0xff465869),
    signalSoft: Color(0xffebf0f4),
    player: playerBlack,
    playerText: playerPaper,
  );
}

extension TianlaiThemeAccess on BuildContext {
  TianlaiThemeTokens get tianlai => TianlaiThemeTokens.of(this);
}

/// 等宽数字：日期、时长、序号用这一档，读起来像印刷页码。
TextStyle numerals(TextStyle style, {bool tabular = true}) => style.copyWith(
  fontFamily: _mono,
  fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
);

TextTheme _textTheme(TianlaiThemeTokens tokens) {
  return TextTheme(
    displayLarge: TextStyle(
      fontFamily: _serif,
      fontSize: 36,
      height: 1.16,
      letterSpacing: .4,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    headlineLarge: TextStyle(
      fontFamily: _serif,
      fontSize: 28,
      height: 1.22,
      letterSpacing: .2,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    headlineSmall: TextStyle(
      fontFamily: _serif,
      fontSize: 22,
      height: 1.32,
      letterSpacing: .2,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    titleLarge: TextStyle(
      fontFamily: _serif,
      fontSize: 19,
      height: 1.5,
      letterSpacing: .1,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: TextStyle(
      fontFamily: _serif,
      fontSize: 16.5,
      height: 1.55,
      letterSpacing: .1,
      color: tokens.ink,
      fontWeight: FontWeight.w500,
    ),
    bodyLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 15,
      height: 26 / 15,
      letterSpacing: .1,
      color: tokens.ink,
      fontWeight: FontWeight.w400,
    ),
    bodyMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 23 / 14,
      letterSpacing: .1,
      color: tokens.ink,
      fontWeight: FontWeight.w400,
    ),
    // 辅助信息与界面标签回到无衬线，避免小字号宋体发虚。
    bodySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.55,
      letterSpacing: .2,
      color: tokens.muted,
      fontWeight: FontWeight.w400,
    ),
    labelLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 13.5,
      height: 1.2,
      letterSpacing: .6,
      color: tokens.ink,
      fontWeight: FontWeight.w500,
    ),
    labelMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 11.5,
      height: 1.2,
      letterSpacing: .8,
      color: tokens.muted,
      fontWeight: FontWeight.w400,
    ),
    labelSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 10.5,
      height: 1.2,
      letterSpacing: 1.2,
      color: tokens.muted,
      fontWeight: FontWeight.w400,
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
    secondary: tokens.memory,
    onSecondary: tokens.surface,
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

/// 应用主题。默认是纸面；播放器路由显式传入暗色。
ThemeData buildTheme({Brightness brightness = Brightness.light}) {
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
    // 保留系统水波纹作为“点到了”的反馈；纸面质感靠排版，不靠取消反馈。
    splashFactory: InkSparkle.splashFactory,
    highlightColor: Colors.transparent,
    visualDensity: VisualDensity.standard,
    textTheme: text,
    iconTheme: IconThemeData(color: tokens.ink, size: 22),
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
      titleSpacing: 24,
      toolbarHeight: 56,
      titleTextStyle: text.headlineSmall,
      iconTheme: IconThemeData(color: tokens.ink),
      actionsIconTheme: IconThemeData(color: tokens.ink),
    ),
    cardTheme: CardThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: TianlaiRadii.page,
        side: BorderSide(color: tokens.line),
      ),
    ),
    dividerTheme: DividerThemeData(color: tokens.line, thickness: 1, space: 1),
    // 输入是纸上一行字，不是灰色方块。
    inputDecorationTheme: InputDecorationTheme(
      filled: false,
      isDense: true,
      hintStyle: text.bodyMedium?.copyWith(color: tokens.muted),
      prefixIconColor: tokens.muted,
      suffixIconColor: tokens.muted,
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
      border: UnderlineInputBorder(borderSide: BorderSide(color: tokens.line)),
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.line),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.ink, width: 1.2),
      ),
      errorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: scheme.error, width: 1.2),
      ),
      errorStyle: text.bodySmall?.copyWith(color: scheme.error),
    ),
    // 主操作是墨色印章式填充；红色留给真正的“盖章”状态。
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
        textStyle: text.labelLarge,
        backgroundColor: tokens.ink,
        foregroundColor: tokens.surface,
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.small),
        foregroundColor: tokens.ink,
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: tokens.ink,
        disabledForegroundColor: tokens.muted.withValues(alpha: .4),
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.small),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: tokens.ink,
      foregroundColor: tokens.surface,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.small),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: tokens.surfaceSunken,
      selectedColor: tokens.ink,
      disabledColor: Colors.transparent,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: text.labelLarge,
      secondaryLabelStyle: text.labelLarge?.copyWith(
        color: tokens.surfaceRaised,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      showCheckmark: false,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? tokens.surface
            : tokens.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? tokens.ink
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
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 62,
      indicatorColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          fontSize: 11,
          letterSpacing: .8,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
          color: states.contains(WidgetState.selected)
              ? tokens.ink
              : tokens.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? tokens.ink
              : tokens.muted,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: tokens.surface,
      indicatorColor: Colors.transparent,
      selectedIconTheme: IconThemeData(color: tokens.ink),
      unselectedIconTheme: IconThemeData(color: tokens.muted),
      selectedLabelTextStyle: text.labelLarge?.copyWith(color: tokens.ink),
      unselectedLabelTextStyle: text.labelMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: tokens.surfaceRaised,
      showDragHandle: true,
      dragHandleColor: tokens.line,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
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
      elevation: 0,
      textStyle: text.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: tokens.line),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tokens.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: tokens.surface),
      actionTextColor: tokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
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
  Widget build(BuildContext context) => Container(
    padding: padding ?? const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.tianlai.surfaceRaised,
      borderRadius: TianlaiRadii.surface,
      border: Border.all(color: context.tianlai.line),
    ),
    child: child,
  );
}

/// 一条横向细线。书里的分隔靠它，不靠卡片边框。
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

/// 页面刊头：上方一行小字（栏目、日期），下方宋体大标题，再压一条细线。
class TianlaiPageHeader extends StatelessWidget {
  const TianlaiPageHeader({
    super.key,
    required this.overline,
    required this.title,
    this.trailing,
    this.rule = true,
  });

  final String overline;
  final String title;
  final Widget? trailing;
  final bool rule;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tianlai;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TianlaiSpacing.page,
        10,
        TianlaiSpacing.page - 8,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  overline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(color: tokens.muted),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 6),
          Text(title, style: text.headlineLarge),
          if (rule) ...[
            const SizedBox(height: 14),
            Container(height: 1, color: tokens.line),
          ],
        ],
      ),
    );
  }
}

/// 小节标题：一行宋体标题 + 右侧计数，下面一条更淡的细线。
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
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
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
        const SizedBox(height: 10),
        Container(height: 1, color: tokens.line),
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

/// 书页式日期：月/日两个数字 + 小字年份，给记录列表的左侧页边用。
String shortDate(DateTime date) {
  final value = date.toLocal();
  return '${value.month}月${value.day}日';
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
          Text('$error', style: text.bodyMedium?.copyWith(color: tokens.muted)),
          const SizedBox(height: 20),
          TextButton(onPressed: onRetry, child: const Text('重新读取')),
        ],
      ),
    );
  }
}
