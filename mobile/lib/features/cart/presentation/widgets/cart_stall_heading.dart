import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/external_links.dart';
import '../../../payments/data/card_payments.dart';
import '../../../seller_profile/presentation/widgets/text_with_action.dart';
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../../domain/cart.dart';

// Directions sits at the right, under a stall name too long to share a line.
class CartStallHeading extends StatelessWidget {
  const CartStallHeading({
    super.key,
    required this.stallName,
    required this.items,
  });

  final String stallName;
  final List<CartItem> items;

  @override
  Widget build(BuildContext context) {
    final pinned = items.where((item) => item.pickupLocation != null);
    final item = pinned.isEmpty ? null : pinned.first;
    final location = item?.pickupLocation;
    // Shown once the app can take cards.
    final takesCard =
        context.read<CardPayments?>() != null &&
        items.any((entry) => entry.acceptsCard);
    final heading = TextWithAction(
      text: 'From $stallName',
      style: Theme.of(context).textTheme.titleSmall,
      onTextTap: items.isEmpty
          ? null
          : () => showVendorPaneFor(
              context,
              listingId: items.first.listingId,
              stallName: stallName,
              itemName: items.first.itemName,
            ),
      action: location == null
          ? null
          : ActionPill(
              key: ValueKey('cart-find-on-maps-$stallName'),
              label: directionsLabel,
              icon: directionsIcon,
              filled: false,
              onTap: () => openDirections(
                lat: location.lat,
                lng: location.lng,
                placeId: item?.pickupPlaceId,
                address: item?.pickupAddress,
                context: context,
              ),
            ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: !takesCard
          ? heading
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                Row(
                  key: ValueKey('cart-card-accepted-$stallName'),
                  children: [
                    const Icon(
                      Icons.credit_card,
                      size: 14,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        'Card Payment accepted',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.textMuted),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
