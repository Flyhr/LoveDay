import 'package:material_ui/material_ui.dart';

abstract final class LoveDayColors {
  static const purple = Color(0xFF7566D8);
  static const purpleStrong = Color(0xFF6A5BC8);
  static const warmWhite = Color(0xFFFAF7F2);
  static const ink = Color(0xFF2F2A35);
  static const mutedInk = Color(0xFF5C5566);
  static const fieldFill = Color(0xFFF2EDE6);
  static const outline = Color(0xFF8C8175);
  static const error = Color(0xFF9C3B31);
}

abstract final class LoveDayTheme {
  static ThemeData get light {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: LoveDayColors.purple,
            brightness: Brightness.light,
          ).copyWith(
            primary: LoveDayColors.purpleStrong,
            onPrimary: Colors.white,
            secondary: LoveDayColors.purple,
            onSecondary: Colors.white,
            surface: LoveDayColors.warmWhite,
            onSurface: LoveDayColors.ink,
            onSurfaceVariant: LoveDayColors.mutedInk,
            outline: LoveDayColors.outline,
            error: LoveDayColors.error,
            onError: Colors.white,
          ),
    );

    return base.copyWith(
      scaffoldBackgroundColor: LoveDayColors.warmWhite,
      appBarTheme: AppBarThemeData(
        backgroundColor: LoveDayColors.warmWhite,
        foregroundColor: LoveDayColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          color: LoveDayColors.ink,
          fontWeight: FontWeight.w600,
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: LoveDayColors.fieldFill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: const TextStyle(color: LoveDayColors.mutedInk),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LoveDayColors.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LoveDayColors.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: LoveDayColors.purpleStrong,
            width: 2,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LoveDayColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LoveDayColors.error, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: LoveDayColors.purpleStrong,
        ),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: LoveDayColors.ink,
        displayColor: LoveDayColors.ink,
      ),
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}
