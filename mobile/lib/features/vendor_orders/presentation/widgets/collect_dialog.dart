import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/domain/listing.dart';
import '../../domain/vendor_order.dart';

// "7:00 PM", for the pickup-ended notes.
String pickupEndLabel(BuildContext context, DateTime end) =>
    MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(end));

// The latest pickup end of [orders] if every one has passed, else null.
DateTime? endedPickup(List<VendorOrder> orders, DateTime now) {
  if (orders.isEmpty || orders.any((order) => order.pickupEnd.isAfter(now))) {
    return null;
  }
  return orders
      .map((order) => order.pickupEnd)
      .reduce((a, b) => a.isAfter(b) ? a : b);
}

// "Collect RM 9.00 before handing over." for Pay at Pickup, or "Paid · Card"
// for orders paid online.
String collectPaymentText(List<VendorOrder> orders) {
  final due = orders.where((order) => !order.paidByCard);
  if (due.isEmpty) return 'Paid · Card. Nothing to collect.';
  final total = due.fold<double>(0, (sum, order) => sum + order.totalPrice);
  return 'Collect ${moneyLabel(total)} before handing over.';
}

// Any of [orders] not confirmed yet: collecting confirms it too.
bool collectConfirms(List<VendorOrder> orders) =>
    orders.any((order) => order.status == 'pending');

// The collect button's words ("Confirm & Collect" when the order isn't
// confirmed yet). [all] is a checkout's Mark All button.
String collectLabel(List<VendorOrder> orders, {bool all = false}) {
  final confirms = collectConfirms(orders);
  if (all) {
    return confirms
        ? 'Confirm & Collect All (${orders.length})'
        : 'Mark All Collected (${orders.length})';
  }
  return confirms ? 'Confirm & Collect' : 'Mark Collected';
}

// Asks before marking [orders] collected, showing what is handed
// over and what to take for it. True when the vendor confirms.
Future<bool> showCollectDialog(
  BuildContext context, {
  required List<VendorOrder> orders,
  required String customerName,
  DateTime? now,
}) async {
  final ended = endedPickup(orders, now ?? DateTime.now());
  final result = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (dialog) {
      final theme = Theme.of(dialog);
      return AlertDialog(
        key: const ValueKey('collect-dialog'),
        title: const Text('Mark as Collected?'),
        // The dialog's full width, not shrunk to its words.
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  orders.length == 1
                      ? 'Hand this to $customerName:'
                      : 'Hand these to $customerName:',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final order in orders)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      '${order.quantity} x ${order.itemName}',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                CollectPaymentBox(orders: orders),
                if (collectConfirms(orders)) ...[
                  const SizedBox(height: AppSpacing.md),
                  CollectNote(
                    key: const ValueKey('collect-confirms'),
                    icon: Icons.check_circle_outline,
                    text: orders.length == 1
                        ? 'This also confirms the order.'
                        : 'This also confirms the orders.',
                  ),
                ],
                if (ended != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  CollectNote(
                    key: const ValueKey('collect-ended'),
                    icon: Icons.info_outline,
                    text:
                        'Pickup ended at ${pickupEndLabel(dialog, ended)}. '
                        'Mark as collected anyway?',
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          // Grey: it only closes the dialog.
          TextButton(
            key: const ValueKey('collect-dialog-not-yet'),
            style: TextButton.styleFrom(foregroundColor: AppColors.textMuted),
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Not Yet'),
          ),
          // A text button like Not Yet, in the app's green.
          TextButton(
            key: const ValueKey('collect-dialog-confirm'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(
              collectConfirms(orders) ? 'Confirm & Collect' : 'Mark Collected',
            ),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

// A small grey line with an icon, for the collect notes (dialog and the
// scanner's pickup sheet).
class CollectNote extends StatelessWidget {
  const CollectNote({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppColors.textMuted),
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

// What to take for [orders]: the amount for Pay at Pickup, or "Paid · Card".
class CollectPaymentBox extends StatelessWidget {
  const CollectPaymentBox({super.key, required this.orders});

  final List<VendorOrder> orders;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final card = orders.every((order) => order.paidByCard);
    return Container(
      key: const ValueKey('collect-payment'),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: card ? AppColors.primaryPale : AppColors.warningPale,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(
            card ? Icons.credit_card : Icons.payments_outlined,
            size: 20,
            color: card ? colors.primary : AppColors.onWarning,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              collectPaymentText(orders),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: card ? colors.primary : AppColors.onWarning,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
