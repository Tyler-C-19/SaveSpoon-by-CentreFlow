import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class AppColors {
  static const Color primary = Color(0xFF187F35);
  static const Color primaryPale = Color(0xFFE8F5EA);

  static const Color brand = Color(0xFF28A745);
  static const Color onBrand = Color(0xFFFFFFFF);

  // Must match launch_background.xml.
  static const Color splashBackground = Color(0xFFEAF3DE);

  static const Color page = Color(0xFFFFFFFF);
  static const Color field = Color(0xFFF3F6F4);
  static const Color textMuted = Color(0xFF667085);

  static const Color warningPale = Color(0xFFFFF4E0);
  static const Color onWarning = Color(0xFF7A4B00);

  static const Color primarySoft = Color(0xFFCDE8D3);
  // Green words on a tinted surface, a shade darker to keep their contrast.
  static const Color primaryOnTint = Color(0xFF15722F);
  static const Color lowStock = Color(0xFFB42318);
  static const Color lowStockPale = Color(0xFFFEE4E2);
  static const Color sellingFast = Color(0xFFC4320A);
  static const Color sellingFastPale = Color(0xFFFFE6D5);
  static const Color endingSoon = Color(0xFFB54708);
  static const Color endingSoonPale = Color(0xFFFEF0C7);
  static const Color unlisted = Color(0xFFEAECF0);
  static const Color cardShadow = Color(0x1A101828);

  // The dimmed screen around the part the app tour points at.
  static const Color tourDim = Color(0xA6000000);

  // The welcome confetti, with the brand green.
  static const List<Color> confetti = [
    Color(0xFF8BC34A),
    Color(0xFFF2B705),
    Color(0xFF4CAF50),
  ];
}

abstract final class AppShadows {
  static const List<BoxShadow> card = [
    BoxShadow(
      color: AppColors.cardShadow,
      blurRadius: 14,
      offset: Offset(0, 4),
    ),
  ];
}

abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

abstract final class AppRadius {
  static const double md = 12;
  static const double lg = 16;
  static const double sheet = 32;
}

abstract final class AppButtonStyles {
  // Plain-word buttons: pressed, the words lighten and nothing shows behind
  // them.
  static final ButtonStyle plainWords = ButtonStyle(
    splashFactory: NoSplash.splashFactory,
    overlayColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.pressed)
          ? Colors.transparent
          : states.contains(WidgetState.focused)
          ? AppColors.primary.withValues(alpha: 0.1)
          : states.contains(WidgetState.hovered)
          ? AppColors.primary.withValues(alpha: 0.08)
          : null,
    ),
    foregroundBuilder: (context, states, child) => Opacity(
      opacity: states.contains(WidgetState.pressed) ? 0.55 : 1,
      child: child,
    ),
  );

  // A pop-up's text button keeps the pressed highlight.
  static final ButtonStyle popupText = ButtonStyle(
    splashFactory: InkSparkle.splashFactory,
    overlayColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.focused)
          ? AppColors.primaryOnTint.withValues(alpha: 0.1)
          : states.contains(WidgetState.hovered)
          ? AppColors.primaryOnTint.withValues(alpha: 0.08)
          : null,
    ),
    foregroundBuilder: (context, states, child) =>
        child ?? const SizedBox.shrink(),
  );

  // A cancel or delete button on a page: red outline, red label.
  static ButtonStyle danger(BuildContext context) => OutlinedButton.styleFrom(
    foregroundColor: Theme.of(context).colorScheme.error,
    side: BorderSide(color: Theme.of(context).colorScheme.error),
  );

  // A dialog's main action when it deletes, cancels or logs out: filled red.
  static ButtonStyle dangerFilled(BuildContext context) =>
      FilledButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.error,
        foregroundColor: Theme.of(context).colorScheme.onError,
      );
}

abstract final class AppTheme {
  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      primaryContainer: AppColors.primaryPale,
      surface: AppColors.page,
    );

    final fieldShape = UnderlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      borderSide: BorderSide.none,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
    );
    const buttonText = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
    // Labels that wrap to two lines keep a gap to the button's edges.
    const buttonPadding = EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: AppSpacing.sm,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.page,
      textTheme: const TextTheme(
        displaySmall: TextStyle(
          fontSize: 36,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        headlineMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.field,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 18,
        ),
        prefixIconColor: AppColors.textMuted,
        suffixIconColor: AppColors.textMuted,
        border: fieldShape,
        enabledBorder: fieldShape,
        focusedBorder: fieldShape.copyWith(
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: fieldShape.copyWith(
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: fieldShape.copyWith(
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: buttonShape,
          textStyle: buttonText,
          padding: buttonPadding,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: buttonShape,
          textStyle: buttonText,
          padding: buttonPadding,
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ).merge(AppButtonStyles.plainWords),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      timePickerTheme: TimePickerThemeData(
        cancelButtonStyle: AppButtonStyles.popupText,
        confirmButtonStyle: AppButtonStyles.popupText,
        dayPeriodColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primaryContainer
              : Colors.transparent,
        ),
        dayPeriodTextColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.onPrimaryContainer
              : colorScheme.onSurfaceVariant,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        elevation: 0,
        backgroundColor: Colors.transparent,
        indicatorColor: colorScheme.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? colorScheme.primary
                : AppColors.textMuted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? colorScheme.primary
                : AppColors.textMuted,
          ),
        ),
      ),
      dialogTheme: const DialogThemeData(
        titleTextStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: Color(0xFF1D1B20),
        ),
        actionsPadding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    );
  }
}
