import 'package:material_ui/material_ui.dart';

/// NEXTR Mall - White + sky-blue design system
/// Clean, modern, premium feel with the attached size-guide palette.

class AppColors {
  // ── Core: NEXTR deep accent palette ──
  static const Color primary = Color(0xFF17242B); // deep blue-charcoal
  static const Color primaryLight = Color(0xFF314B57);
  static const Color accent = Color(0xFF4F849A); // global point color
  static const Color accentStrong = Color(0xFF4F849A); // text/icon-safe blue
  static const Color accentLight = Color(0xFFC5E5F5); // guide-table blue
  static const Color accentSoft = Color(0xFFEAF6FB); // pale blue surface
  static const Color accentOrange = Color(0xFF4F849A);
  static const Color accentGold = Color(0xFF4F849A);

  // ── Background ──
  static const Color background = Color(0xFFF8FCFE); // cool white
  static const Color surface = Color(0xFFFFFFFF); // pure white cards
  static const Color cardBg = Color(0xFFFFFFFF);
  static const Color surfaceGray = Color(0xFFF0F8FB); // utility surface

  // ── Dark mode ──
  static const Color darkBackground = Color(0xFF101417);
  static const Color darkSurface = Color(0xFF181E22);
  static const Color darkCardBg = Color(0xFF20282D);
  static const Color darkSurfaceGray = Color(0xFF29343A);
  static const Color darkTextPrimary = Color(0xFFF4F7F8);
  static const Color darkTextSecondary = Color(0xFFD2DDE1);
  static const Color darkTextHint = Color(0xFFB7C7CD);
  static const Color darkBorder = Color(0xFF46565E);
  static const Color darkDivider = Color(0xFF35434A);

  // ── Text ──
  static const Color textPrimary = Color(0xFF17242B);
  static const Color textSecondary = Color(0xFF4D626B);
  static const Color textHint = Color(0xFF6F838C);
  static const Color textWhite = Color(0xFFFFFFFF);

  // ── Border / Divider ──
  static const Color border = Color(0xFFD7EAF1);
  static const Color divider = Color(0xFFE5F1F5);

  // ── Status ──
  static const Color success = Color(0xFF00A651);
  static const Color error = Color(0xFFE53935);
  static const Color warning = Color(0xFFFFB300);
  static const Color info = Color(0xFF4F849A);

  // ── Category ──
  static const Color catTop = Color(0xFF111214);
  static const Color catBottom = Color(0xFF111214);
  static const Color catSet = Color(0xFF111214);
  static const Color catOuterwear = Color(0xFF111214);
  static const Color catAccessory = Color(0xFF111214);

  // ── Gradient ──
  static const List<Color> primaryGradient = [
    Color(0xFF17242B),
    Color(0xFF314B57),
  ];
  static const List<Color> accentGradient = [
    Color(0xFFEAF6FB),
    Color(0xFF4F849A),
  ];
  static const List<Color> heroGradient = [
    Color(0xFF17242B),
    Color(0xFF314B57),
  ];
}

class AppTheme {
  // 쇼핑몰 전체 본문 폰트와 영문 브랜드 폰트
  // Variable font의 실제 웨이트를 사용해 모바일에서도 획이 뭉개지거나
  // 브라우저가 얇은 글꼴을 합성하지 않도록 합니다.
  static const String fontFamily = 'SUIT';
  static const String brandFontFamily = 'SpaceGrotesk';

  // ── 반응형 TextTheme ────────────────────────────────────────
  // 기기 너비에 따라 폰트 크기가 자동 조정됩니다.
  // 모바일(< 600): ×1.02, 태블릿(600~899): ×1.08, PC(≥ 900): ×1.14
  static TextTheme responsiveTextTheme(double screenWidth) {
    final double s = screenWidth < 600
        ? 1.02 // 모바일
        : screenWidth < 900
        ? 1.08 // 태블릿
        : 1.14; // PC

    return TextTheme(
      // 대형 제목 (헤로 배너, 섹션 제목)
      displayLarge: _ts(32 * s, FontWeight.w700, -0.6, 1.15),
      displayMedium: _ts(28 * s, FontWeight.w700, -0.5, 1.15),
      displaySmall: _ts(24 * s, FontWeight.w700, -0.4, 1.2),
      // 화면 제목
      headlineLarge: _ts(22 * s, FontWeight.w700, -0.3, 1.25),
      headlineMedium: _ts(20 * s, FontWeight.w700, -0.2, 1.25),
      headlineSmall: _ts(18 * s, FontWeight.w700, -0.2, 1.3),
      // AppBar / 카드 제목
      titleLarge: _ts(17 * s, FontWeight.w600, -0.2, 1.3),
      titleMedium: _ts(15 * s, FontWeight.w600, -0.1, 1.35),
      titleSmall: _ts(13 * s, FontWeight.w600, -0.1, 1.4),
      // 본문
      bodyLarge: _ts(15 * s, FontWeight.w500, 0.0, 1.6),
      bodyMedium: _ts(14 * s, FontWeight.w500, 0.0, 1.55),
      bodySmall: _ts(12 * s, FontWeight.w500, 0.0, 1.5),
      // 라벨 (버튼, 탭, 뱃지)
      labelLarge: _ts(14 * s, FontWeight.w700, -0.1, 1.25),
      labelMedium: _ts(12 * s, FontWeight.w600, -0.1, 1.3),
      labelSmall: _ts(10 * s, FontWeight.w600, 0.0, 1.25),
    );
  }

  static TextStyle _ts(
    double size,
    FontWeight weight,
    double ls,
    double height,
  ) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: ls,
    height: height,
    color: AppColors.textPrimary,
  );

  static ThemeData lightTheme({double screenWidth = 390}) {
    final textTheme = responsiveTextTheme(screenWidth);
    final isDesktop = screenWidth >= 900;
    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      textTheme: textTheme,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: AppColors.primary,
            brightness: Brightness.light,
          ).copyWith(
            primary: AppColors.primary,
            secondary: AppColors.accent,
            surface: AppColors.surface,
            error: AppColors.error,
          ),
      scaffoldBackgroundColor: AppColors.background,

      // ── AppBar: crisp white, ultra-thin bottom line ──
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
        shadowColor: Color(0x14000000),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: AppColors.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        iconTheme: IconThemeData(color: AppColors.textPrimary),
        surfaceTintColor: Colors.transparent,
      ),

      // ── Card: soft shadow, refined radius ──
      cardTheme: CardThemeData(
        color: AppColors.cardBg,
        elevation: 0,
        shadowColor: const Color(0x10000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.border, width: 0.8),
        ),
        margin: EdgeInsets.zero,
      ),

      // ── ElevatedButton: deep fill, smooth radius ──
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textWhite,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
      ),

      // ── OutlinedButton: refined border ──
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.primary, width: 1.2),
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
      ),

      // ── TextButton ──
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),

      // ── Input: clean, pill-soft border ──
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.border, width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.border, width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.error, width: 1.0),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: const TextStyle(
          color: AppColors.textHint,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),

      // ── Divider: feather-light ──
      dividerTheme: const DividerThemeData(
        color: AppColors.divider,
        thickness: 0.8,
        space: 0,
      ),

      // ── Scrollbar: 공통 팝업/스크롤 영역 스타일 ──
      // 데스크탑에서는 위치를 항상 인지할 수 있도록 트랙과 thumb을 표시하고,
      // 모바일에서는 터치 스크롤을 방해하지 않도록 필요할 때만 표시합니다.
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: WidgetStatePropertyAll(isDesktop),
        trackVisibility: WidgetStatePropertyAll(isDesktop),
        thickness: WidgetStatePropertyAll(isDesktop ? 8.0 : 5.0),
        radius: const Radius.circular(99),
        mainAxisMargin: isDesktop ? 10.0 : 4.0,
        crossAxisMargin: isDesktop ? 4.0 : 2.0,
        minThumbLength: isDesktop ? 48.0 : 36.0,
        interactive: true,
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.dragged)
              ? AppColors.accent
              : AppColors.accent.withAlpha(190),
        ),
        trackColor: WidgetStatePropertyAll(
          AppColors.accentLight.withAlpha(isDesktop ? 80 : 45),
        ),
        trackBorderColor: const WidgetStatePropertyAll(Colors.transparent),
      ),

      // ── BottomNavigationBar: white + subtle top border ──
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.textHint,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        selectedLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),

      // ── Dialog: consistent premium surface ──
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shadowColor: const Color(0x22000000),
        insetPadding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 64 : 20,
          vertical: isDesktop ? 40 : 24,
        ),
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 760 : 560,
          // 남는 화면 공간을 팝업 본문에 활용하되, 화면 자체를 넘지 않도록
          // AlertDialog의 MediaQuery 제약과 함께 동작합니다.
          maxHeight: isDesktop ? 780 : 720,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border, width: 0.7),
        ),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: AppColors.textPrimary,
          fontSize: isDesktop ? 26 : 24,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: AppColors.textSecondary,
          fontSize: isDesktop ? 21 : 20,
          height: 1.55,
          fontWeight: FontWeight.w600,
        ),
      ),

      // ── Modal bottom sheet: same white minimal surface ──
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: AppColors.surface,
        modalElevation: 10,
        showDragHandle: true,
        dragHandleColor: AppColors.border,
        dragHandleSize: Size(36, 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),

      // ── Checkbox / radio / switch: one brand accent ──
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.surface,
        ),
        checkColor: const WidgetStatePropertyAll(AppColors.textWhite),
        side: const BorderSide(color: AppColors.border, width: 1.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: const RadioThemeData(
        fillColor: WidgetStatePropertyAll(AppColors.primary),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.textHint,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primary.withValues(alpha: 0.35)
              : AppColors.surfaceGray,
        ),
      ),

      // ── SnackBar / FAB: consistent action surface ──
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: AppColors.primary,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: AppColors.textWhite,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        showCloseIcon: true,
        closeIconColor: AppColors.textWhite,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.textWhite,
        elevation: 2,
      ),

      // ── Chip: soft pill shape ──
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surfaceGray,
        selectedColor: AppColors.primary,
        labelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: AppColors.border, width: 0.8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
    );
  }

  /// 기기 시스템 설정이 다크모드일 때 사용하는 고대비 테마입니다.
  /// 상세페이지의 콘텐츠 색상은 건드리지 않고 공통 Material 표면과
  /// 텍스트 역할만 어두운 배경에 맞춰 조정합니다.
  static ThemeData darkTheme({double screenWidth = 390}) {
    final light = lightTheme(screenWidth: screenWidth);
    final textTheme = responsiveTextTheme(screenWidth).apply(
      bodyColor: AppColors.darkTextPrimary,
      displayColor: AppColors.darkTextPrimary,
    );

    return light.copyWith(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.darkBackground,
      canvasColor: AppColors.darkBackground,
      cardColor: AppColors.darkCardBg,
      dividerColor: AppColors.darkDivider,
      textTheme: textTheme,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: AppColors.accent,
            brightness: Brightness.dark,
          ).copyWith(
            primary: AppColors.accentLight,
            onPrimary: AppColors.primary,
            secondary: AppColors.accent,
            onSecondary: AppColors.textWhite,
            surface: AppColors.darkSurface,
            onSurface: AppColors.darkTextPrimary,
            outline: AppColors.darkBorder,
            error: AppColors.error,
          ),
      appBarTheme: light.appBarTheme.copyWith(
        backgroundColor: AppColors.darkSurface,
        foregroundColor: AppColors.darkTextPrimary,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: light.dialogTheme.copyWith(
        backgroundColor: AppColors.darkSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: light.dialogTheme.titleTextStyle?.copyWith(
          color: AppColors.darkTextPrimary,
        ),
        contentTextStyle: light.dialogTheme.contentTextStyle?.copyWith(
          color: AppColors.darkTextSecondary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.darkBorder, width: 0.8),
        ),
      ),
      bottomSheetTheme: light.bottomSheetTheme.copyWith(
        backgroundColor: AppColors.darkSurface,
        modalBackgroundColor: AppColors.darkSurface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: AppColors.darkBorder,
      ),
      inputDecorationTheme: light.inputDecorationTheme.copyWith(
        fillColor: AppColors.darkCardBg,
        hintStyle: const TextStyle(color: AppColors.darkTextHint),
        labelStyle: const TextStyle(color: AppColors.darkTextSecondary),
        enabledBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: AppColors.darkBorder),
        ),
        focusedBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: AppColors.accentLight, width: 1.5),
        ),
      ),
      scrollbarTheme: light.scrollbarTheme.copyWith(
        thumbColor: WidgetStatePropertyAll(AppColors.darkTextHint),
        trackColor: WidgetStatePropertyAll(AppColors.darkSurfaceGray),
        thickness: const WidgetStatePropertyAll(8),
      ),
    );
  }
}
