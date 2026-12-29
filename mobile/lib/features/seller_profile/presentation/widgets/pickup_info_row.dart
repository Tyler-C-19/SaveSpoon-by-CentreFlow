import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../map/presentation/widgets/distance_pill.dart'
    show distanceAwayFrom;
import '../../domain/geo_point.dart';
import 'text_with_action.dart';

// An info line: small label, the value, and for a pin how far away it is.
// Its pill sits at the right of the last line (the distance, or the value
// when there's no distance) when both fit, and on its own line under them
// when they don't, at any text size. The pill never pushes the words apart.
class PickupInfoRow extends StatelessWidget {
  const PickupInfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.actionKey,
    this.distanceTo,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final Key? actionKey;
  // A pin: "350 m away" shows under the value.
  final GeoPoint? distanceTo;

  static double _textWidth(
    BuildContext context,
    String text,
    TextStyle? style,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actionLabel = this.actionLabel;
    final onAction = this.onAction;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final distanceStyle = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.primary,
      fontWeight: FontWeight.w600,
    );
    final away = distanceAwayFrom(context, distanceTo);
    final pill = actionLabel != null && onAction != null
        ? ActionPill(
            key: actionKey,
            label: actionLabel,
            icon: actionIcon,
            onTap: onAction,
          )
        : null;
    final distanceIcon = LargeText.icon(context, 14);
    final distanceGap = LargeText.gap(context, AppSpacing.xs);
    final valueLine = Text(value, style: valueStyle);
    final distanceLine = away == null
        ? null
        : Row(
            key: const ValueKey('distance-line'),
            children: [
              Icon(
                Icons.near_me_outlined,
                size: distanceIcon,
                color: AppColors.primary,
              ),
              SizedBox(width: distanceGap),
              Flexible(child: Text(away, style: distanceStyle)),
            ],
          );
    final lastWidth = away == null
        ? _textWidth(context, value, valueStyle)
        : distanceIcon + distanceGap + _textWidth(context, away, distanceStyle);
    final lastHeight = away == null
        ? FirstLineIcon.lineHeight(context, valueStyle)
        : math.max(
            distanceIcon,
            FirstLineIcon.lineHeight(context, distanceStyle),
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: TwoLineIcon(
            icon,
            color: theme.colorScheme.primary,
            titleStyle: labelStyle,
            lineStyle: valueStyle,
          ),
        ),
        SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
        Expanded(
          child: _WithPill(
            lines: [
              Text(label, style: labelStyle),
              if (distanceLine == null)
                valueLine
              else ...[
                valueLine,
                const SizedBox(height: AppSpacing.xs),
                distanceLine,
              ],
            ],
            lastWidth: lastWidth,
            lastHeight: lastHeight,
            pill: pill,
          ),
        ),
      ],
    );
  }
}

// [lines] with [pill] at the right of the last one when both fit, otherwise
// close under it. Only the green pill counts towards the height; the rest of
// its tap area reaches over the words and the space around the row.
class _WithPill extends StatelessWidget {
  const _WithPill({
    required this.lines,
    required this.lastWidth,
    required this.lastHeight,
    required this.pill,
  });

  static const double _underGap = AppSpacing.xs + 2;

  final List<Widget> lines;
  final double lastWidth;
  final double lastHeight;
  final ActionPill? pill;

  @override
  Widget build(BuildContext context) {
    final pill = this.pill;
    Widget words({double below = 0}) => Padding(
      padding: EdgeInsets.only(
        top: AppSpacing.sm,
        bottom: AppSpacing.sm + below,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: lines,
      ),
    );
    if (pill == null) return words();
    final pillWidth = pill.widthIn(context);
    final pillHeight = pill.heightIn(context);
    final tapHeight = math.max(ActionPill.minTapSize, pillHeight);
    return LayoutBuilder(
      builder: (context, box) {
        final beside = lastWidth + AppSpacing.sm + pillWidth <= box.maxWidth;
        final middle = AppSpacing.sm + (beside ? lastHeight : pillHeight) / 2;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            words(below: beside ? 0 : _underGap + pillHeight),
            PositionedDirectional(
              start: beside ? null : 0,
              end: beside ? 0 : null,
              bottom: middle - tapHeight / 2,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth),
                child: pill,
              ),
            ),
          ],
        );
      },
    );
  }
}
