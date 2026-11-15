import 'package:flutter/material.dart';

/// Shared visual language for the Tianlai app.
///
/// Keep screen-specific composition in the screen that owns it. Reusable
/// colour, type, surface and interaction decisions belong here so Music,
/// Records and Album cannot drift into separate products.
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
  static const page = 24.0;
  static const compactPage = 20.0;
  static const section = 24.0;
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

@immutable
class TianlaiThemeTokens extends ThemeExtension<TianlaiThemeTokens> {
  const TianlaiThemeTokens({
    required this.surface,
    required this.surfaceRaised,
    required this.ink,
    required this.muted,
    required this.line,
    required this.signal,
    required this.signalSoft,
    required this.memory,
    required this.player,
    required this.playerText,
  });

  final Color surface;
  final Color surfaceRaised;
  final Color ink;
  final Color muted;
  final Color line;
  final Color signal;
  final Color signalSoft;
  final Color memory;
  final Color player;
  final Color playerText;

  @override
  TianlaiThemeTokens copyWith({
    Color? surface,
    Color? surfaceRaised,
    Color? ink,
    Color? muted,
    Color? line,
    Color? signal,
    Color? signalSoft,
    Color? memory,
    Color? player,
    Color? playerText,
  }) => TianlaiThemeTokens(
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    line: line ?? this.line,
    signal: signal ?? this.signal,
    signalSoft: signalSoft ?? this.signalSoft,
    memory: memory ?? this.memory,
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
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      line: Color.lerp(line, other.line, t)!,
      signal: Color.lerp(signal, other.signal, t)!,
      signalSoft: Color.lerp(signalSoft, other.signalSoft, t)!,
      memory: Color.lerp(memory, other.memory, t)!,
      player: Color.lerp(player, other.player, t)!,
      playerText: Color.lerp(playerText, other.playerText, t)!,
    );
  }
}

TianlaiThemeTokens _tokensFor(Brightness brightness) {
  if (brightness == Brightness.dark) {
    return const TianlaiThemeTokens(
      surface: Color(0xff0e141d),
      surfaceRaised: Color(0xff171f2b),
      ink: Color(0xfff5f7fc),
      muted: Color(0xffaeb8c8),
      line: Color(0xff2a3442),
      signal: Color(0xffa9bbff),
      signalSoft: Color(0xff24365f),
      memory: Color(0xffe39a8a),
      player: Color(0xff080d14),
      playerText: Color(0xfff5f7fc),
    );
  }
  return const TianlaiThemeTokens(
    surface: appSurface,
    surfaceRaised: raisedSurface,
    ink: ink,
    muted: muted,
    line: line,
    signal: blue,
    signalSoft: paleBlue,
    memory: memory,
    player: player,
    playerText: playerText,
  );
}

TextTheme _textTheme(TianlaiThemeTokens tokens) {
  return TextTheme(
    displayLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 34,
      height: 1.12,
      letterSpacing: -.6,
      color: tokens.ink,
      fontWeight: FontWeight.w700,
    ),
    headlineLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 30,
      height: 1.18,
      letterSpacing: -.35,
      color: tokens.ink,
      fontWeight: FontWeight.w700,
    ),
    headlineSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 24,
      height: 1.28,
      letterSpacing: -.15,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    titleLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 20,
      height: 1.35,
      letterSpacing: -.08,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 1.4,
      letterSpacing: .05,
      color: tokens.ink,
      fontWeight: FontWeight.w600,
    ),
    bodyLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 1.65,
      color: tokens.ink,
      fontWeight: FontWeight.w400,
    ),
    bodyMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 1.55,
      color: tokens.ink,
      fontWeight: FontWeight.w400,
    ),
    bodySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.45,
      letterSpacing: .08,
      color: tokens.muted,
      fontWeight: FontWeight.w500,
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
      letterSpacing: .15,
      color: tokens.muted,
      fontWeight: FontWeight.w600,
    ),
  );
}

ThemeData buildTheme({Brightness brightness = Brightness.light}) {
  final tokens = _tokensFor(brightness);
  final text = _textTheme(tokens);
  final scheme = ColorScheme.fromSeed(
    seedColor: tokens.signal,
    brightness: brightness,
    primary: tokens.signal,
    surface: tokens.surface,
    onSurface: tokens.ink,
    outline: tokens.line,
    outlineVariant: tokens.line,
    surfaceTint: Colors.transparent,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    fontFamily: _sans,
    scaffoldBackgroundColor: tokens.surface,
    dividerColor: tokens.line,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    textTheme: text,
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
      toolbarHeight: 64,
    ),
    cardTheme: CardThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: TianlaiRadii.surface,
        side: BorderSide(color: tokens.line),
      ),
    ),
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
        borderSide: BorderSide(color: tokens.signal, width: 1.4),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
        textStyle: text.labelLarge,
        backgroundColor: tokens.signal,
        foregroundColor: scheme.onPrimary,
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
        foregroundColor: tokens.signal,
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
      backgroundColor: tokens.signal,
      foregroundColor: scheme.onPrimary,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.surface),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: tokens.surfaceRaised,
      selectedColor: tokens.signalSoft,
      disabledColor: tokens.surface,
      side: BorderSide(color: tokens.line),
      shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.small),
      labelStyle: text.labelMedium!,
      secondaryLabelStyle: text.labelMedium!,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: tokens.surfaceRaised.withValues(alpha: .94),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 76,
      indicatorColor: tokens.signalSoft,
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? tokens.signal
              : tokens.muted,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: tokens.surfaceRaised,
      indicatorColor: tokens.signalSoft,
      selectedIconTheme: IconThemeData(color: tokens.signal),
      unselectedIconTheme: IconThemeData(color: tokens.muted),
      selectedLabelTextStyle: text.labelMedium?.copyWith(color: tokens.signal),
      unselectedLabelTextStyle: text.labelMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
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
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tokens.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: tokens.surface),
      shape: RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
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
    color: Theme.of(context).scaffoldBackgroundColor,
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
    final tokens = Theme.of(context).extension<TianlaiThemeTokens>();
    return Container(
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens?.surfaceRaised ?? raisedSurface,
        borderRadius: TianlaiRadii.surface,
        border: Border.fromBorderSide(BorderSide(color: tokens?.line ?? line)),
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
              color: Theme.of(context).colorScheme.onSurfaceVariant,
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
