import 'package:flutter/material.dart';

import 'dart:math' as math;

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../domain/listing.dart';
import '../../../map/presentation/widgets/distance_pill.dart';
import 'listing_card.dart';
import 'listing_image.dart';
import 'quick_add_button.dart' show ListingActions;

class SearchResultRow extends StatelessWidget {
  const SearchResultRow({
    super.key,
    required this.listing,
    this.onTap,
    this.onShowVendor,
    this.onPressDown,
    this.actions,
  });

  // The photo is up to this wide, and never more than 40% of the row.
  static const double thumbnailSize = 140;
  static const double thumbnailShare = 0.4;
  // A row is never shorter than this, so a short name leaves space.
  static const double contentHeight = 140;

  // At large text or on a narrow phone the photo goes on top, across the
  // full width, at this share of the width and never taller than the cap.
  static const double stackedPhotoShare = 0.56;
  static const double stackedPhotoMax = 180;

  final Listing listing;
  final VoidCallback? onTap;
  // A long-press shows the stall.
  final VoidCallback? onShowVendor;
  // A finger touching the row, before it's a tap.
  final VoidCallback? onPressDown;
  // Buttons at the bottom right, such as the heart.
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );

    final text = Column(
      key: const ValueKey('search-result-text'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (listing.stallName != null)
          Text(
            'From ${listing.stallName}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
        _NameLine(listing: listing),
        const SizedBox(height: AppSpacing.xs),
        // Wraps onto a second line rather than shrink the price.
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              moneyLabel(listing.discountedPrice),
              softWrap: false,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.primary,
              ),
            ),
            Text(
              moneyLabel(listing.originalPrice),
              softWrap: false,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.textMuted,
                decoration: TextDecoration.lineThrough,
              ),
            ),
            if (listing.acceptsCard)
              Icon(
                Icons.credit_card,
                key: const ValueKey('card-accepted-icon'),
                size: LargeText.icon(context, ListingCard.cardIconSize),
                color: colors.primary,
                semanticLabel: cardAcceptedLabel,
              ),
            _Pill(
              text: 'Save ${listing.savePercent}%',
              color: AppColors.onWarning,
              fill: AppColors.warningPale,
              large: true,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        _besideActionsOf(
          context,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoLine(
                icon: Icons.schedule,
                text: pickupLabel(context, listing, compact: true),
                maxLines: null,
              ),
              if (listing.pickupAddress != null)
                _InfoLine(
                  icon: Icons.place_outlined,
                  text: listing.pickupAddress!,
                ),
            ],
          ),
          actions,
        ),
      ],
    );

    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('search-result-${listing.id}'),
        onTap: onTap,
        onLongPress: onShowVendor,
        onTapDown: onPressDown == null ? null : (_) => onPressDown!(),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: colors.outlineVariant),
          ),
          padding: const EdgeInsets.all(AppSpacing.sm),
          // The row is as tall as its words (never less than the photo's
          // usual size), and the photo fills its height. Stacked, the photo
          // sits above the words.
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (LargeText.isCompact(context)) {
                final height = math.min(
                  stackedPhotoMax,
                  constraints.maxWidth * stackedPhotoShare,
                );
                return Column(
                  key: const ValueKey('search-result-stacked'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: height,
                      child: _Thumbnail(
                        listing: listing,
                        width: constraints.maxWidth,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    text,
                  ],
                );
              }
              final share = constraints.maxWidth * thumbnailShare;
              final width = share < thumbnailSize ? share : thumbnailSize;
              return Stack(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: contentHeight),
                    child: Padding(
                      padding: EdgeInsets.only(left: width + AppSpacing.sm),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: 1,
                        heightFactor: 1,
                        child: text,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: width,
                    child: _Thumbnail(listing: listing, width: width),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// About the width "Tomorrow, 11:30 AM - 12:30 PM" needs beside its icon.
const double _infoRoom = 200;

// The pickup and address lines, with the buttons at their bottom right; when
// that would squeeze the lines, the buttons go under them instead.
Widget _besideActionsOf(BuildContext context, Widget lines, Widget? actions) {
  if (actions == null) return lines;
  return LayoutBuilder(
    builder: (context, constraints) {
      final room =
          constraints.maxWidth -
          ListingActions.widthOf(context) -
          AppSpacing.xs;
      if (LargeText.isLarge(context) ||
          room < _infoRoom * LargeText.iconScale(context)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            lines,
            Align(alignment: Alignment.centerRight, child: actions),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: lines),
          const SizedBox(width: AppSpacing.xs),
          actions,
        ],
      );
    },
  );
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.listing, required this.width});

  final Listing listing;
  final double width;

  @override
  Widget build(BuildContext context) {
    final badge = listing.badgeAt(DateTime.now());
    final photo = MediaQuery.of(context)
        .copyWith(textScaler: LargeText.ribbonScaler(context));
    return MediaQuery(
      data: photo,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          width: width,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primaryPale, AppColors.primarySoft],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ListingImage(
                url: listing.cardImageUrl,
                category: listing.category,
                iconSize: 96 * 0.45,
              ),
              if (badge != null)
                Positioned(
                  top: AppSpacing.sm,
                  left: 0,
                  right: AppSpacing.xs,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ListingRibbon(badge: badge, listing: listing),
                    ),
                  ),
                ),
              PhotoDistance(pin: listing.pickupLocation),
            ],
          ),
        ),
      ),
    );
  }
}

// Puts Non-Halal beside the name, or under it when both don't fit on one line.
class _NameLine extends StatelessWidget {
  const _NameLine({required this.listing});

  static const String nonHalal = 'Non-Halal';

  final Listing listing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nameStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    if (listing.isHalal != false) {
      return Text(
        listing.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: nameStyle,
      );
    }

    final pill = _Pill(
      key: const ValueKey('non-halal'),
      text: nonHalal,
      color: theme.colorScheme.onSurface,
      fill: AppColors.field,
    );
    final name = Text(
      listing.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: nameStyle,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        double widthOf(String text, TextStyle? style) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width;
        }

        final pillWidth =
            widthOf(nonHalal, _Pill.textStyle(context, null)) +
            AppSpacing.sm * 2;
        final fits =
            widthOf(listing.title, nameStyle) + AppSpacing.sm + pillWidth <=
            constraints.maxWidth;

        if (fits) {
          return Row(
            children: [
              Flexible(child: name),
              const SizedBox(width: AppSpacing.sm),
              pill,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [name, const SizedBox(height: 2), pill],
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.text,
    required this.color,
    required this.fill,
    this.large = false,
  });

  final String text;
  final Color color;
  final Color fill;
  // Easier to read beside a price: label size rather than the smallest text.
  final bool large;

  static TextStyle? textStyle(
    BuildContext context,
    Color? color, {
    bool large = false,
  }) =>
      (large
              ? Theme.of(context).textTheme.labelMedium
              : Theme.of(context).textTheme.labelSmall)
          ?.copyWith(color: color, fontWeight: FontWeight.w700);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(text, style: textStyle(context, color, large: large)),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text, this.maxLines = 3});

  final IconData icon;
  final String text;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    final size = LargeText.icon(context, 13);
    final line = MediaQuery.textScalerOf(context)
        .scale((style?.fontSize ?? 12) * (style?.height ?? 1.33));
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: math.max(line, size),
            child: Icon(icon, size: size, color: AppColors.textMuted),
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
          Expanded(
            child: Text.rich(
              highlightTomorrow(context, text, style),
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
