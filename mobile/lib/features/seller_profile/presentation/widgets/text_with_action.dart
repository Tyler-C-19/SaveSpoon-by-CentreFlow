import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/plain_words_tap.dart';

// A small green button such as Directions or Call.
class ActionPill extends StatelessWidget {
  const ActionPill({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.filled = true,
  });

  static const double _iconSize = 16;
  static const double minTapSize = 48;

  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  // False draws only the icon and words, with no green background.
  final bool filled;

  static TextStyle? _labelStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.labelMedium?.copyWith(
      color: AppColors.primaryOnTint,
      fontWeight: FontWeight.w700,
    );
  }

  // How wide the pill draws, so a line can tell whether it fits beside text.
  double widthIn(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: _labelStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    final iconWidth = icon == null
        ? 0
        : LargeText.icon(context, _iconSize) +
              LargeText.gap(context, AppSpacing.xs);
    return width + iconWidth + AppSpacing.sm * 2;
  }

  // How tall the pill draws, without the rest of its tap area.
  double heightIn(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: _labelStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    final iconHeight = icon == null ? 0.0 : LargeText.icon(context, _iconSize);
    return math.max(line, iconHeight) + AppSpacing.xs * 2;
  }

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: LargeText.icon(context, _iconSize),
              color: AppColors.primaryOnTint,
            ),
            SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
          ],
          Flexible(child: Text(label, style: _labelStyle(context))),
        ],
      ),
    );
    // The pill keeps its small look; the area around it that takes a tap is
    // at least 48 dp tall.
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minTapSize),
          child: Center(
            widthFactor: 1,
            child: Material(
              color: filled ? AppColors.primarySoft : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: filled
                  ? InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      onTap: onTap,
                      child: content,
                    )
                  : PlainWordsTap(onTap: onTap, child: content),
            ),
          ),
        ),
      ),
    );
  }
}

// Text with its button at the right end of the same line, or on its own line
// at the right when both don't fit. With [onTextTap] the text is a link too,
// in the brand colour with an arrow after it.
class TextWithAction extends StatelessWidget {
  const TextWithAction({
    super.key,
    required this.text,
    this.style,
    this.action,
    this.onTextTap,
    this.padLink = true,
    this.textLightened = false,
    this.maxLines,
  });

  static const double _arrowSize = 18;

  final String text;
  final TextStyle? style;
  final ActionPill? action;
  final VoidCallback? onTextTap;
  // False when a larger tap area around this already reaches 48 dp.
  final bool padLink;
  // Shows the text pressed while a larger tap area around this is.
  final bool textLightened;
  // Longer text ends in an ellipsis.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    final onTextTap = this.onTextTap;
    final primary = Theme.of(context).colorScheme.primary;
    Text words(TextStyle? style) => Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
    final label = onTextTap == null
        ? words(style)
        : PlainWordsTap(
            key: const ValueKey('text-with-action-link'),
            onTap: onTextTap,
            lightened: textLightened,
            // At least 48 dp tall, so the link is easy to tap.
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: padLink ? ActionPill.minTapSize : 0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: words(style?.copyWith(color: primary))),
                  Icon(
                    Icons.chevron_right,
                    size: LargeText.icon(context, _arrowSize),
                    color: primary,
                  ),
                ],
              ),
            ),
          );
    if (action == null) {
      return onTextTap == null
          ? label
          : Align(alignment: Alignment.centerLeft, child: label);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final textWidth = painter.width;
        painter.dispose();
        final arrow = onTextTap == null
            ? 0
            : LargeText.icon(context, _arrowSize);
        final fits =
            textWidth + arrow + AppSpacing.sm + action.widthIn(context) <=
            constraints.maxWidth;

        if (fits) {
          return Row(
            children: [
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: label),
              ),
              const SizedBox(width: AppSpacing.sm),
              action,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: label),
            const SizedBox(height: AppSpacing.xs),
            Align(alignment: Alignment.centerRight, child: action),
          ],
        );
      },
    );
  }
}
