import 'package:flutter/material.dart';

/// Design tokens mirrored from egdata.app (`../egdata/src/styles.css`).
///
/// The visual language pairs a cool navy-slate dark canvas (`#13151B`),
/// subtle translucent card surfaces (`#1B1D25`), `1px` crisp hairlines,
/// and a single electric cyan-blue brand spotlight (`#0A9DFF`).
class AppColors {
  AppColors._();

  // Core palette (egdata.app web tokens)
  static const Color background = Color(0xFF13151B); // hsl(224 18% 9%)
  static const Color foreground = Color(0xFFF0F1F5); // hsl(220 20% 95%)
  static const Color card = Color(0xFF1B1D25); // hsl(224 16% 12.5%)
  static const Color popover = Color(0xFF1A1C24); // hsl(224 16% 12%)
  static const Color muted = Color(0xFF23262F); // hsl(224 14% 16%)
  static const Color secondary = Color(0xFF272B34); // hsl(224 14% 18%)
  static const Color accentSurface = Color(0xFF2A2D37); // hsl(224 14% 19%)
  static const Color border = Color(0xFF2C303A); // hsl(224 14% 20%)
  static const Color mutedForeground = Color(0xFF98A0AE); // hsl(220 12% 64%)

  // Primary electric cyan-blue
  static const Color primary = Color(0xFF0A9DFF); // hsl(204 100% 52%)
  static const Color primaryForeground = Color(0xFF101219); // hsl(224 22% 8%)
  static const Color primaryLight = Color(0xFF47B8FF);
  static const Color primaryDark = Color(0xFF007ACC);
  static const Color primaryMuted = Color(0xFF0A7EC2);

  // Semantic & chart colors
  static const Color destructive = Color(0xFFDE3535); // hsl(0 72% 54%)
  static const Color emerald = Color(0xFF10B981);
  static const Color emeraldLight = Color(0xFF6EE7B7);
  static const Color teal = Color(0xFF14B8A6);
  static const Color amber = Color(0xFFF59E0B);
  static const Color chartCompare = Color(0xFFE44479); // hsl(340 75% 58%)

  // Achievement rarity colors
  static const Color bronze = Color(0xFFCA512B);
  static const Color silver = Color(0xFFAFB4BD);
  static const Color gold = Color(0xFFFFE83C);
  static const Color platinum = Color(0xFF725BFF);

  // Translucent card & border helpers matching web's `bg-card/80` & `border-white/10`
  static Color get cardTranslucent => card.withValues(alpha: 0.84);
  static Color get cardHoverGlow => primary.withValues(alpha: 0.10);
  static Color get borderSubtle => border.withValues(alpha: 0.65);
  static Color get borderHairline => Colors.white.withValues(alpha: 0.10);
  static Color get surfaceGlass => card.withValues(alpha: 0.72);
  static Color get borderGlass => Colors.white.withValues(alpha: 0.10);

  // Backwards-compatible aliases mapped to the egdata.app palette
  static const Color surface = card;
  static const Color surfaceLight = muted;
  static const Color surfaceHover = accentSurface;
  static const Color borderLight = Color(0xFF363B48);
  static const Color accent = platinum;
  static const Color accentPink = chartCompare;
  static const Color textPrimary = foreground;
  static const Color textSecondary = mutedForeground;
  static const Color textMuted = Color(0xFF6F7785);
  static const Color success = emerald;
  static const Color warning = amber;
  static const Color error = destructive;

  // Radii tokens (`--radius: 0.5rem = 8px`)
  static const double radiusXs = 4.0;
  static const double radiusSm = 6.0;
  static const double radiusSmall = 8.0; // rounded-lg (posters, buttons)
  static const double radiusMedium = 12.0; // rounded-xl (cards, sheets)
  static const double radiusLarge = 16.0; // rounded-2xl (dialogs, search)
  static const double radiusPill = 999.0;

  /// Top-center subtle ambient spotlight matching `body::before` on egdata.app.
  static BoxDecoration get mobileRadialGradientBackground => BoxDecoration(
    color: background,
    gradient: RadialGradient(
      center: const Alignment(0.0, -1.05),
      radius: 1.15,
      colors: [primary.withValues(alpha: 0.08), background],
      stops: const [0.0, 0.72],
    ),
  );
}

/// Typography helpers aligned with egdata.app (`Sora` headings,
/// `PlusJakartaSans` body, `JetBrainsMono` IDs, and tabular figures).
class AppTypography {
  AppTypography._();

  static const String fontDisplay = 'Sora';
  static const String fontSans = 'PlusJakartaSans';
  static const String fontMono = 'JetBrainsMono';

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextStyle display(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color color = AppColors.foreground,
    double? height,
  }) {
    return TextStyle(
      fontFamily: fontDisplay,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: -0.02 * size,
      color: color,
      height: height,
    );
  }

  static TextStyle body(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = AppColors.foreground,
    double? height,
    bool tabularFigures = false,
  }) {
    return TextStyle(
      fontFamily: fontSans,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      fontFeatures: tabularFigures ? tabular : null,
    );
  }

  static TextStyle mono(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.mutedForeground,
  }) {
    return TextStyle(
      fontFamily: fontMono,
      fontSize: size,
      fontWeight: weight,
      color: color,
      fontFeatures: tabular,
    );
  }

  static TextStyle price(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color color = AppColors.foreground,
    TextDecoration? decoration,
  }) {
    return TextStyle(
      fontFamily: fontSans,
      fontSize: size,
      fontWeight: weight,
      color: color,
      decoration: decoration,
      decorationColor: color,
      fontFeatures: tabular,
    );
  }
}

/// Centralized dark-only Material 3 theme for egdata.app.
class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme {
    const colorScheme = ColorScheme.dark(
      primary: AppColors.primary,
      onPrimary: AppColors.primaryForeground,
      secondary: AppColors.secondary,
      onSecondary: AppColors.foreground,
      surface: AppColors.card,
      onSurface: AppColors.foreground,
      error: AppColors.destructive,
      onError: Colors.white,
      outline: AppColors.border,
      outlineVariant: AppColors.muted,
    );

    final baseTextTheme = ThemeData.dark().textTheme.apply(
      fontFamily: AppTypography.fontSans,
      bodyColor: AppColors.foreground,
      displayColor: AppColors.foreground,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: AppTypography.fontSans,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      canvasColor: AppColors.background,
      dividerColor: AppColors.border,
      splashColor: AppColors.primary.withValues(alpha: 0.12),
      highlightColor: AppColors.primary.withValues(alpha: 0.06),
      textTheme: baseTextTheme.copyWith(
        displayLarge: AppTypography.display(32),
        displayMedium: AppTypography.display(26),
        displaySmall: AppTypography.display(22),
        headlineLarge: AppTypography.display(24),
        headlineMedium: AppTypography.display(20),
        headlineSmall: AppTypography.display(18, weight: FontWeight.w600),
        titleLarge: AppTypography.display(18, weight: FontWeight.w600),
        titleMedium: AppTypography.body(15, weight: FontWeight.w600),
        titleSmall: AppTypography.body(13, weight: FontWeight.w600),
        bodyLarge: AppTypography.body(15),
        bodyMedium: AppTypography.body(14),
        bodySmall: AppTypography.body(12, color: AppColors.mutedForeground),
        labelLarge: AppTypography.body(13, weight: FontWeight.w600),
        labelMedium: AppTypography.body(12, weight: FontWeight.w600),
        labelSmall: AppTypography.body(
          11,
          weight: FontWeight.w500,
          color: AppColors.mutedForeground,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.background.withValues(alpha: 0.90),
        foregroundColor: AppColors.foreground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.display(18, weight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        color: AppColors.cardTranslucent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusMedium),
          side: BorderSide(color: AppColors.borderHairline, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.popover,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: AppColors.popover,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppColors.radiusLarge),
          ),
        ),
        showDragHandle: false,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.popover,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusLarge),
          side: BorderSide(color: AppColors.borderHairline, width: 1),
        ),
        titleTextStyle: AppTypography.display(18, weight: FontWeight.w700),
        contentTextStyle: AppTypography.body(
          14,
          color: AppColors.mutedForeground,
          height: 1.5,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.muted.withValues(alpha: 0.7),
        hintStyle: AppTypography.body(14, color: AppColors.mutedForeground),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusMedium),
          borderSide: BorderSide(color: AppColors.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusMedium),
          borderSide: BorderSide(color: AppColors.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusMedium),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.primaryForeground,
          textStyle: AppTypography.body(14, weight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSmall),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.foreground,
          side: BorderSide(color: AppColors.borderHairline),
          backgroundColor: AppColors.cardTranslucent,
          textStyle: AppTypography.body(14, weight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSmall),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.card,
        selectedColor: AppColors.primary.withValues(alpha: 0.16),
        disabledColor: AppColors.muted,
        labelStyle: AppTypography.body(12, weight: FontWeight.w600),
        side: BorderSide(color: AppColors.borderHairline),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusPill),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.popover,
        contentTextStyle: AppTypography.body(13, color: AppColors.foreground),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusMedium),
          side: BorderSide(color: AppColors.borderHairline),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
      ),
    );
  }
}

/// Subtle ambient navy-slate canvas with the signature egdata.app top cyan glow.
class EgdataAmbientCanvas extends StatelessWidget {
  final Widget child;

  const EgdataAmbientCanvas({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: AppColors.mobileRadialGradientBackground,
      child: child,
    );
  }
}
