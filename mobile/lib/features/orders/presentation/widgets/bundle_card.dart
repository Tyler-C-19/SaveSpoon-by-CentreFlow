import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../domain/order_bundle.dart';
import 'fold_switcher.dart';
import 'order_card.dart';
import 'stall_rating_box.dart';

// A bundle card names at most this many items, then "… N more".
const int bundleItemLines = 2;

// "1 item" or "3 items": how many things were ordered from the stall.
String bundleItemCount(OrderBundle bundle) =>
    bundle.orders.length == 1 ? '1 item' : '${bundle.orders.length} items';

// One card for a checkout's items from one stall: the stall, its items, one
// total and one pickup QR. Tapping it opens the bundle's details.
class BundleCard extends StatelessWidget {
  const BundleCard({
    super.key,
    required this.bundle,
    required this.now,
    required this.onInfo,
    this.showPlacedDate = false,
    this.onShowQr,
    this.onRate,
  });

  final OrderBundle bundle;
  final DateTime now;
  final VoidCallback onInfo;
  final bool showPlacedDate;
  // Shown as a Pickup QR button while an item still has the code.
  final VoidCallback? onShowQr;
  // Opens the stars for the visit once an item is collected.
  final VoidCallback? onRate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lead = bundle.lead;
    final placed = bundle.placedAt;
    final allCancelled = bundle.allCancelled;
    final failed = bundle.orders.every((order) => order.paymentFailed);
    final payment = bundle.paymentOrder;
    final showsRating =
        onRate != null &&
        bundle.rateOrder != null &&
        showsStallRating(
          rating: bundle.rating,
          rateUntil: bundle.rateUntil,
          now: now,
        );

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onInfo,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: LayoutBuilder(
              builder: (context, box) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Greyed once nothing is left to collect, like a sold
                        // out listing.
                        Stack(
                          children: [
                            FoodThumbnail.fill(
                              category: lead.category,
                              imageUrl: lead.imageThumbUrl,
                              available: !allCancelled,
                            ),

                            // Until rated, a ribbon on the photo asks for the
                            // stars; it fades away once they're given.
                            Positioned(
                              top: 0,
                              left: 0,
                              right: AppSpacing.xs,
                              child: AnimatedSwitcher(
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : FoldSwitcher.duration,
                                child: showsRating && bundle.rating == null
                                    ? RateRibbon(
                                        key: const ValueKey('card-rate'),
                                        onTap: onRate!,
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OrderTitleRow(
                                animateChange: true,
                                stage: bundle.stageAt(now),
                                chipMaxWidth: orderChipMaxWidth(box.maxWidth),
                                title: Text(
                                  bundle.stallName,
                                  key: const ValueKey('bundle-card-title'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              OrderLine(
                                key: const ValueKey('bundle-card-count'),
                                icon: Icons.receipt_long_outlined,
                                text: bundleItemCount(bundle),
                              ),
                              for (final order in bundle.orders.take(
                                bundleItemLines,
                              ))
                                OrderLine(
                                  key: ValueKey('bundle-card-item-${order.id}'),
                                  icon: Icons.shopping_bag_outlined,
                                  maxLines: 1,
                                  text:
                                      '${order.quantity} x ${order.itemName}'
                                      '${order.status == 'cancelled' && !allCancelled ? ' · Cancelled' : ''}',
                                ),
                              if (bundle.orders.length > bundleItemLines)
                                OrderLine(
                                  key: const ValueKey('bundle-card-more'),
                                  icon: Icons.more_horiz,
                                  text:
                                      '… ${bundle.orders.length - bundleItemLines} more',
                                ),
                              if (failed)
                                OrderLine(
                                  key: const ValueKey('order-payment-failure'),
                                  icon: Icons.credit_card_off_outlined,
                                  text: lead.paymentFailureText,
                                  color: colors.error,
                                )
                              else
                                OrderLine(
                                  icon: Icons.schedule,
                                  text: bundle.sharesPickup
                                      ? pickupRangeLabel(
                                          context,
                                          lead.pickupStart,
                                          lead.pickupEnd,
                                        )
                                      : 'Pickup times differ',
                                ),
                              // Folds in once collected, while it can be
                              // rated: one more line like the others.
                              FoldSwitcher(
                                child: showsRating && bundle.rating != null
                                    ? CardRatingLine(
                                        key: const ValueKey(
                                          'card-rating-shown',
                                        ),
                                        rating: bundle.rating!,
                                      )
                                    : const SizedBox(
                                        key: ValueKey('card-rating-none'),
                                        width: double.infinity,
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Divider(height: 1, color: colors.outlineVariant),
                  const SizedBox(height: AppSpacing.sm),
                  OrderTotalRow(
                    placedText: placed == null
                        ? null
                        : showPlacedDate
                        ? orderPlacedLabel(context, placed, now: now)
                        : orderPlacedTimeLabel(context, placed),
                    total: bundle.totalPrice,
                    paymentText: failed ? null : payment.paymentLineText,
                    paymentOrder: payment,
                  ),
                  // The QR button folds away once nothing is left to collect.
                  FoldSwitcher(
                    child: onShowQr == null
                        ? const SizedBox(
                            key: ValueKey('bundle-card-no-qr'),
                            width: double.infinity,
                          )
                        : Padding(
                            key: const ValueKey('bundle-card-qr'),
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: FilledButton.tonalIcon(
                              key: ValueKey('order-card-qr-${bundle.key}'),
                              onPressed: onShowQr,
                              icon: const Icon(Icons.qr_code_2),
                              label: const Text('Show Pickup QR'),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
