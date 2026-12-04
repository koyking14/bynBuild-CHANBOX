import 'package:flutter/material.dart';

import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChanboxApp());
}

class ChanboxApp extends StatelessWidget {
  const ChanboxApp({super.key});

  @override
  Widget build(BuildContext context) {
    const primary = Color(0xFF8B7CFF);
    return MaterialApp(
      title: 'CHANBOX',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primary,
          brightness: Brightness.dark,
          primary: primary,
          secondary: const Color(0xFF43D6C5),
          surface: const Color(0xFF121A29),
        ),
        scaffoldBackgroundColor: const Color(0xFF090D16),
        appBarTheme: const AppBarTheme(centerTitle: false, elevation: 0, scrolledUnderElevation: 0),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF1A2537),
          hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
          labelStyle: const TextStyle(color: Colors.white70),
          prefixIconColor: Colors.white54,
          contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: Colors.white.withValues(alpha: .04))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: const BorderSide(color: primary, width: 1.2)),
        ),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        )),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 46),
          side: BorderSide(color: Colors.white.withValues(alpha: .13)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        )),
        textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: const Color(0xFFB9B0FF))),
        navigationBarTheme: const NavigationBarThemeData(
          height: 68,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: const Color(0xFF1A2537),
          selectedColor: primary.withValues(alpha: .22),
          side: BorderSide(color: Colors.white.withValues(alpha: .05)),
          labelStyle: const TextStyle(fontSize: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF121A29),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          titleTextStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white),
          contentTextStyle: const TextStyle(color: Colors.white70, height: 1.5),
        ),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomeScreen(),
    );
  }
}
