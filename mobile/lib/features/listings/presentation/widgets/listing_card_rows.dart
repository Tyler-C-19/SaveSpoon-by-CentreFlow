import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/listing.dart';
import 'listing_card.dart';

// Listing cards in rows, two or more a row, or one with large text or on a
// narrow screen. Each row is only as tall as its own cards, so one long name
// doesn't stretch every card.
class ListingCardRows extends StatelessWidget {
  const ListingCardRows({
    super.key,
    required this.listings,
    required this.cardBuilder,
    this.showBadges = true,
    this.inStallPane = false,
  });

  final List<Listing> listings;
  final Widget Function(Listing listing) cardBuilder;
  final bool showBadges;
  final bool inStallPane;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.crossAxisExtent;
      final columns = ListingCard.columnsFor(context, width);
      final cardWidth = ListingCard.cardWidthFor(width, columns);
      final rows = (listings.length / columns).ceil();
      return SliverList.separated(
        itemCount: rows,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, row) {
          final start = row * columns;
          final cards = listings.sublist(
            start,
            math.min(start + columns, listings.length),
          );
          return SizedBox(
            height: ListingCard.heightFor(
              context,
              width: cardWidth,
              listings: cards,
              showBadges: showBadges,
              inStallPane: inStallPane,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, listing) in cards.indexed) ...[
                  if (index > 0) const SizedBox(width: AppSpacing.sm),
                  SizedBox(width: cardWidth, child: cardBuilder(listing)),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}
