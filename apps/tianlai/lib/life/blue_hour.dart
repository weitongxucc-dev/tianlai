import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';

const _top = Color(0xffdae2fc);
const _surface = Color(0xfff1f3ff);
const _dusk = Color(0xffd7c3d3);
const _primary = Color(0xff1e2a5a);
const _primaryContainer = Color(0xff3e5a9a);
const _raised = Color(0xeaffffff);
const _sunken = Color(0xffdae2fc);
const _ink = Color(0xff131b2e);
const _muted = Color(0xff45464f);
const _line = Color(0xffc6c5d0);

const _tokens = TianlaiThemeTokens(
  surface: _surface,
  surfaceRaised: _raised,
  surfaceSunken: _sunken,
  ink: _ink,
  muted: _muted,
  line: _line,
  accent: _primary,
  accentSoft: Color(0xffd9e2ff),
  accentText: _primary,
  onAccent: _surface,
  memory: _primaryContainer,
  signal: _primaryContainer,
  signalSoft: Color(0xffd9e2ff),
  player: Color(0xff0a1325),
  playerText: _surface,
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

ThemeData lifeBlueHourTheme(ThemeData base) {
  final text = base.textTheme.apply(
    fontFamily: 'Noto Sans SC',
    bodyColor: _ink,
    displayColor: _ink,
  );
  final scheme = base.colorScheme.copyWith(
    brightness: Brightness.light,
    primary: _primary,
    onPrimary: _surface,
    primaryContainer: const Color(0xffd9e2ff),
    onPrimaryContainer: _primary,
    secondary: _primaryContainer,
    onSecondary: _surface,
    surface: _surface,
    onSurface: _ink,
    surfaceContainerLowest: _surface,
    surfaceContainerLow: _surface,
    surfaceContainer: _sunken,
    surfaceContainerHigh: _raised,
    surfaceContainerHighest: _raised,
    onSurfaceVariant: _muted,
    outline: _line,
    outlineVariant: _line,
  );
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  return base.copyWith(
    brightness: Brightness.light,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    colorScheme: scheme,
    textTheme: text,
    extensions: const [_tokens],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: _BlueHourPageTransitionsBuilder()},
    ),
    dividerTheme: const DividerThemeData(color: _line, thickness: 1, space: 1),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: _ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      iconTheme: const IconThemeData(color: _ink),
      actionsIconTheme: const IconThemeData(color: _ink),
    ),
    cardTheme: CardThemeData(
      color: _raised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: _line.withValues(alpha: .72)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        backgroundColor: _primary,
        foregroundColor: _surface,
        shape: controlShape,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        foregroundColor: _ink,
        side: const BorderSide(color: _line),
        shape: controlShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        foregroundColor: _primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: _ink,
        disabledForegroundColor: _muted.withValues(alpha: .45),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: false,
      hintStyle: text.bodyMedium?.copyWith(color: _muted),
      prefixIconColor: _muted,
      suffixIconColor: _muted,
      enabledBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _line),
      ),
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _primary, width: 1.5),
      ),
      errorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: _raised,
      modalBackgroundColor: _raised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: _line,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: _raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: _raised,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      textStyle: text.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _line),
      ),
    ),
  );
}

Widget lifeBlueHourPage(BuildContext context, Widget child) =>
    AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: lifeBlueHourTheme(Theme.of(context)),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_top, _surface, _dusk],
              stops: [0, .48, 1],
            ),
          ),
          child: child,
        ),
      ),
    );
