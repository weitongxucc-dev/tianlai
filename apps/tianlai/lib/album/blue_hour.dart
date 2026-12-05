import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';

const _lightTop = Color(0xffdae2fc);
const _lightSurface = Color(0xfff1f3ff);
const _lightDusk = Color(0xffd7c3d3);
const _lightPrimary = Color(0xff1e2a5a);
const _lightPrimaryContainer = Color(0xff3e5a9a);
const _lightRaised = Color(0xeaffffff);
const _lightSunken = Color(0xffdae2fc);
const _lightInk = Color(0xff131b2e);
const _lightMuted = Color(0xff45464f);
const _lightLine = Color(0xffc6c5d0);

const _darkTop = Color(0xff1e2a5a);
const _darkSurface = Color(0xff0a1325);
const _darkDusk = Color(0xff060e20);
const _darkPrimary = Color(0xffb8c4fe);
const _darkPrimaryContainer = Color(0xff1e2a5a);
const _darkRaised = Color(0xff131b2e);
const _darkSunken = Color(0xff060e20);
const _darkInk = Color(0xffdae2fc);
const _darkMuted = Color(0xffc6c5d0);
const _darkLine = Color(0xff45464f);

TianlaiThemeTokens albumBlueHourTokens({bool dark = false}) => dark
    ? const TianlaiThemeTokens(
        surface: _darkSurface,
        surfaceRaised: _darkRaised,
        surfaceSunken: _darkSunken,
        ink: _darkInk,
        muted: _darkMuted,
        line: _darkLine,
        accent: _darkPrimary,
        accentSoft: _darkPrimaryContainer,
        accentText: _darkPrimary,
        onAccent: _darkSurface,
        memory: _lightPrimaryContainer,
        signal: _darkPrimary,
        signalSoft: _darkPrimaryContainer,
        player: _darkDusk,
        playerText: _darkInk,
      )
    : const TianlaiThemeTokens(
        surface: _lightSurface,
        surfaceRaised: _lightRaised,
        surfaceSunken: _lightSunken,
        ink: _lightInk,
        muted: _lightMuted,
        line: _lightLine,
        accent: _lightPrimary,
        accentSoft: Color(0xffd9e2ff),
        accentText: _lightPrimary,
        onAccent: _lightSurface,
        memory: _lightPrimaryContainer,
        signal: _lightPrimaryContainer,
        signalSoft: Color(0xffd9e2ff),
        player: Color(0xff0a1325),
        playerText: _lightSurface,
      );

class _BlueHourPageTransitionsBuilder extends PageTransitionsBuilder {
  const _BlueHourPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
      child: child,
    );
  }
}

ThemeData albumBlueHourTheme(ThemeData base, {bool dark = false}) {
  final tokens = albumBlueHourTokens(dark: dark);
  final text = base.textTheme.apply(
    fontFamily: 'Noto Sans SC',
    bodyColor: tokens.ink,
    displayColor: tokens.ink,
  );
  final scheme = base.colorScheme.copyWith(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: tokens.accent,
    onPrimary: tokens.onAccent,
    primaryContainer: tokens.accentSoft,
    onPrimaryContainer: tokens.accentText,
    secondary: tokens.memory,
    onSecondary: tokens.surface,
    secondaryContainer: tokens.signalSoft,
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
  );
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  return base.copyWith(
    brightness: dark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    colorScheme: scheme,
    textTheme: text,
    extensions: [tokens],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: _BlueHourPageTransitionsBuilder()},
    ),
    dividerTheme: DividerThemeData(color: tokens.line, thickness: 1, space: 1),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: tokens.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
      ),
      iconTheme: IconThemeData(color: tokens.ink),
      actionsIconTheme: IconThemeData(color: tokens.ink),
    ),
    cardTheme: CardThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tokens.line.withValues(alpha: .72)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        backgroundColor: tokens.accent,
        foregroundColor: tokens.onAccent,
        shape: controlShape,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        foregroundColor: tokens.ink,
        side: BorderSide(color: tokens.line),
        shape: controlShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        foregroundColor: tokens.accentText,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: tokens.ink,
        disabledForegroundColor: tokens.muted.withValues(alpha: .45),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: tokens.accent,
      foregroundColor: tokens.onAccent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: false,
      hintStyle: text.bodyMedium?.copyWith(color: tokens.muted),
      prefixIconColor: tokens.muted,
      suffixIconColor: tokens.muted,
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.line),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: tokens.accent, width: 1.5),
      ),
      errorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tokens.surfaceRaised,
      modalBackgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: tokens.line,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: tokens.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      textStyle: text.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: tokens.line),
      ),
    ),
  );
}

Widget albumBlueHourPage(
  BuildContext context,
  Widget child, {
  bool dark = false,
}) {
  final colors = dark
      ? const [_darkTop, _darkSurface, _darkDusk]
      : const [_lightTop, _lightSurface, _lightDusk];
  return AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: dark
          ? Brightness.light
          : Brightness.dark,
    ),
    child: Theme(
      data: albumBlueHourTheme(Theme.of(context), dark: dark),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
            stops: const [0, .48, 1],
          ),
        ),
        child: child,
      ),
    ),
  );
}
