import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/presentation/widgets/icon_scale.dart';

const Color ratingStarColor = AppColors.primary;

// A stall's average shows once it has this many ratings; fewer would swing
// too much from one visit.
const int ratingsShownFrom = 3;

String _ratings(int count) => count == 1 ? '1 rating' : '$count ratings';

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
// show an average.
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
    final textStyle = (style ?? theme.textTheme.bodyMedium)?.copyWith(
      color: shown ? null : AppColors.textMuted,
      fontWeight: shown ? FontWeight.w600 : null,
    );
    // The star sits in the line of text, centred on the letters rather than
    // on the line's box, so it lines up at any text size. Its drawing starts a
    // little inside its box, so it is pulled back to line up with the text
    // above it.
    final starSize = 18 * iconScale(context);
    final inset = starSize / 12;
    return Semantics(
      label: stallRatingLabel(average, count),
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(right: AppSpacing.xs - inset),
                child: Transform.translate(
                  offset: Offset(-inset, 0),
                  child: Icon(
                    shown ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: starSize,
                    color: shown ? ratingStarColor : AppColors.textMuted,
                  ),
                ),
              ),
            ),
            // A new average cross-fades in place; the star stays still.
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 350),
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...previous, ?current],
                ),
                child: Text(
                  stallRatingText(average, count),
                  key: ValueKey(stallRatingText(average, count)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
              ),
            ),
          ],
        ),
        key: const ValueKey('stall-rating-text'),
        textAlign: center ? TextAlign.center : TextAlign.start,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textStyle,
      ),
    );
  }
}
