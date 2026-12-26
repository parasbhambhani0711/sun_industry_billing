import 'package:flutter/material.dart';

/// Shared theme mode controller (defaults to crisp shop-ready Light Mode).
final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier<ThemeMode>(
  ThemeMode.light,
);

void toggleThemeMode() {
  themeModeNotifier.value = themeModeNotifier.value == ThemeMode.light
      ? ThemeMode.dark
      : ThemeMode.light;
}

class AppColors {
  // Brand core — strictly crimson red & solar orange (no loud yellow)
  static const Color crimson = Color(0xFFC62828);
  static const Color vermilion = Color(0xFFDF3412);
  static const Color solarOrange = Color(0xFFF45D01);
  static const Color emberOrange = Color(0xFFFF7024);
  static const Color deepRust = Color(0xFF9E2A0B);

  // Light neutrals
  static const Color lightBg = Color(0xFFFAF7F5);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightTint = Color(0xFFFDEEE8);
  static const Color lightBorder = Color(0xFFEAE0DC);
  static const Color charcoal = Color(0xFF1C1B1B);
  static const Color mutedLight = Color(0xFF665E5B);

  // Dark neutrals
  static const Color darkBg = Color(0xFF111010);
  static const Color darkSurface = Color(0xFF1A1818);
  static const Color darkSurfaceHigh = Color(0xFF242121);
  static const Color darkTint = Color(0xFF3A1E16);
  static const Color darkBorder = Color(0xFF332C2B);
  static const Color offWhite = Color(0xFFF7F3F1);
  static const Color mutedDark = Color(0xFFACA3A0);

  // Shared gradients
  static const LinearGradient brandGradient = LinearGradient(
    colors: [crimson, vermilion, solarOrange],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient accentBadgeGradient = LinearGradient(
    colors: [vermilion, solarOrange],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

class AppTheme {
  /// Tabular digits keep invoice amounts & GST columns aligned vertically.
  static TextStyle moneyStyle(
    BuildContext context, {
    bool bold = false,
    double? fontSize,
    Color? color,
  }) {
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    return base.copyWith(
      fontSize: fontSize,
      color: color,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static ThemeData get lightTheme {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.vermilion,
      onPrimary: Colors.white,
      primaryContainer: AppColors.lightTint,
      onPrimaryContainer: AppColors.deepRust,
      secondary: AppColors.solarOrange,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFFCE6DB),
      onSecondaryContainer: AppColors.deepRust,
      tertiary: AppColors.crimson,
      onTertiary: Colors.white,
      error: Color(0xFFB3261E),
      onError: Colors.white,
      errorContainer: Color(0xFFFCE8E6),
      onErrorContainer: Color(0xFF8C1D18),
      surface: AppColors.lightSurface,
      onSurface: AppColors.charcoal,
      onSurfaceVariant: AppColors.mutedLight,
      surfaceContainerLowest: AppColors.lightSurface,
      surfaceContainerLow: Color(0xFFFCF9F7),
      surfaceContainer: Color(0xFFF6F1EE),
      surfaceContainerHigh: Color(0xFFF0E9E5),
      surfaceContainerHighest: Color(0xFFE9E0DC),
      outline: Color(0xFFD5C8C3),
      outlineVariant: AppColors.lightBorder,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBg: AppColors.lightBg,
      border: AppColors.lightBorder,
      navBg: AppColors.lightSurface,
      indicator: AppColors.lightTint,
      selectedFg: AppColors.vermilion,
      unselectedFg: AppColors.mutedLight,
    );
  }

  static ThemeData get darkTheme {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.emberOrange,
      onPrimary: Color(0xFF1A0904),
      primaryContainer: AppColors.darkTint,
      onPrimaryContainer: Color(0xFFFFD6C6),
      secondary: Color(0xFFEF5350),
      onSecondary: Color(0xFF1F0606),
      secondaryContainer: Color(0xFF3E1919),
      onSecondaryContainer: Color(0xFFFFDAD6),
      tertiary: AppColors.solarOrange,
      onTertiary: Colors.white,
      error: Color(0xFFFF6B6B),
      onError: Color(0xFF2B0707),
      errorContainer: Color(0xFF4A1816),
      onErrorContainer: Color(0xFFFFDAD6),
      surface: AppColors.darkSurface,
      onSurface: AppColors.offWhite,
      onSurfaceVariant: AppColors.mutedDark,
      surfaceContainerLowest: AppColors.darkBg,
      surfaceContainerLow: AppColors.darkSurface,
      surfaceContainer: Color(0xFF1F1C1C),
      surfaceContainerHigh: AppColors.darkSurfaceHigh,
      surfaceContainerHighest: Color(0xFF2E2A2A),
      outline: Color(0xFF4A403E),
      outlineVariant: AppColors.darkBorder,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBg: AppColors.darkBg,
      border: AppColors.darkBorder,
      navBg: AppColors.darkSurface,
      indicator: AppColors.darkTint,
      selectedFg: AppColors.emberOrange,
      unselectedFg: AppColors.mutedDark,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required Color border,
    required Color navBg,
    required Color indicator,
    required Color selectedFg,
    required Color unselectedFg,
  }) {
    final shape12 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    final shape14 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        shape: Border(bottom: BorderSide(color: border, width: 1)),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        shape: shape14.copyWith(side: BorderSide(color: border, width: 1)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.vermilion,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: shape12,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: shape12,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.vermilion,
        foregroundColor: Colors.white,
        shape: shape14,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainer,
        selectedColor: indicator,
        side: BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        labelStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: navBg,
        indicatorColor: indicator,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        selectedIconTheme: IconThemeData(color: selectedFg, size: 22),
        unselectedIconTheme: IconThemeData(color: unselectedFg, size: 22),
        selectedLabelTextStyle: TextStyle(
          color: selectedFg,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: unselectedFg,
          fontWeight: FontWeight.w500,
          fontSize: 13,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navBg,
        indicatorColor: indicator,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        surfaceTintColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? selectedFg
                : unselectedFg,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? selectedFg
                : unselectedFg,
          ),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(indicator),
        headingTextStyle: TextStyle(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
        dataRowMinHeight: 42,
        dataRowMaxHeight: 48,
        dividerThickness: 0.8,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
