import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// Semantic color tokens for FinLedger's Bento & Glass design system.
///
/// Implements both Light Mode ("Porcelain & Slate") and Dark Mode
/// ("Obsidian Navy") color specifications from SRS Section 4.2.
@immutable
class FinLedgerColors extends ThemeExtension<FinLedgerColors> {
  final Color surfaceCanvas;
  final Color surfaceCard;
  final Color surfaceCardSubtle;
  final Color strokeSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color brandPrimary;
  final Color semanticIncome;
  final Color semanticExpense;
  final Color semanticTransfer;
  final Color semanticWarning;

  const FinLedgerColors({
    required this.surfaceCanvas,
    required this.surfaceCard,
    required this.surfaceCardSubtle,
    required this.strokeSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.brandPrimary,
    required this.semanticIncome,
    required this.semanticExpense,
    required this.semanticTransfer,
    required this.semanticWarning,
  });

  /// Light Mode ("Porcelain & Slate") tokens.
  static const FinLedgerColors light = FinLedgerColors(
    surfaceCanvas: Color(0xFFF6F8FB),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceCardSubtle: Color(0xFFF1F5F9),
    strokeSubtle: Color(0xFFE2E8F0),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF64748B),
    brandPrimary: Color(0xFF4F46E5),
    semanticIncome: Color(0xFF10B981),
    semanticExpense: Color(0xFFF43F5E),
    semanticTransfer: Color(0xFF0EA5E9),
    semanticWarning: Color(0xFFF59E0B),
  );

  /// Dark Mode ("Obsidian Navy") tokens.
  static const FinLedgerColors dark = FinLedgerColors(
    surfaceCanvas: Color(0xFF0B1120),
    surfaceCard: Color(0xFF151F32),
    surfaceCardSubtle: Color(0xFF1E293B),
    strokeSubtle: Color(0xFF24324D),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFF94A3B8),
    brandPrimary: Color(0xFF6366F1),
    semanticIncome: Color(0xFF34D399),
    semanticExpense: Color(0xFFFB7185),
    semanticTransfer: Color(0xFF38BDF8),
    semanticWarning: Color(0xFFFBBF24),
  );

  @override
  FinLedgerColors copyWith({
    Color? surfaceCanvas,
    Color? surfaceCard,
    Color? surfaceCardSubtle,
    Color? strokeSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? brandPrimary,
    Color? semanticIncome,
    Color? semanticExpense,
    Color? semanticTransfer,
    Color? semanticWarning,
  }) {
    return FinLedgerColors(
      surfaceCanvas: surfaceCanvas ?? this.surfaceCanvas,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceCardSubtle: surfaceCardSubtle ?? this.surfaceCardSubtle,
      strokeSubtle: strokeSubtle ?? this.strokeSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      brandPrimary: brandPrimary ?? this.brandPrimary,
      semanticIncome: semanticIncome ?? this.semanticIncome,
      semanticExpense: semanticExpense ?? this.semanticExpense,
      semanticTransfer: semanticTransfer ?? this.semanticTransfer,
      semanticWarning: semanticWarning ?? this.semanticWarning,
    );
  }

  @override
  FinLedgerColors lerp(ThemeExtension<FinLedgerColors>? other, double t) {
    if (other is! FinLedgerColors) return this;
    return FinLedgerColors(
      surfaceCanvas: Color.lerp(surfaceCanvas, other.surfaceCanvas, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceCardSubtle:
          Color.lerp(surfaceCardSubtle, other.surfaceCardSubtle, t)!,
      strokeSubtle: Color.lerp(strokeSubtle, other.strokeSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      brandPrimary: Color.lerp(brandPrimary, other.brandPrimary, t)!,
      semanticIncome: Color.lerp(semanticIncome, other.semanticIncome, t)!,
      semanticExpense: Color.lerp(semanticExpense, other.semanticExpense, t)!,
      semanticTransfer: Color.lerp(semanticTransfer, other.semanticTransfer, t)!,
      semanticWarning: Color.lerp(semanticWarning, other.semanticWarning, t)!,
    );
  }
}

/// Convenience accessor for FinLedger semantic colors on [BuildContext].
extension FinLedgerThemeContext on BuildContext {
  FinLedgerColors get finColors =>
      Theme.of(this).extension<FinLedgerColors>() ?? FinLedgerColors.light;
}

/// Application Material 3 theme builder and typographic standards.
class AppTheme {
  AppTheme._();

  static const String fontFamily = 'PlusJakartaSans';

  /// Core typography style for tabular currency (SRS Section 4.3).
  static const TextStyle currencyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFeatures: [FontFeature.tabularFigures()],
    fontWeight: FontWeight.w600,
  );

  /// Returns a [TextStyle] configured with `PlusJakartaSans` and tabular figures
  /// for aligned monetary presentations.
  static TextStyle tabularCurrency({
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
    double? height,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
    );
  }

  static ThemeData get lightTheme => _buildTheme(
        brightness: Brightness.light,
        tokens: FinLedgerColors.light,
      );

  static ThemeData get darkTheme => _buildTheme(
        brightness: Brightness.dark,
        tokens: FinLedgerColors.dark,
      );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required FinLedgerColors tokens,
  }) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: tokens.brandPrimary,
      onPrimary: Colors.white,
      primaryContainer: tokens.brandPrimary.withValues(alpha: 0.14),
      onPrimaryContainer: tokens.brandPrimary,
      secondary: tokens.semanticTransfer,
      onSecondary: Colors.white,
      secondaryContainer: tokens.semanticTransfer.withValues(alpha: 0.14),
      onSecondaryContainer: tokens.semanticTransfer,
      tertiary: tokens.semanticIncome,
      onTertiary: Colors.white,
      error: tokens.semanticExpense,
      onError: Colors.white,
      surface: tokens.surfaceCard,
      onSurface: tokens.textPrimary,
      onSurfaceVariant: tokens.textSecondary,
      outline: tokens.strokeSubtle,
      outlineVariant: tokens.strokeSubtle,
      surfaceContainerLowest: tokens.surfaceCard,
      surfaceContainerLow: tokens.surfaceCanvas,
      surfaceContainer: tokens.surfaceCardSubtle,
      surfaceContainerHigh: tokens.surfaceCardSubtle,
      surfaceContainerHighest: tokens.surfaceCardSubtle,
    );

    final baseTextTheme = _buildTextTheme(tokens);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.surfaceCanvas,
      textTheme: baseTextTheme,
      extensions: [tokens],
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.surfaceCanvas,
        foregroundColor: tokens.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: baseTextTheme.titleLarge?.copyWith(
          color: tokens.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: tokens.surfaceCard,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tokens.strokeSubtle, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.strokeSubtle,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surfaceCardSubtle,
        hintStyle: TextStyle(
          fontFamily: fontFamily,
          color: tokens.textSecondary,
          fontSize: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.strokeSubtle, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.strokeSubtle, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.brandPrimary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.surfaceCard,
        modalBackgroundColor: tokens.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tokens.surfaceCard,
        surfaceTintColor: Colors.transparent,
        indicatorColor: tokens.brandPrimary.withValues(alpha: 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.brandPrimary : tokens.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? tokens.brandPrimary : tokens.textSecondary,
            size: 22,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.brandPrimary,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      splashFactory: isDark ? InkRipple.splashFactory : InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  static TextTheme _buildTextTheme(FinLedgerColors tokens) {
    return TextTheme(
      displaySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: tokens.textPrimary,
      ),
      headlineMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: tokens.textPrimary,
      ),
      titleLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: tokens.textPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: tokens.textPrimary,
      ),
      titleSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: tokens.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: tokens.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: tokens.textPrimary,
      ),
      bodySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: tokens.textSecondary,
      ),
      labelLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: tokens.textPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: tokens.textSecondary,
      ),
      labelSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: tokens.textSecondary,
      ),
    );
  }
}
