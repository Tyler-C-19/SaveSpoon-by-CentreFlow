import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../domain/order.dart';
import 'fold_switcher.dart';
import 'order_status_chip.dart';
import 'stall_rating_box.dart';
import '../../../payments/presentation/widgets/card_brand_mark.dart';

const String payAtPickupLabel = 'Pay at Pickup';

// "Today, 3:45 PM", "Yesterday, ..." or "Tomorrow, ...", otherwise the date.
String orderPlacedLabel(
  BuildContext context,
  DateTime placed, {
  DateTime? now,
}) {
  final localizations = MaterialLocalizations.of(context);
  final time = localizations.formatTimeOfDay(TimeOfDay.fromDateTime(placed));
  final day = dateBucketLabel(placed, now ?? DateTime.now());
  final named = const {'Today', 'Yesterday', 'Tomorrow'}.contains(day);
  return '${named ? day : localizations.formatShortMonthDay(placed)}, $time';
}

// "5:30 PM" when it's today, else "tomorrow, 5:30 PM" or the date.
String cancelUntilLabel(BuildContext context, DateTime until, DateTime now) {
  final sameDay =
      until.year == now.year &&
      until.month == now.month &&
      until.day == now.day;
  return sameDay
      ? MaterialLocalizations.of(context)
            .formatTimeOfDay(TimeOfDay.fromDateTime(until))
      : orderPlacedLabel(
          context,
          until,
          now: now,
        ).replaceFirst('Tomorrow', 'tomorrow');
}

// A small muted note with an info icon, as used across the app.
class OrderNote extends StatelessWidget {
  const OrderNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 16, color: AppColors.textMuted),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }
}

// Just the time, for a card under a header that already names its day.
String orderPlacedTimeLabel(BuildContext context, DateTime placed) =>
    MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(placed));

// A long item name stops at this many lines with an ellipsis.
const int orderTitleMaxLines = 3;

// Buckets that collapse behind a summary card instead of listing every
// order, so a long history doesn't crowd the screen.
const Set<String> collapsibleDateBuckets = {'Older', 'Later'};

// Today / Yesterday / Tomorrow / This Week / Older / Later, relative to
// now. Covers both a past date (History, All) and a future one (Upcoming).
String dateBucketLabel(DateTime date, DateTime now) {
  final day = DateTime(date.year, date.month, date.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  if (diff > 0) return diff <= 6 ? 'This Week' : 'Later';
  return diff >= -6 ? 'This Week' : 'Older';
}

class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.order,
    required this.now,
    required this.onInfo,
    this.showPlacedDate = false,
    this.onShowQr,
    this.qrNote,
    this.onRate,
  });

  final Order order;
  final DateTime now;
  final VoidCallback onInfo;
  final bool showPlacedDate;
  // Shown as a Pickup QR button while the order has a code.
  final VoidCallback? onShowQr;
  // Says which other cards share this card's QR, e.g. "Same QR as Teh Tarik".
  final String? qrNote;
  // Opens the stars for a collected order.
  final VoidCallback? onRate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final placed = order.createdAt;
    final failed = order.paymentFailed;
    final showsRating =
        onRate != null &&
        order.status == 'completed' &&
        showsStallRating(
          rating: order.rating,
          rateUntil: order.rateUntil,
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
            // Measured outside IntrinsicHeight, which can't hold a
            // LayoutBuilder.
            child: LayoutBuilder(
              builder: (context, box) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The photo is at least square and as tall as the text.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // A cancelled order's photo is greyed, like a sold out
                        // listing.
                        Stack(
                          children: [
                            FoodThumbnail.fill(
                              category: order.category,
                              imageUrl: order.imageThumbUrl,
                              available: order.status != 'cancelled',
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
                                child: showsRating && order.rating == null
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
                                stage: order.stageAt(now),
                                chipMaxWidth: orderChipMaxWidth(box.maxWidth),
                                title: Text(
                                  order.itemName,
                                  key: const ValueKey('order-card-title'),
                                  maxLines: orderTitleMaxLines,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              OrderLine(
                                icon: Icons.storefront_outlined,
                                text: order.stallName,
                              ),
                              OrderLine(
                                icon: Icons.shopping_bag_outlined,
                                text: 'Quantity: ${order.quantity}',
                              ),
                              // A failed payment has no pickup; its line says
                              // what happened with the card.
                              if (failed)
                                OrderLine(
                                  key: const ValueKey('order-payment-failure'),
                                  icon: Icons.credit_card_off_outlined,
                                  text: order.paymentFailureText,
                                  color: colors.error,
                                )
                              else
                                OrderLine(
                                  icon: Icons.schedule,
                                  text: pickupRangeLabel(
                                    context,
                                    order.pickupStart,
                                    order.pickupEnd,
                                  ),
                                ),
                              // Folds in once collected, while it can be
                              // rated: one more line like the others.
                              FoldSwitcher(
                                child: showsRating && order.rating != null
                                    ? CardRatingLine(
                                        key: const ValueKey(
                                          'card-rating-shown',
                                        ),
                                        rating: order.rating!,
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
                    total: order.totalPrice,
                    // The same small payment line as vendor cards.
                    // A failed payment's red line above says it all.
                    paymentText: order.paymentStatus == 'payment_failed'
                        ? null
                        : order.paymentLineText,
                    paymentOrder: order,
                  ),
                  // The QR button folds away when the order closes.
                  _QrFold(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (onShowQr != null) ...[
                          if (qrNote case final note?) ...[
                            const SizedBox(height: AppSpacing.sm),
                            OrderLine(icon: Icons.qr_code_2, text: note),
                          ],
                          const SizedBox(height: AppSpacing.sm),
                          FilledButton.tonalIcon(
                            key: ValueKey('order-card-qr-${order.id}'),
                            onPressed: onShowQr,
                            icon: const Icon(Icons.qr_code_2),
                            label: const Text('Show Pickup QR'),
                          ),
                        ],
                      ],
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

// Folds [child] to its new height over 300 ms. With reduced motion it just
// shows the child: a zero-length AnimatedSize throws when its size changes.
class _QrFold extends StatelessWidget {
  const _QrFold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

// The widest the status chip beside a card's title may be, for a card
// [cardWidth] wide inside its padding: 45% of the text column.
double orderChipMaxWidth(double cardWidth) =>
    (cardWidth - FoodThumbnail.fillSize - AppSpacing.sm) * 0.45;

// An order card's title with its status chip on the right. The chip takes
// only its own width, up to [chipMaxWidth], and shrinks its text past that,
// so a long title wraps beside it instead of pushing it off the card.
class OrderTitleRow extends StatelessWidget {
  const OrderTitleRow({
    super.key,
    required this.title,
    required this.stage,
    required this.chipMaxWidth,
    this.animateChange = false,
  });

  final Widget title;
  final OrderStage stage;
  final double chipMaxWidth;
  // Cross-fades the chip when the status changes (customer cards).
  final bool animateChange;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: title),
        const SizedBox(width: AppSpacing.xs),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: chipMaxWidth),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topRight,
            child: animateChange
                ? AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 300),
                    child: OrderStatusChip(key: ValueKey(stage), stage: stage),
                  )
                : OrderStatusChip(stage: stage),
          ),
        ),
      ],
    );
  }
}

// An order card's bottom line: when it was placed on the left, the total on
// the right.
class OrderTotalRow extends StatelessWidget {
  const OrderTotalRow({
    super.key,
    required this.placedText,
    required this.total,
    this.paymentText,
    this.paymentOrder,
  });

  final String? placedText;
  final double total;
  // The vendor card's payment line under the placed time: "Paid",
  // "Pay at Pickup", "Refund Pending" or "Refunded".
  final String? paymentText;
  // The customer's own order, so its line shows the card's logo.
  final Order? paymentOrder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (placedText != null)
                Text(
                  'Placed $placedText',
                  key: const ValueKey('order-placed'),
                  style: muted,
                ),
              if (paymentText case final payment?)
                if (paymentOrder case final order?)
                  PaymentMethodText(
                    key: const ValueKey('order-payment'),
                    method: order.paymentMethod,
                    status: order.paymentStatus,
                    cardBrand: order.cardBrand,
                    cardLast4: order.cardLast4,
                    maxLines: 1,
                    logoHeight: 16,
                    style: payment.startsWith('Paid')
                        ? muted?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          )
                        : muted,
                  )
                else
                  Text(
                    payment,
                    key: const ValueKey('order-payment'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: payment.startsWith('Paid')
                        ? muted?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          )
                        : muted,
                  ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(child: Text('Total', style: muted)),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    moneyLabel(total),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// A header shown above the first of a run of orders from the same date
// bucket (Today, Yesterday, This Week, ...).
class OrderDateHeader extends StatelessWidget {
  const OrderDateHeader({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(fontWeight: FontWeight.w700, color: AppColors.textMuted),
      ),
    );
  }
}

// A single row standing in for a whole Older/Later bucket, so a long
// history doesn't load the screen with cards up front. Tapping expands it
// into the full cards in place.
class OrderGroupSummary extends StatelessWidget {
  const OrderGroupSummary({
    super.key,
    required this.count,
    required this.onTap,
    this.more = false,
  });

  final int count;
  final VoidCallback onTap;
  // Stands for the rest of a bucket whose first cards are already shown.
  final bool more;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.sm + AppSpacing.xs,
            ),
            child: Row(
              children: [
                Icon(Icons.history, size: 20, color: AppColors.textMuted),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    '$count ${more ? 'more ' : ''}${count == 1 ? 'order' : 'orders'}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                Icon(Icons.expand_more, size: 20, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OrderLine extends StatelessWidget {
  const OrderLine({
    super.key,
    required this.icon,
    required this.text,
    this.color = AppColors.textMuted,
    this.maxLines,
  });

  final IconData icon;
  final String text;
  final Color color;
  // Ends the text with "…" past this many lines; null wraps freely.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
