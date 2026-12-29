import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';

// A short line under something active orders have locked, with a way to see them.
class ActiveOrdersNote extends StatelessWidget {
  const ActiveOrdersNote({super.key, required this.count, this.onViewOrders});

  final int count;
  final VoidCallback? onViewOrders;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      // The link sits at the end of the line, or on the next line when both
      // don't fit on one.
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: LargeText.icon(context, 16),
                  color: AppColors.textMuted,
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
                Flexible(
                  child: Text(
                    count == 1
                        ? 'Locked while 1 order is active.'
                        : 'Locked while $count orders are active.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
            if (onViewOrders != null)
              TextButton(
                key: const ValueKey('view-active-orders'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                ),
                onPressed: onViewOrders,
                child: const Text(
                  'View Active Orders',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
