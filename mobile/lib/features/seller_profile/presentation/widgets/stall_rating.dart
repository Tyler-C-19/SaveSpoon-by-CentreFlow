import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';

const Color ratingStarColor = AppColors.primary;

// A stall's average shows once it has this many ratings; fewer would swing
// too much from one visit.
const int ratingsShownFrom = 3;

// "12,840": digits in groups of three.
String groupDigits(int value) {
  final digits = value.abs().toString();
  final groups = <String>[];
  for (var end = digits.length; end > 0; end -= 3) {
    groups.insert(0, digits.substring(end - 3 < 0 ? 0 : end - 3, end));
  }
  return '${value < 0 ? '-' : ''}${groups.join(',')}';
}

String _ratings(int count) =>
    count == 1 ? '1 rating' : '${groupDigits(count)} ratings';

bool stallRatingShown(double? average, int count) =>
    average != null && count >= ratingsShownFrom;

// "4.6 · 12 ratings", "New · 2 ratings" or "No ratings yet".
String stallRatingText(double? average, int count) {
  if (stallRatingShown(average, count)) {
    return '${average!.toStringAsFixed(1)} · ${_ratings(count)}';
  }
  if (count > 0) return 'New · ${_ratings(count)}';
  return 'No ratings yet';
}

String stallRatingLabel(double? average, int count) {
  if (stallRatingShown(average, count)) {
    return 'Rated ${average!.toStringAsFixed(1)} out of 5 from '
        '${_ratings(count)}';
  }
  if (count > 0) return 'New stall, ${_ratings(count)} so far';
  return 'No ratings yet';
}

// A star and the stall's rating, muted until there are enough ratings to
// show an average. The words wrap under each other when the line is narrow,
// and the star stays beside the first line.
class StallRatingLine extends StatelessWidget {
  const StallRatingLine({
    super.key,
    required this.average,
    required this.count,
    this.center = false,
    this.style,
  });

  final double? average;
  final int count;
  final bool center;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = stallRatingShown(average, count);
    final textStyle = DefaultTextStyle.of(context).style
        .merge(style ?? theme.textTheme.bodyMedium)
        .copyWith(
          color: shown ? null : AppColors.textMuted,
          fontWeight: shown ? FontWeight.w600 : null,
        );
    final text = stallRatingText(average, count);
    // The star is centred on the first line of text at any text size.
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final lineHeight = painter.height;
    painter.dispose();
    final starSize = LargeText.icon(context, 18);
    // Its drawing starts a little inside its box, so it is pulled back to
    // line up with the text above it.
    final inset = starSize / 12;
    return Semantics(
      label: stallRatingLabel(average, count),
      excludeSemantics: true,
      child: Row(
        key: const ValueKey('stall-rating-text'),
        mainAxisSize: center ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: lineHeight > starSize ? lineHeight : starSize,
            child: Padding(
              padding: EdgeInsets.only(right: AppSpacing.xs - inset),
              child: Transform.translate(
                offset: Offset(-inset, 0),
                child: Center(
                  child: Icon(
                    shown ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: starSize,
                    color: shown ? ratingStarColor : AppColors.textMuted,
                  ),
                ),
              ),
            ),
          ),
          // A new average cross-fades in place; the star stays still.
          Flexible(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 350),
              layoutBuilder: (current, previous) => Stack(
                alignment: AlignmentDirectional.topStart,
                children: [...previous, ?current],
              ),
              child: Padding(
                key: ValueKey(text),
                padding: EdgeInsets.only(
                  top: lineHeight < starSize ? (starSize - lineHeight) / 2 : 0,
                ),
                child: Text(
                  text,
                  textAlign: center ? TextAlign.center : TextAlign.start,
                  style: textStyle,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
