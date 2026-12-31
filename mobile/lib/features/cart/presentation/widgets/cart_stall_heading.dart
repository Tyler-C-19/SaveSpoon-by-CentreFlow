import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/external_links.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/plain_words_tap.dart';
import '../../../orders/presentation/widgets/order_card.dart' show LineIcon;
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
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    final VoidCallback? openStall = items.isEmpty
        ? null
        : () => showVendorPaneFor(
            context,
            listingId: items.first.listingId,
            stallName: stallName,
            itemName: items.first.itemName,
          );
    Widget heading({bool lightened = false}) => TextWithAction(
      text: 'From $stallName',
      maxLines: 2,
      style: Theme.of(context).textTheme.titleSmall,
      onTextTap: openStall,
      padLink: !takesCard,
      textLightened: lightened,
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
          ? heading()
          // Both lines together make one tap area of at least 48 dp, so the
          // lines keep their normal spacing.
          : PlainWordsTap.builder(
              key: ValueKey('cart-stall-heading-$stallName'),
              onTap: openStall,
              builder: (pressed) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading(lightened: pressed),
                    Row(
                      key: ValueKey('cart-card-accepted-$stallName'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LineIcon(
                          Icons.credit_card,
                          base: 14,
                          color: AppColors.textMuted,
                          style: muted,
                        ),
                        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
                        Flexible(
                          child: Text('Card Payment Accepted', style: muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
