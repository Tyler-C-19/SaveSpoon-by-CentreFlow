import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/utils/money_format.dart';
import '../../../../core/widgets/quantity_stepper.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../orders/presentation/widgets/order_card.dart' show LineIcon;
import '../../domain/cart.dart';

class CartItemTile extends StatelessWidget {
  const CartItemTile({
    super.key,
    required this.item,
    required this.onQuantityChanged,
    required this.onRemove,
    this.maxQuantity,
  });

  static const double thumbnailSize = 72;

  final CartItem item;
  final ValueChanged<int>? onQuantityChanged;
  final VoidCallback? onRemove;
  // The cart's room for this item; the stock left caps it too.
  final int? maxQuantity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final start = item.pickupStart;
    final end = item.pickupEnd;
    final reason = item.reason;
    final address = item.pickupAddress;

    final tile = Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: item.available ? colors.surface : AppColors.unlisted,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: FoodThumbnail(
                  category: item.category,
                  imageUrl: item.imageThumbUrl,
                  size: thumbnailSize,
                  available: item.available,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.itemName,
                      key: const ValueKey('cart-item-name'),
                      style: theme.textTheme.titleMedium,
                    ),
                    if (reason != null)
                      Text(
                        reason,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.lowStock,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    if (address != null)
                      _InfoLine(
                        icon: Icons.location_on_outlined,
                        text: address,
                      ),
                    if (start != null && end != null)
                      _InfoLine(
                        icon: Icons.schedule,
                        text: pickupRangeLabel(context, start, end),
                      ),
                  ],
                ),
              ),
              // In its own column, so its tap area leaves no gap under the name.
              IconButton(
                tooltip: 'Remove ${item.itemName}',
                color: colors.error,
                icon: Icon(
                  Icons.delete_outline,
                  size: LargeText.icon(context, 20),
                ),
                onPressed: onRemove,
              ),
            ],
          ),
          for (final notice in item.notices)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                notice,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.onWarning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (item.available) ...[
            const SizedBox(height: AppSpacing.sm),
            // The price moves under the stepper, at the right, when the row
            // is too narrow; it never shrinks.
            OverflowBar(
              key: const ValueKey('cart-item-stepper-row'),
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: AppSpacing.sm,
              overflowSpacing: AppSpacing.xs,
              children: [
                QuantityStepper(
                  value: item.quantity,
                  max: [
                    item.stockLeft ?? item.quantity,
                    ?maxQuantity,
                  ].reduce((a, b) => a < b ? a : b),
                  onChanged: onQuantityChanged,
                ),
                Text(
                  formatMoney(item.lineTotal),
                  key: const ValueKey('cart-item-price'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    return item.available ? tile : Opacity(opacity: 0.7, child: tile);
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LineIcon(icon, base: 14, color: AppColors.textMuted, style: style),
          SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}
