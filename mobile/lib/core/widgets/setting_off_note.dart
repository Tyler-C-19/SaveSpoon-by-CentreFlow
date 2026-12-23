import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/large_text.dart';
import 'first_line_icon.dart';

// A phone setting SaveSpoon needs (notifications, location), laid out like
// the On rows beside it: icon, small label, On or Off, what Off means, and
// the way to change it at the right. The button goes under the
// words when the row is narrow or the text is large.
class SettingOffNote extends StatelessWidget {
  const SettingOffNote({
    super.key,
    required this.icon,
    required this.label,
    this.value = 'Off',
    this.caption,
    this.actionLabel,
    this.onAction,
    this.actionKey,
  });

  final IconData icon;
  final String label;
  final String value;
  // What being off means, in a few words.
  final String? caption;
  // Without these, just the status: no button.
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: labelStyle),
        Text(value),
        if (caption case final caption?) Text(caption, style: labelStyle),
      ],
    );
    final action = actionLabel;
    if (action == null || onAction == null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TwoLineIcon(icon, color: AppColors.textMuted, titleStyle: labelStyle),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(child: words),
        ],
      );
    }
    // 40 dp to see, 48 dp to tap. Under the words, its label lines up with
    // them.
    Widget button({required bool under}) => TextButton(
      key: actionKey,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: under
            ? const EdgeInsets.only(right: AppSpacing.sm)
            : const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
      onPressed: onAction,
      child: Text(action, textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, box) {
        // Beside the words only while they keep at least 160 dp.
        final style = Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontWeight: FontWeight.w600);
        final painter = TextPainter(
          text: TextSpan(text: action, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final buttonWidth = math.max(48.0, painter.width + AppSpacing.sm * 2);
        painter.dispose();
        final iconWidth = LargeText.icon(context, 20);
        final wordsWidth =
            box.maxWidth -
            iconWidth -
            LargeText.gap(context, AppSpacing.sm) -
            LargeText.gap(context, AppSpacing.xs) -
            buttonWidth;
        final under = wordsWidth < 160 || LargeText.isLarge(context);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TwoLineIcon(
              icon,
              color: AppColors.textMuted,
              titleStyle: labelStyle,
            ),
            SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
            Expanded(
              child: under
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      // Its tap area reaches 4 dp above its 40 dp look,
                      // so it stays tucked up to the words.
                      children: [
                        words,
                        Transform.translate(
                          offset: const Offset(0, -4),
                          child: button(under: true),
                        ),
                      ],
                    )
                  : words,
            ),
            if (!under) ...[
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
              button(under: false),
            ],
          ],
        );
      },
    );
  }
}
