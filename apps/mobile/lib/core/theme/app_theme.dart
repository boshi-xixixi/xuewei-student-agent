/// 学委 · 主题装配
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_tokens.dart';
import 'app_typography.dart';

/// 主题构建
abstract final class AppTheme {
  /// 亮色
  static ThemeData get light => _build(XueweiColors.light, Brightness.light);

  /// 暗色
  static ThemeData get dark => _build(XueweiColors.dark, Brightness.dark);

  /// 装配一套主题
  static ThemeData _build(XueweiColors c, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.blue,
      onPrimary: c.onBlue,
      secondary: c.amber,
      onSecondary: c.ink,
      error: c.red,
      onError: Colors.white,
      surface: c.paperElevated,
      onSurface: c.ink,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.paper,
      canvasColor: c.paper,
      dividerColor: c.hairline,
      fontFamilyFallback: kFontFallback,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      extensions: <ThemeExtension<dynamic>>[c],
      visualDensity: VisualDensity.standard,

      textTheme: TextTheme(
        displaySmall: AppText.display.copyWith(color: c.ink),
        headlineMedium: AppText.title.copyWith(color: c.ink),
        headlineSmall: AppText.headline.copyWith(color: c.ink),
        titleMedium: AppText.cardTitle.copyWith(color: c.ink),
        bodyLarge: AppText.body.copyWith(color: c.ink),
        bodyMedium: AppText.bodySm.copyWith(color: c.inkSoft),
        bodySmall: AppText.caption.copyWith(color: c.pencil),
        labelSmall: AppText.label.copyWith(color: c.pencil),
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: c.paper,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: brightness == Brightness.light
            ? SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: c.paper,
                systemNavigationBarIconBrightness: Brightness.dark,
              )
            : SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: c.paper,
                systemNavigationBarIconBrightness: Brightness.light,
              ),
      ),

      dividerTheme: DividerThemeData(color: c.hairline, thickness: 1, space: 1),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.blue,
          foregroundColor: c.onBlue,
          disabledBackgroundColor: c.paperSunken,
          disabledForegroundColor: c.pencilFaint,
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
          shape: RoundedRectangleBorder(borderRadius: Radii.buttonBr),
          textStyle: AppText.bodyStrong,
          elevation: 0,
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
          side: BorderSide(color: c.hairlineStrong, width: 1),
          shape: RoundedRectangleBorder(borderRadius: Radii.buttonBr),
          textStyle: AppText.bodyStrong,
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.blue,
          padding: const EdgeInsets.symmetric(
            horizontal: Gap.md,
            vertical: Gap.sm,
          ),
          shape: RoundedRectangleBorder(borderRadius: Radii.controlBr),
          textStyle: AppText.bodyStrong,
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.paperSunken,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.lg,
        ),
        hintStyle: AppText.body.copyWith(color: c.pencilFaint),
        border: OutlineInputBorder(
          borderRadius: Radii.controlBr,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: Radii.controlBr,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: Radii.controlBr,
          borderSide: BorderSide(color: c.blue, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: Radii.controlBr,
          borderSide: BorderSide(color: c.red, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: Radii.controlBr,
          borderSide: BorderSide(color: c.red, width: 1.5),
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.paperElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(Radii.sheet),
          ),
        ),
        showDragHandle: true,
        dragHandleColor: c.pencilFaint,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: c.paperElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: Radii.sheetBr),
      ),

      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.ink,
        contentTextStyle: AppText.bodySm.copyWith(color: c.paper),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: Radii.controlBr),
        insetPadding: const EdgeInsets.all(Gap.lg),
      ),

      pageTransitionsTheme: PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: const CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
