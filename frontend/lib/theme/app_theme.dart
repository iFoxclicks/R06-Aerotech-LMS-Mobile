import 'package:flutter/material.dart';
import 'app_colors.dart';

/// display -> Space Grotesk, body -> Inter (matches web app fonts).
/// Fonts are bundled locally under assets/fonts (see pubspec.yaml) so text
/// never depends on a network fetch — no blank/invisible glyphs on poor
/// connectivity, unlike the previous google_fonts runtime-fetch setup.
class AppTheme {
  AppTheme._();

  /// Set from ThemeProvider (and read at startup). Lets the light-palette colors used all over
  /// the screens resolve to a readable dark equivalent without every call site needing a BuildContext.
  static bool isDark = false;

  /// Text/icon colour for labels sitting on gold (accent) fills. Never remapped by dark mode.
  static const Color onGold = Color(0xFF14110A);

  static const _darkMap = <int, Color>{
    // surfaces / backgrounds / borders
    0xFFFFFFFF: Color(0xFF1A2030), // surface0  (cards, fields)
    0xFFF9F8F7: Color(0xFF0D141F), // surface50 (page background)
    0xFFF3F1EF: Color(0xFF222A3B), // surface100
    0xFFE8E5E1: Color(0xFF2A2F3D), // surface200 (borders)
    0xFFD8D4CE: Color(0xFF363C4D), // surface300
    0xFFF5F6F8: Color(0xFF151C2A), // mist50
    0xFFECEDF1: Color(0xFF1F2636), // mist100
    0xFFDBDCE3: Color(0xFF2A3142), // mist200
    // text / icons
    0xFF1E2029: Color(0xFFF5F5F5), // ink950
    0xFF252836: Color(0xFFF5F5F5), // ink900
    0xFF333648: Color(0xFFE8E8E8), // ink800
    0xFF4B4E5F: Color(0xFFD0D3DD), // ink700
    0xFF6B6E7D: Color(0xFFA9ADBB), // ink600
    0xFFA6A8B2: Color(0xFF7C8090), // ink400
  };

  // Navy used as TEXT / ICON colour is unreadable on dark surfaces.
  static const _darkTextExtra = <int, Color>{
    0xFF08142B: Color(0xFFA9BEE8), // navy950
    0xFF0D1F40: Color(0xFFA9BEE8), // navy900
    0xFF132A52: Color(0xFFA9BEE8), // navy800
    0xFF1A3563: Color(0xFFA9BEE8), // navy700
    0xFF2A4676: Color(0xFF9DB4E0), // navy600
    0xFF142C57: Color(0xFFA9BEE8), // iconNavy
  };

  /// Light-palette surface/ink color -> its dark-mode equivalent (unchanged in light mode).
  static Color adapt(Color c) => isDark ? (_darkMap[c.value] ?? c) : c;

  /// Same as [adapt] but also lightens navy, for text and icon colours.
  static Color adaptText(Color c) =>
      isDark ? (_darkMap[c.value] ?? _darkTextExtra[c.value] ?? c) : c;

  /// Text colour for display/body/mono. Pure white text only ever sits on a coloured or dark
  /// fill (buttons, banners, snackbars), so it must stay white in dark mode instead of being
  /// remapped to the dark card colour (which made it invisible).
  static Color _text(Color c) => c.value == 0xFFFFFFFF ? c : adaptText(c);

  static TextStyle display({
    double size = 20,
    FontWeight weight = FontWeight.w600,
    Color color = AppColors.ink900,
    double? height,
  }) =>
      TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontSize: size,
        fontWeight: weight,
        color: _text(color),
        height: height,
      );

  static TextStyle body({
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color color = AppColors.ink700,
    double? height,
  }) =>
      TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        fontWeight: weight,
        color: _text(color),
        height: height,
      );

  static TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.ink600,
  }) =>
      TextStyle(
        fontFamily: 'IBMPlexMono',
        fontSize: size,
        fontWeight: weight,
        color: _text(color),
      );

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.surface50,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.navy900,
        primary: AppColors.navy900,
        secondary: AppColors.gold500,
        surface: AppColors.surface0,
      ),
      fontFamily: 'Inter',
      splashFactory: InkRipple.splashFactory,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.ink800,
        displayColor: AppColors.ink900,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surface0,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppColors.ink900,
        titleTextStyle: display(size: 17, weight: FontWeight.w600),
        iconTheme: const IconThemeData(color: AppColors.ink800),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.surface200,
        thickness: 1,
        space: 1,
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFF0D141F),
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.navy900,
        primary: AppColors.gold400,
        secondary: AppColors.gold300,
        surface: const Color(0xFF1A2030),
        brightness: Brightness.dark,
      ),
      fontFamily: 'Inter',
      splashFactory: InkRipple.splashFactory,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: const Color(0xFFE8E8E8),
        displayColor: const Color(0xFFF5F5F5),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: const Color(0xFF1A2030),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: const Color(0xFFF5F5F5),
        titleTextStyle: display(size: 17, weight: FontWeight.w600, color: const Color(0xFFF5F5F5)),
        iconTheme: const IconThemeData(color: Color(0xFFE8E8E8)),
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFF2A2F3D),
        thickness: 1,
        space: 1,
      ),
      cardColor: const Color(0xFF1A2030),
      canvasColor: const Color(0xFF1A2030),
      dialogTheme: const DialogThemeData(
        backgroundColor: Color(0xFF1A2030),
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF1A2030),
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: Color(0xFF1A2030),
      ),
      drawerTheme: const DrawerThemeData(
        backgroundColor: Color(0xFF0D141F),
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: Color(0xFF1A2030),
        surfaceTintColor: Colors.transparent,
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: Color(0xFFE8E8E8),
        textColor: Color(0xFFE8E8E8),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF1A2030),
        hintStyle: const TextStyle(color: Color(0xFF7C8090)),
        labelStyle: const TextStyle(color: Color(0xFFA9ADBB)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMd),
          borderSide: const BorderSide(color: Color(0xFF2A2F3D)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMd),
          borderSide: const BorderSide(color: Color(0xFF2A2F3D)),
        ),
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: Color(0xFF222A3B),
        labelStyle: TextStyle(color: Color(0xFFE8E8E8)),
        side: BorderSide(color: Color(0xFF2A2F3D)),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Color(0xFF2A3142),
        contentTextStyle: TextStyle(color: Color(0xFFF5F5F5)),
      ),
    );
  }
}

const kRadiusSm = 8.0;
const kRadiusMd = 12.0;
const kRadiusLg = 16.0;
const kRadiusXl = 20.0;

final kPanelShadow = [
  BoxShadow(
    color: AppColors.ink950.withOpacity(0.04),
    blurRadius: 2,
    offset: const Offset(0, 1),
  ),
  BoxShadow(
    color: AppColors.ink950.withOpacity(0.08),
    blurRadius: 24,
    offset: const Offset(0, 8),
  ),
];