import 'package:flutter/material.dart';

const ink = Color(0xff152232);
const muted = Color(0xff607188);
const blue = Color(0xff2064ed);
const paleBlue = Color(0xffeef4ff);
const line = Color(0xffe4eaf2);

ThemeData buildTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: blue,
    primary: blue,
    surface: Colors.white,
  ),
  scaffoldBackgroundColor: Colors.white,
  dividerColor: line,
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.white,
    foregroundColor: ink,
    surfaceTintColor: Colors.transparent,
    centerTitle: false,
  ),
  textTheme: const TextTheme(
    headlineLarge: TextStyle(
      fontSize: 30,
      height: 1.3,
      color: ink,
      fontWeight: FontWeight.w500,
    ),
    headlineSmall: TextStyle(
      fontSize: 24,
      height: 1.4,
      color: ink,
      fontWeight: FontWeight.w500,
    ),
    titleLarge: TextStyle(
      fontSize: 21,
      height: 1.4,
      color: ink,
      fontWeight: FontWeight.w500,
    ),
    bodyLarge: TextStyle(fontSize: 16, height: 1.9, color: ink),
    bodyMedium: TextStyle(fontSize: 14, height: 1.7, color: ink),
    bodySmall: TextStyle(fontSize: 12, height: 1.6, color: muted),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: const Color(0xfff0f4f9),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide.none,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: Colors.white,
    indicatorColor: paleBlue,
    surfaceTintColor: Colors.transparent,
  ),
);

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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: muted, size: 36),
          const SizedBox(height: 16),
          Text('暂时无法读取\n$error', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          TextButton(onPressed: onRetry, child: const Text('重新读取')),
        ],
      ),
    ),
  );
}
