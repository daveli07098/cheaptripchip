import 'package:flutter/material.dart';

import '../models/place.dart';
import 'tokens.dart';

export 'tokens.dart';

/// Visual direction (see ANALYSIS.md → UI / Design References):
/// map-first, coral accent so pins pop, warm off-white / near-black
/// surfaces, clean photo-led cards, bilingual-friendly system typography.
/// Tokens (spacing, radii, extra colours) live in tokens.dart.
class AppTheme {
  AppTheme._();

  /// Coral accent — reads "travel/food", matches the map-pin colour.
  /// White on it is ≈4.7:1 (AA for text). The dark theme's primary is the
  /// lighter [coralOnDark].
  static const Color coral = Color(0xFFD9304A);

  /// The dark theme's primary: [coral] lifted for contrast on near-black.
  static const Color coralOnDark = Color(0xFFFF6B80);

  /// Amber/gold for the user's own score and awards — the score stars/badge
  /// and the detail sheet's award pill. Reads clearly on both the dark and
  /// light scaffold backgrounds. Public ratings use [AppColors.rating].
  static const Color scoreGold = Color(0xFFFFC857);

  // --- Light palette -------------------------------------------------------

  /// Warm off-white scaffold, so white cards/sheets read as a layer.
  static const Color backgroundLight = Color(0xFFF4F2EF);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color inkLight = Color(0xFF1C1B1A);
  static const Color hairlineLight = Color(0xFFE7E3DE);

  // --- Dark palette --------------------------------------------------------

  static const Color backgroundDark = Color(0xFF121315);
  static const Color surfaceDark = Color(0xFF1C1D21);
  static const Color inkDark = Color(0xFFF1EFEC);
  static const Color hairlineDark = Color(0xFF2E3036);

  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData get light => _build(Brightness.light);

  static ColorScheme _scheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final seeded = ColorScheme.fromSeed(
      seedColor: coral,
      brightness: brightness,
    );
    // fromSeed tints every surface role pink; pin them to the neutral
    // palette so cards, inputs and sheets stay warm grey.
    return isDark
        ? seeded.copyWith(
            primary: coralOnDark,
            onPrimary: const Color(0xFF1C0A0E),
            primaryContainer: const Color(0xFF3A1E24),
            onPrimaryContainer: const Color(0xFFFFD9DF),
            surface: surfaceDark,
            onSurface: inkDark,
            onSurfaceVariant: const Color(0xFFB7B2AB),
            surfaceDim: backgroundDark,
            surfaceBright: const Color(0xFF2A2B30),
            surfaceContainerLowest: backgroundDark,
            surfaceContainerLow: const Color(0xFF1A1B1E),
            surfaceContainer: const Color(0xFF232429),
            surfaceContainerHigh: const Color(0xFF2A2B30),
            surfaceContainerHighest: const Color(0xFF313238),
            outline: const Color(0xFF8B867F),
            outlineVariant: hairlineDark,
            inverseSurface: inkDark,
            onInverseSurface: inkLight,
            inversePrimary: coral,
            surfaceTint: Colors.transparent,
          )
        : seeded.copyWith(
            primary: coral,
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFFFFE4E8),
            onPrimaryContainer: const Color(0xFF6E0F20),
            surface: surfaceLight,
            onSurface: inkLight,
            onSurfaceVariant: const Color(0xFF5E5A55),
            surfaceDim: backgroundLight,
            surfaceBright: surfaceLight,
            surfaceContainerLowest: surfaceLight,
            surfaceContainerLow: const Color(0xFFF7F5F2),
            surfaceContainer: const Color(0xFFF4F2EF),
            surfaceContainerHigh: const Color(0xFFEEEBE7),
            surfaceContainerHighest: const Color(0xFFE9E6E1),
            outline: const Color(0xFF8A857F),
            outlineVariant: hairlineLight,
            inverseSurface: const Color(0xFF2B2A28),
            onInverseSurface: inkDark,
            inversePrimary: coralOnDark,
            surfaceTint: Colors.transparent,
          );
  }

  /// Explicit type scale — nothing below 12 px. System font (renders
  /// JP/CN/EN cleanly); weights carry the hierarchy.
  static TextTheme _textTheme(TextTheme base, Color ink) => base
      .copyWith(
        displaySmall: base.displaySmall?.copyWith(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        headlineSmall: base.headlineSmall?.copyWith(
          fontSize: 24,
          fontWeight: FontWeight.w800,
        ),
        titleLarge: base.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: base.titleMedium?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
        titleSmall: base.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: base.bodyLarge?.copyWith(fontSize: 16),
        bodyMedium: base.bodyMedium?.copyWith(fontSize: 15),
        bodySmall: base.bodySmall?.copyWith(fontSize: 13),
        labelLarge: base.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        labelMedium: base.labelMedium?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        labelSmall: base.labelSmall?.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      )
      .apply(bodyColor: ink, displayColor: ink);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = _scheme(brightness);
    final scaffoldBackground = isDark ? backgroundDark : backgroundLight;

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBackground,
      fontFamily: null, // system font — renders JP/CN/EN cleanly
    );
    final text = _textTheme(base.textTheme, scheme.onSurface);

    // Material's minimum touch target height for every button style.
    const buttonSize = Size(64, 48);
    final buttonText = text.labelLarge;
    final hairline = BorderSide(color: scheme.outlineVariant);

    return base.copyWith(
      textTheme: text,
      extensions: [isDark ? AppColors.dark : AppColors.light],
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBackground,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          shape: AppRadius.pill,
          textStyle: buttonText,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: buttonSize,
          shape: AppRadius.pill,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          shape: AppRadius.pill,
          textStyle: buttonText,
          side: hairline,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: buttonSize,
          shape: AppRadius.pill,
          textStyle: buttonText,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.mdAll,
          side: hairline,
        ),
        clipBehavior: Clip.antiAlias,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        modalBackgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outlineVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.lg),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
        titleTextStyle: text.titleLarge,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
        border: const OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: scheme.surface,
        selectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.primary,
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.outlineVariant,
          ),
        ),
        labelStyle: text.labelMedium?.copyWith(color: scheme.onSurface),
        secondaryLabelStyle: text.labelMedium?.copyWith(
          color: scheme.onPrimaryContainer,
        ),
        // 36 px tall (measured in a widget test with a 13 px label): the
        // chip folds part of this padding into its own 32 px base layout,
        // so the value is tuned empirically, not label + 2 × padding.
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: 10.5,
        ),
        shape: AppRadius.pill,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        actionTextColor: scheme.inversePrimary,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStateProperty.all(text.labelSmall),
      ),
      listTileTheme: const ListTileThemeData(
        minVerticalPadding: AppSpace.sm,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
    );
  }

  /// Each category gets a stable colour for pins, chips, and icons, tuned
  /// per [Brightness] so pins/chips keep enough contrast against the
  /// scaffold (the dark-tuned hues wash out on a near-white background).
  static Color categoryColor(
    PlaceCategory category, [
    Brightness b = Brightness.dark,
  ]) => b == Brightness.dark
      ? _categoryColorDark(category)
      : _categoryColorLight(category);

  static Color _categoryColorDark(PlaceCategory category) => switch (category) {
    PlaceCategory.restaurant => coralOnDark,
    PlaceCategory.cafe => const Color(0xFFC08552),
    PlaceCategory.food => const Color(0xFFFFA23E),
    PlaceCategory.sightseeing => const Color(0xFF4FC3F7),
    PlaceCategory.shopping => const Color(0xFFB388FF),
    PlaceCategory.stay => const Color(0xFF66BB6A),
    PlaceCategory.nightlife => const Color(0xFFEC6CD6),
  };

  /// Darker/more-saturated siblings of the dark-tuned hues above, chosen for
  /// AA-ish contrast against [backgroundLight]/[surfaceLight].
  static Color _categoryColorLight(PlaceCategory category) =>
      switch (category) {
        PlaceCategory.restaurant => coral,
        PlaceCategory.cafe => const Color(0xFF8B5A2B),
        PlaceCategory.food => const Color(0xFFCC6F00),
        PlaceCategory.sightseeing => const Color(0xFF0277BD),
        PlaceCategory.shopping => const Color(0xFF6200EA),
        PlaceCategory.stay => const Color(0xFF2E7D32),
        PlaceCategory.nightlife => const Color(0xFFAD1457),
      };

  static IconData categoryIcon(PlaceCategory category) => switch (category) {
    PlaceCategory.restaurant => Icons.ramen_dining,
    PlaceCategory.cafe => Icons.local_cafe,
    PlaceCategory.food => Icons.restaurant,
    PlaceCategory.sightseeing => Icons.photo_camera,
    PlaceCategory.shopping => Icons.shopping_bag,
    PlaceCategory.stay => Icons.hotel,
    PlaceCategory.nightlife => Icons.nightlife,
  };

  /// OSM's standard tile server, overridable via `--dart-define=MAP_TILE_URL=...`
  /// (or env/dev.json) for a keyed provider. The CartoDB Dark/Light Matter
  /// tiles this used to point at now watermark "API KEY REQUIRED" for
  /// unauthenticated use, so this falls back to OSM directly.
  ///
  /// IMPORTANT: OSM's tile usage policy (https://operations.osmfoundation.org/policies/tiles/)
  /// allows development/light use only — set `MAP_TILE_URL` to a keyed
  /// provider (Mapbox, Stadia, MapTiler, etc.) before release.
  static const String mapTileUrl = String.fromEnvironment(
    'MAP_TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  /// Attribution text required by the OSM tile licence; see
  /// `_AttributionBar` in map_screen.dart for where it's rendered.
  static const String mapAttribution = '© OpenStreetMap contributors';
}
