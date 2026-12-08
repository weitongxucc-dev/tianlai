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

const _recordsTokens = TianlaiThemeTokens(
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

ThemeData recordsBlueHourTheme(ThemeData base) {
  final text = base.textTheme.apply(
    fontFamily: 'Noto Sans SC',
    bodyColor: _ink,
    displayColor: _ink,
  );
  return base.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    colorScheme: base.colorScheme.copyWith(
      primary: _primary,
      onPrimary: _surface,
      primaryContainer: const Color(0xffd9e2ff),
      onPrimaryContainer: _primary,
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
    ),
    textTheme: text,
    extensions: const [_recordsTokens],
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
        side: BorderSide(color: _line.withValues(alpha: .7)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: _primary,
        foregroundColor: _surface,
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: _ink,
        side: const BorderSide(color: _line),
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: _primary,
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: _ink,
        disabledForegroundColor: _muted.withValues(alpha: .45),
        shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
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
        borderSide: BorderSide(color: _primary, width: 1.2),
      ),
      errorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: base.colorScheme.error),
      ),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: base.colorScheme.error, width: 1.2),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: _raised,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: _primary,
      headerForegroundColor: _surface,
      cancelButtonStyle: TextButton.styleFrom(foregroundColor: _muted),
      confirmButtonStyle: TextButton.styleFrom(foregroundColor: _primary),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: _raised,
      modalBackgroundColor: _raised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: _line,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: _raised,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: TianlaiRadii.control),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
    ),
  );
}

Widget recordsBlueHourPage(BuildContext context, Widget child) =>
    AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: recordsBlueHourTheme(Theme.of(context)),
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
