import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/dialog_buttons.dart';

// The width [text] takes on one line in [style] at the phone's text size.
double textWidthOf(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

// Keeps "RM" with its amount and "AM"/"PM" with its time, so a line never
// breaks between them.
String keepTogether(String text) => text
    .replaceAll('RM ', 'RM\u00A0')
    .replaceAllMapped(
      RegExp(r'(\d)[ \u202F](AM|PM|am|pm)'),
      (m) => '${m[1]}\u00A0${m[2]}',
    );

// The height of one line of [style] at the phone's text size.
double lineHeightOf(BuildContext context, TextStyle? style) {
  final merged = DefaultTextStyle.of(context).style.merge(style);
  final size = merged.fontSize ?? 14;
  return MediaQuery.textScalerOf(context).scale(size) * (merged.height ?? 1.43);
}

// Two buttons laid out by [DialogButtons], [main] at the end or on top.
class ButtonPair extends StatelessWidget {
  const ButtonPair({
    super.key,
    required this.main,
    required this.other,
    this.labels,
    this.width,
  });

  final Widget main;
  final Widget other;
  final List<String>? labels;
  final double? width;

  @override
  Widget build(BuildContext context) => DialogButtons(
    mainFirst: [main, other],
    labels: labels?.reversed.toList(),
    width: width,
  );
}

// Two text buttons in equal halves, [other] left and [main] right, while each
// label fits its half on one line; otherwise stacked full width with [main]
// on top.
class TextButtonPair extends StatelessWidget {
  const TextButtonPair({
    super.key,
    required this.main,
    required this.mainLabel,
    required this.other,
    required this.otherLabel,
  });

  final Widget main;
  final String mainLabel;
  final Widget other;
  final String otherLabel;

  // A text button's padding on each side.
  static const double _padding = 12;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge?.merge(
      theme.textButtonTheme.style?.textStyle?.resolve(const {}),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final half = (box.maxWidth - AppSpacing.sm) / 2;
        final widest = [
          textWidthOf(context, mainLabel, style),
          textWidthOf(context, otherLabel, style),
        ].reduce((a, b) => a > b ? a : b);
        if (widest + _padding * 2 + 4 <= half) {
          return Row(
            key: const ValueKey('text-button-pair-row'),
            children: [
              Expanded(child: other),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: main),
            ],
          );
        }
        return Column(
          key: const ValueKey('text-button-pair-stacked'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [main, other],
        );
      },
    );
  }
}

// An icon with a line of text beside it, the icon level with the first line
// and both growing with the text size.
class IconNote extends StatelessWidget {
  const IconNote({
    super.key,
    required this.icon,
    required this.text,
    this.style,
    this.color = AppColors.textMuted,
    this.iconSize = 16,
    this.textKey,
    this.maxLines,
  });

  final IconData icon;
  final String text;
  final TextStyle? style;
  final Color color;
  final double iconSize;
  final Key? textKey;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final textStyle =
        style ?? Theme.of(context).textTheme.bodySmall?.copyWith(color: color);
    final size = LargeText.icon(context, iconSize);
    final line = lineHeightOf(context, textStyle);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: line > size ? line : size,
          child: Icon(icon, size: size, color: color),
        ),
        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
        Expanded(
          child: Text(
            keepTogether(text),
            key: textKey,
            style: textStyle,
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// A page title with one action button at its right, kept on one line: the
// button shows its label when the title fits beside it, otherwise only its
// icon (with the label as its tooltip). When even a word of the title won't
// fit beside the icon, the button goes under the title and fills the row.
class HeadingWithAction extends StatelessWidget {
  const HeadingWithAction({
    super.key,
    required this.title,
    required this.style,
    required this.label,
    required this.button,
    required this.iconButton,
  });

  final String title;
  final TextStyle? style;
  final String label;
  // The button with its label.
  final Widget button;
  // The same action as an icon-only button.
  final Widget iconButton;

  static const double iconButtonSize = 48;

  static double buttonWidthOf(BuildContext context, String label) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge?.merge(
      theme.outlinedButtonTheme.style?.textStyle?.resolve(const {}),
    );
    return textWidthOf(context, label, style) +
        LargeText.buttonIcon(context) +
        AppSpacing.sm +
        AppSpacing.md * 2;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final titleWidth = textWidthOf(context, title, style);
        final widestWord = [
          for (final word in title.split(' '))
            textWidthOf(context, word, style),
        ].fold<double>(0, (a, b) => a > b ? a : b);
        final heading = Text(title, style: style);
        if (titleWidth + AppSpacing.sm + buttonWidthOf(context, label) <=
            width) {
          return Row(
            key: const ValueKey('heading-action-labelled'),
            children: [
              Expanded(child: heading),
              const SizedBox(width: AppSpacing.sm),
              button,
            ],
          );
        }
        if (widestWord + AppSpacing.sm + iconButtonSize <= width) {
          return Row(
            key: const ValueKey('heading-action-icon'),
            children: [
              Expanded(child: heading),
              const SizedBox(width: AppSpacing.sm),
              iconButton,
            ],
          );
        }
        return Column(
          key: const ValueKey('heading-action-stacked'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            const SizedBox(height: AppSpacing.sm),
            button,
          ],
        );
      },
    );
  }
}
