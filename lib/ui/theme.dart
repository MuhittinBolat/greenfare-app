import 'package:flutter/material.dart';

/// Açık fildişi zemin, canlı yeşil. Koyu görünüm yalnız telefon koyu temadaysa gelir.
class Tone {
  static const good = Color(0xFF0B9F5B), fair = Color(0xFFC26A00), bad = Color(0xFFD9363E), unsure = Color(0xFF6A5AE0);

  /// Vardiya kartının zeminleri: üstünde beyaz yazı açık ve koyu görünümde okunur.
  static const cardOff = Color(0xFF1B6E8C), cardOn = Color(0xFF0A864D), cardWait = Color(0xFFB05A00);
  static Color verdict(String v) => switch (v) { 'good' => good, 'fair' => fair, 'bad' => bad, _ => unsure };
  static IconData icon(String v) => switch (v) { 'good' => Icons.check_circle, 'fair' => Icons.remove_circle, 'bad' => Icons.cancel, _ => Icons.help };
}

ThemeData theme(Brightness b) {
  final light = b == Brightness.light;
  final base = ColorScheme.fromSeed(seedColor: const Color(0xFF0B9F5B), brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.vibrant);
  final c = base.copyWith(
    surface: light ? const Color(0xFFFBF8F1) : const Color(0xFF14171A),
    surfaceContainerLow: light ? Colors.white : const Color(0xFF1D2126),
    surfaceContainerHighest: light ? const Color(0xFFF0EBDF) : const Color(0xFF2A2F36),
    onSurface: light ? const Color(0xFF17211B) : const Color(0xFFECEFF1),
    onSurfaceVariant: light ? const Color(0xFF55615A) : const Color(0xFFABB4BC),
    outlineVariant: light ? const Color(0xFFE6DFD0) : const Color(0xFF343A42),
    primary: light ? const Color(0xFF0A7D48) : const Color(0xFF35D08A),
    onPrimary: light ? Colors.white : const Color(0xFF00210F),
  );
  final t = ThemeData(colorScheme: c, useMaterial3: true, scaffoldBackgroundColor: c.surface);
  final f = t.textTheme.bodyMedium?.fontFamily;
  return t.copyWith(
    appBarTheme: AppBarTheme(backgroundColor: c.surface, surfaceTintColor: Colors.transparent, centerTitle: false, titleTextStyle: TextStyle(fontFamily: f, fontSize: 22, fontWeight: FontWeight.w700, color: c.onSurface)),
    cardTheme: CardThemeData(color: c.surfaceContainerLow, elevation: 0, margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.outlineVariant))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), textStyle: TextStyle(fontFamily: f, fontSize: 16, fontWeight: FontWeight.w700))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), side: BorderSide(color: c.outline), textStyle: TextStyle(fontFamily: f, fontSize: 16, fontWeight: FontWeight.w600))),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: c.surfaceContainerLow, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.outlineVariant))),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: c.surfaceContainerLow, indicatorColor: c.primary.withValues(alpha: .16), elevation: 0),
    chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), side: BorderSide(color: c.outlineVariant), backgroundColor: c.surfaceContainerLow, selectedColor: c.primary.withValues(alpha: .16), showCheckmark: false),
    listTileTheme: ListTileThemeData(iconColor: c.primary),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    // ignore: deprecated_member_use
    sliderTheme: const SliderThemeData(year2023: false),
  );
}
