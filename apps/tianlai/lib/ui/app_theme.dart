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

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: blue,
    brightness: Brightness.light,
    primary: blue,
    surface: appSurface,
    surfaceTint: Colors.transparent,
  );
  final text = const TextTheme(
    displayLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 34,
      height: 1.12,
      letterSpacing: -.6,
      color: ink,
      fontWeight: FontWeight.w700,
    ),
    headlineLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 30,
      height: 1.18,
      letterSpacing: -.35,
      color: ink,
      fontWeight: FontWeight.w700,
    ),
    headlineSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 24,
      height: 1.28,
      letterSpacing: -.15,
      color: ink,
      fontWeight: FontWeight.w600,
    ),
    titleLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 20,
      height: 1.35,
      letterSpacing: -.08,
      color: ink,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 1.4,
      letterSpacing: .05,
      color: ink,
      fontWeight: FontWeight.w600,
    ),
    bodyLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 1.65,
      color: ink,
      fontWeight: FontWeight.w400,
    ),
    bodyMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 1.55,
      color: ink,
      fontWeight: FontWeight.w400,
    ),
    bodySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.45,
      letterSpacing: .08,
      color: muted,
      fontWeight: FontWeight.w500,
    ),
    labelLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 1.2,
      letterSpacing: .1,
      color: ink,
      fontWeight: FontWeight.w600,
    ),
    labelMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 1.2,
      letterSpacing: .15,
      color: muted,
      fontWeight: FontWeight.w600,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: Brightness.light,
    fontFamily: _sans,
    scaffoldBackgroundColor: appSurface,
    dividerColor: line,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    textTheme: text,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: appSurface,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 20,
      toolbarHeight: 64,
    ),
    cardTheme: CardThemeData(
      color: raisedSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: raisedSurface,
      hintStyle: text.bodyMedium?.copyWith(color: muted),
      prefixIconColor: muted,
      suffixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: blue, width: 1.4),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: text.labelLarge,
        backgroundColor: blue,
        foregroundColor: Colors.white,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        foregroundColor: ink,
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        foregroundColor: blue,
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: ink,
        disabledForegroundColor: muted.withValues(alpha: .42),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: ink,
      foregroundColor: Colors.white,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: raisedSurface,
      selectedColor: paleBlue,
      disabledColor: appSurface,
      side: const BorderSide(color: line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: text.labelMedium!,
      secondaryLabelStyle: text.labelMedium!,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: raisedSurface.withValues(alpha: .94),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 76,
      indicatorColor: paleBlue,
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected) ? blue : muted,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: raisedSurface,
      indicatorColor: paleBlue,
      selectedIconTheme: const IconThemeData(color: blue),
      unselectedIconTheme: const IconThemeData(color: muted),
      selectedLabelTextStyle: text.labelMedium?.copyWith(color: blue),
      unselectedLabelTextStyle: text.labelMedium,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: raisedSurface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: raisedSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
    color: appSurface,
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
    padding: padding ?? const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: raisedSurface,
      borderRadius: BorderRadius.circular(18),
      border: const Border.fromBorderSide(BorderSide(color: line)),
    ),
    child: child,
  );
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
            const Icon(Icons.cloud_off_outlined, color: muted, size: 32),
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
