import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  static const Color primary = Color(0xFF642923);
  static const Color darkTerracotta = Color(0xFF4E201C);
  static const Color gold = Color(0xFFE8B83F);
  static const Color cream = Color(0xFFFFF8ED);
  static const Color peach = Color(0xFFF1E0CB);
  static const Color softPeach = Color(0xFFFFF0DF);
  static const Color text = Color(0xFF3F2924);
  static const Color secondaryText = Color(0xFF79645A);
  static const Color border = Color(0xFFE5D2B8);
  static const Color surface = Colors.white;
  static const Color maroon = Color(0xFF642923);
  static const Color goldLight = Color(0xFFF4D887);

  static OutlineInputBorder _border(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );

  static ThemeData get lightTheme {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: primary,
      onPrimary: Colors.white,
      secondary: gold,
      onSecondary: darkTerracotta,
      error: Color(0xFFBA1A1A),
      onError: Colors.white,
      surface: cream,
      onSurface: text,
      outline: border,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: cream,
      fontFamily: 'Roboto',
      visualDensity: VisualDensity.standard,
      appBarTheme: const AppBarTheme(
        backgroundColor: primary,
        foregroundColor: gold,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: gold,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          fontFamily: 'Roboto',
        ),
        iconTheme: IconThemeData(color: gold),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 1,
        shadowColor: primary.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: border, width: 0.6),
        ),
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 0),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        hintStyle: const TextStyle(color: secondaryText, fontSize: 14, height: 1.2),
        labelStyle: const TextStyle(color: text, fontSize: 13, height: 1.2),
        floatingLabelStyle: const TextStyle(color: primary, fontSize: 12, height: 1.2),
        border: _border(border),
        enabledBorder: _border(border),
        focusedBorder: _border(gold, width: 1.8),
        errorBorder: _border(const Color(0xFFBA1A1A)),
        focusedErrorBorder: _border(const Color(0xFFBA1A1A), width: 1.5),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: gold,
          elevation: 0,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: gold,
          disabledBackgroundColor: border,
          disabledForegroundColor: secondaryText,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: const BorderSide(color: gold, width: 1.2),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(40, 40),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? primary : Colors.white),
        checkColor: WidgetStateProperty.all(gold),
        side: const BorderSide(color: border),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 0.8, space: 1),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: gold),
    );
  }
}
