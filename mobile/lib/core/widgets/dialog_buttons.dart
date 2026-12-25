import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/large_text.dart';
import 'scroll_edge_fade.dart';

// A dialog's buttons, listed main one first. Side by side, the main one at
// the end, when every label fits on one line in its button; otherwise each
// fills its own row with the main one on top. Side by side, each button's
// width follows its label, so a short "Cancel" leaves room for a longer main
// label. Dialogs measure their actions' intrinsic sizes, so the row's [width]
// is given rather than measured; it defaults to a dialog's action row.
class DialogButtons extends StatelessWidget {
  const DialogButtons({
    super.key,
    required this.mainFirst,
    this.labels,
    this.width,
    this.stacked = false,
  });

  final List<Widget> mainFirst;
  // The buttons' words; read from the buttons' Text when left out.
  final List<String>? labels;
  final double? width;
  // Each button on its own row, whatever fits.
  final bool stacked;

  // The room a label keeps at each side inside its button when side by side.
  static const double labelPadding = 12;

  // A dialog's gap to the screen's sides: 16 dp on phones, so the words get
  // the room, and 40 dp at normal text on wider screens. A wider screen or
  // larger text never gets a narrower dialog.
  static const double _wideFrom = 480;

  static double sideInset(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (LargeText.scaleOf(context) > 1.15 || width < _wideFrom) {
      return AppSpacing.md;
    }
    // Eased in, so the dialog keeps growing with the screen.
    return math.min(40, AppSpacing.md + (width - _wideFrom) / 4);
  }

  static double dialogRow(BuildContext context) =>
      math.min(MediaQuery.sizeOf(context).width - sideInset(context) * 2, 560) -
      dialogSide(context) * 2;

  // The width of the cancel pop-ups' words, whatever they say: as wide as the
  // longest needs, always clear of the screen's sides.
  static double cancelRow(BuildContext context) =>
      math.min(dialogRow(context), 400);

  static String? _labelOf(Widget button) {
    final child = button is ButtonStyleButton ? button.child : null;
    return child is Text ? child.data : null;
  }

  // The style button labels are drawn in: the theme's label style with the
  // buttons' own text style on top.
  static TextStyle? labelStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.labelLarge?.merge(
      theme.filledButtonTheme.style?.textStyle?.resolve(const {}),
    );
  }

  static double _textWidth(BuildContext context, String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: labelStyle(context)),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final result = painter.width;
    painter.dispose();
    return result;
  }

  // Each button's width when side by side: its label and the padding.
  static List<double> _widths(BuildContext context, List<String?> labels) => [
    for (final label in labels)
      label == null
          ? double.infinity
          : _textWidth(context, label) + labelPadding * 2 + 2,
  ];

  static bool fitsSideBySide(
    BuildContext context,
    double width,
    List<String?> labels,
  ) {
    final widths = _widths(context, labels);
    final total =
        widths.fold<double>(0, (sum, w) => sum + w) +
        AppSpacing.sm * (labels.length - 1);
    return total <= width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButtonTheme(
      data: TextButtonThemeData(
        style: (theme.textButtonTheme.style ?? const ButtonStyle()).copyWith(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? theme.colorScheme.onSurface.withValues(alpha: 0.38)
                : AppColors.primaryOnTint,
          ),
          splashFactory: AppButtonStyles.popupText.splashFactory,
          overlayColor: AppButtonStyles.popupText.overlayColor,
          foregroundBuilder: AppButtonStyles.popupText.foregroundBuilder,
        ),
      ),
      child: Builder(builder: _buttons),
    );
  }

  Widget _buttons(BuildContext context) {
    final List<String?> words =
        labels ?? [for (final button in mainFirst) _labelOf(button)];
    final room = width ?? dialogRow(context);
    if (!stacked &&
        mainFirst.length > 1 &&
        fitsSideBySide(context, room, words)) {
      final widths = _widths(context, words).reversed.toList();
      final ordered = mainFirst.reversed.toList();
      final theme = Theme.of(context);
      ButtonStyle padded(ButtonStyle? style) =>
          (style ?? const ButtonStyle()).copyWith(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: labelPadding),
            ),
          );
      return Theme(
        data: theme.copyWith(
          filledButtonTheme: FilledButtonThemeData(
            style: padded(theme.filledButtonTheme.style),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: padded(theme.outlinedButtonTheme.style),
          ),
          textButtonTheme: TextButtonThemeData(
            style: padded(TextButtonTheme.of(context).style),
          ),
        ),
        child: Row(
          key: const ValueKey('dialog-buttons-row'),
          children: [
            for (var i = 0; i < ordered.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpacing.sm),
              Expanded(flex: widths[i].round(), child: ordered[i]),
            ],
          ],
        ),
      );
    }
    return Column(
      key: const ValueKey('dialog-buttons-stacked'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < mainFirst.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          mainFirst[i],
        ],
      ],
    );
  }
}

// A dialog's words when they can run longer than the dialog: they scroll,
// fading at an edge while there is more past it.
class DialogScrollBody extends StatelessWidget {
  const DialogScrollBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ScrollEdgeFade(child: SingleChildScrollView(child: child));
  }
}

// Flutter's dialogs shrink their own side and top padding as the text grows
// (to a third at 2x). These undo that, so a dialog keeps the same padding at
// every text size: 24 dp at the sides (20 on compact screens) and top, and a
// gap between the words and the buttons.
double _shrink(BuildContext context) {
  const size = 14.0;
  final scale = MediaQuery.textScalerOf(context).scale(size) / size;
  return lerpDouble(1.0, 1.0 / 3.0, scale.clamp(1.0, 2.0) - 1.0)!;
}

// Whether each of a dropdown's [labels] fits on one line of a field as wide as
// a dialog.
bool fitsDialogField(BuildContext context, Iterable<String> labels) {
  // The field's side padding and its arrow.
  final room = DialogButtons.dialogRow(context) - AppSpacing.md * 2 - 28;
  return labels.every((label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width <= room;
  });
}

double dialogSide(BuildContext context) => LargeText.isCompact(context)
    ? AppSpacing.lg - AppSpacing.xs
    : AppSpacing.lg;

EdgeInsets dialogTitlePadding(BuildContext context) {
  final shrink = _shrink(context);
  final side = dialogSide(context) / shrink;
  return EdgeInsets.fromLTRB(side, AppSpacing.lg / shrink, side, 0);
}

EdgeInsets dialogContentPadding(BuildContext context) {
  final side = dialogSide(context) / _shrink(context);
  return EdgeInsets.fromLTRB(side, AppSpacing.md, side, AppSpacing.sm);
}
