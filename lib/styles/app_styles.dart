import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Semantic colours shared by every Donify screen.
///
/// Screens should read these through `context.palette` so light and dark mode
/// stay in sync. The legacy [AppColors] constants are kept as light-mode
/// aliases for code that has not been migrated yet.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.primary,
    required this.primaryDark,
    required this.primarySoft,
    required this.accent,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.textDark,
    required this.textLight,
    required this.border,
    required this.formBorder,
    required this.amber,
    required this.amberBorder,
    required this.amberText,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.successSoft,
    required this.info,
    required this.infoSoft,
    required this.shadow,
    required this.isDark,
  });

  final Color primary;
  final Color primaryDark;
  final Color primarySoft;
  final Color accent;
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color textDark;
  final Color textLight;
  final Color border;
  final Color formBorder;
  final Color amber;
  final Color amberBorder;
  final Color amberText;
  final Color danger;
  final Color dangerSoft;
  final Color success;
  final Color successSoft;
  final Color info;
  final Color infoSoft;
  final Color shadow;
  final bool isDark;

  static const light = AppPalette(
    primary: Color(0xFF157A4A),
    primaryDark: Color(0xFF0E5C37),
    primarySoft: Color(0xFFE4F5EC),
    accent: Color(0xFFF2B441),
    bg: Color(0xFFF4F7F5),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEEF3F0),
    textDark: Color(0xFF10231A),
    textLight: Color(0xFF5F7269),
    border: Color(0xFFE2EAE6),
    formBorder: Color(0xFFCBD8D2),
    amber: Color(0xFFFFF6E5),
    amberBorder: Color(0xFFF7DFA8),
    amberText: Color(0xFF8A5A00),
    danger: Color(0xFFD64545),
    dangerSoft: Color(0xFFFDECEC),
    success: Color(0xFF1F9D62),
    successSoft: Color(0xFFE6F7EE),
    info: Color(0xFF2F6FED),
    infoSoft: Color(0xFFEAF1FE),
    shadow: Color(0x14203A2C),
    isDark: false,
  );

  static const dark = AppPalette(
    primary: Color(0xFF4ADE80),
    primaryDark: Color(0xFF22C55E),
    primarySoft: Color(0xFF123B2A),
    accent: Color(0xFFF2B441),
    bg: Color(0xFF0B1310),
    surface: Color(0xFF121C17),
    surfaceAlt: Color(0xFF18251F),
    textDark: Color(0xFFEAF4EE),
    textLight: Color(0xFF9DB3A8),
    border: Color(0xFF24352C),
    formBorder: Color(0xFF33483D),
    amber: Color(0xFF2A2313),
    amberBorder: Color(0xFF4A3A1A),
    amberText: Color(0xFFF2C46B),
    danger: Color(0xFFF87171),
    dangerSoft: Color(0xFF3A1D1D),
    success: Color(0xFF4ADE80),
    successSoft: Color(0xFF123B2A),
    info: Color(0xFF7AA7FF),
    infoSoft: Color(0xFF16233F),
    shadow: Color(0x66000000),
    isDark: true,
  );

  @override
  AppPalette copyWith({
    Color? primary,
    Color? primaryDark,
    Color? primarySoft,
    Color? accent,
    Color? bg,
    Color? surface,
    Color? surfaceAlt,
    Color? textDark,
    Color? textLight,
    Color? border,
    Color? formBorder,
    Color? amber,
    Color? amberBorder,
    Color? amberText,
    Color? danger,
    Color? dangerSoft,
    Color? success,
    Color? successSoft,
    Color? info,
    Color? infoSoft,
    Color? shadow,
    bool? isDark,
  }) {
    return AppPalette(
      primary: primary ?? this.primary,
      primaryDark: primaryDark ?? this.primaryDark,
      primarySoft: primarySoft ?? this.primarySoft,
      accent: accent ?? this.accent,
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      textDark: textDark ?? this.textDark,
      textLight: textLight ?? this.textLight,
      border: border ?? this.border,
      formBorder: formBorder ?? this.formBorder,
      amber: amber ?? this.amber,
      amberBorder: amberBorder ?? this.amberBorder,
      amberText: amberText ?? this.amberText,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      success: success ?? this.success,
      successSoft: successSoft ?? this.successSoft,
      info: info ?? this.info,
      infoSoft: infoSoft ?? this.infoSoft,
      shadow: shadow ?? this.shadow,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      primary: mix(primary, other.primary),
      primaryDark: mix(primaryDark, other.primaryDark),
      primarySoft: mix(primarySoft, other.primarySoft),
      accent: mix(accent, other.accent),
      bg: mix(bg, other.bg),
      surface: mix(surface, other.surface),
      surfaceAlt: mix(surfaceAlt, other.surfaceAlt),
      textDark: mix(textDark, other.textDark),
      textLight: mix(textLight, other.textLight),
      border: mix(border, other.border),
      formBorder: mix(formBorder, other.formBorder),
      amber: mix(amber, other.amber),
      amberBorder: mix(amberBorder, other.amberBorder),
      amberText: mix(amberText, other.amberText),
      danger: mix(danger, other.danger),
      dangerSoft: mix(dangerSoft, other.dangerSoft),
      success: mix(success, other.success),
      successSoft: mix(successSoft, other.successSoft),
      info: mix(info, other.info),
      infoSoft: mix(infoSoft, other.infoSoft),
      shadow: mix(shadow, other.shadow),
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension DonifyPalette on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;

  TextTheme get text => Theme.of(this).textTheme;

  ColorScheme get scheme => Theme.of(this).colorScheme;
}

/// Light-mode aliases kept for older widgets. New code should use
/// `context.palette` so it also adapts to dark mode.
class AppColors {
  static const primary = Color(0xFF157A4A);
  static const primaryDark = Color(0xFF0E5C37);
  static const primarySoft = Color(0xFFE4F5EC);
  static const accent = Color(0xFFF2B441);
  static const bg = Color(0xFFF4F7F5);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFEEF3F0);
  static const textDark = Color(0xFF10231A);
  static const textLight = Color(0xFF5F7269);
  static const border = Color(0xFFE2EAE6);
  static const formBorder = Color(0xFFCBD8D2);
  static const amber = Color(0xFFFFF6E5);
  static const amberBorder = Color(0xFFF7DFA8);
  static const amberText = Color(0xFF8A5A00);
  static const danger = Color(0xFFD64545);
  static const dangerSoft = Color(0xFFFDECEC);
  static const success = Color(0xFF1F9D62);
  static const successSoft = Color(0xFFE6F7EE);
  static const info = Color(0xFF2F6FED);
  static const infoSoft = Color(0xFFEAF1FE);
}

class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
}

class AppRadius {
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const pill = 999.0;
}

class AppTheme {
  static ThemeData light() => _build(AppPalette.light, Brightness.light);

  static ThemeData dark() => _build(AppPalette.dark, Brightness.dark);

  static ThemeData _build(AppPalette p, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: p.primary,
      brightness: brightness,
    ).copyWith(
      primary: p.primary,
      onPrimary: p.isDark ? const Color(0xFF06281A) : Colors.white,
      primaryContainer: p.primarySoft,
      onPrimaryContainer: p.isDark ? p.primary : p.primaryDark,
      secondary: p.accent,
      onSecondary: const Color(0xFF3A2A00),
      secondaryContainer: p.amber,
      onSecondaryContainer: p.amberText,
      surface: p.surface,
      onSurface: p.textDark,
      onSurfaceVariant: p.textLight,
      outline: p.formBorder,
      outlineVariant: p.border,
      error: p.danger,
      onError: Colors.white,
      errorContainer: p.dangerSoft,
      onErrorContainer: p.danger,
      surfaceContainerHighest: p.surfaceAlt,
    );

    final textTheme = _textTheme(p);

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.bg,
      fontFamily: null,
      textTheme: textTheme,
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
      extensions: [p],
    );

    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.textDark,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: p.textDark, size: 22),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: p.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        hintStyle: TextStyle(color: p.textLight, fontSize: 14),
        prefixIconColor: p.textLight,
        suffixIconColor: p.textLight,
        border: _inputBorder(p.formBorder),
        enabledBorder: _inputBorder(p.formBorder),
        focusedBorder: _inputBorder(p.primary, width: 1.6),
        errorBorder: _inputBorder(p.danger),
        focusedErrorBorder: _inputBorder(p.danger, width: 1.6),
        disabledBorder: _inputBorder(p.border),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.isDark ? const Color(0xFF06281A) : Colors.white,
          disabledBackgroundColor: p.primary.withValues(alpha: 0.4),
          disabledForegroundColor: p.isDark
              ? const Color(0xFF06281A).withValues(alpha: 0.6)
              : Colors.white70,
          elevation: 0,
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.isDark ? const Color(0xFF06281A) : Colors.white,
          elevation: 0,
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.primary,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          side: BorderSide(color: p.formBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: p.textDark,
          highlightColor: p.primarySoft,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.primary,
        foregroundColor: p.isDark ? const Color(0xFF06281A) : Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.primarySoft,
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? p.primary : p.textLight,
            size: 24,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? p.primary : p.textLight,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: p.surface,
        indicatorColor: p.primarySoft,
        selectedIconTheme: IconThemeData(color: p.primary, size: 24),
        unselectedIconTheme: IconThemeData(color: p.textLight, size: 24),
        selectedLabelTextStyle: TextStyle(
          color: p.primary,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: p.textLight,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.textLight,
        textColor: p.textDark,
        subtitleTextStyle: TextStyle(color: p.textLight, fontSize: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceAlt,
        selectedColor: p.primarySoft,
        side: BorderSide(color: p.border),
        labelStyle: TextStyle(color: p.textDark, fontSize: 12),
        secondaryLabelStyle: TextStyle(
          color: p.primary,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.isDark ? p.surfaceAlt : p.textDark,
        contentTextStyle: TextStyle(
          color: p.isDark ? p.textDark : Colors.white,
          fontSize: 13,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        insetPadding: const EdgeInsets.all(16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.primary),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? p.primary
              : p.surface,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? p.primarySoft
              : p.surfaceAlt,
        ),
        trackOutlineColor: WidgetStateProperty.all(p.formBorder),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: p.border),
        ),
        textStyle: TextStyle(color: p.textDark, fontSize: 13),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.isDark ? p.surfaceAlt : p.textDark,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(
          color: p.isDark ? p.textDark : Colors.white,
          fontSize: 12,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
  }

  static OutlineInputBorder _inputBorder(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  static TextTheme _textTheme(AppPalette p) {
    return TextTheme(
      displaySmall: TextStyle(
        fontSize: 34,
        height: 1.1,
        fontWeight: FontWeight.w800,
        letterSpacing: -1,
        color: p.textDark,
      ),
      headlineMedium: TextStyle(
        fontSize: 27,
        height: 1.15,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: p.textDark,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
        color: p.textDark,
      ),
      titleLarge: TextStyle(
        fontSize: 19,
        height: 1.25,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
        color: p.textDark,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: p.textDark,
      ),
      titleSmall: TextStyle(
        fontSize: 13,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: p.textDark,
      ),
      bodyLarge: TextStyle(
        fontSize: 15,
        height: 1.5,
        color: p.textDark,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.5,
        color: p.textDark,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.45,
        color: p.textLight,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: p.textDark,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: p.textLight,
      ),
      labelSmall: TextStyle(
        fontSize: 10,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: p.textLight,
      ),
    );
  }
}
