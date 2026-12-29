import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../listings/domain/listing.dart';
import '../../domain/vendor_order.dart';
import 'vendor_layout.dart';
import '../../../../core/widgets/dialog_buttons.dart';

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
  return 'Collect ${moneyLabel(_dueTotal(due))} before handing over.';
}

// The same in as few words as it takes, for large text.
String _shortPaymentText(List<VendorOrder> orders) {
  final due = orders.where((order) => !order.paidByCard);
  return due.isEmpty ? 'Paid · Card' : 'Collect ${moneyLabel(_dueTotal(due))}';
}

double _dueTotal(Iterable<VendorOrder> due) =>
    due.fold<double>(0, (sum, order) => sum + order.totalPrice);

// Any of [orders] not confirmed yet: collecting confirms it too.
bool collectConfirms(List<VendorOrder> orders) =>
    orders.any((order) => order.status == 'pending');

// The collect button's words. Collecting a pending order confirms it too,
// which the collect dialog says, so the button keeps one name. [all] is a
// checkout's button for all its open items.
String collectLabel(List<VendorOrder> orders, {bool all = false}) =>
    all ? 'Mark All Collected\u00A0(${orders.length})' : 'Mark Collected';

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
      // Dark enough on the dialog's tinted surface.
      final soft = theme.colorScheme.onSurfaceVariant;
      final large = LargeText.isLarge(dialog);
      return AlertDialog(
        titlePadding: dialogTitlePadding(context),
        contentPadding: dialogContentPadding(context),
        key: const ValueKey('collect-dialog'),
        title: const Text('Mark as Collected?'),
        // The dialog's full width, not shrunk to its words. What to take
        // stays under the title and what to hand over scrolls under it; at
        // large text they scroll together, so the items get the room.
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!large) ...[
                CollectPaymentBox(orders: orders),
                const SizedBox(height: AppSpacing.md),
              ],
              Flexible(
                child: ScrollEdgeFade(
                  maskKey: const ValueKey('collect-dialog-fade'),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (large) ...[
                          CollectPaymentBox(orders: orders, short: true),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        Text(
                          orders.length == 1
                              ? 'Hand this to $customerName:'
                              : 'Hand these to $customerName:',
                          key: const ValueKey('collect-dialog-hand'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
                        if (collectConfirms(orders)) ...[
                          const SizedBox(height: AppSpacing.md),
                          CollectNote(
                            key: const ValueKey('collect-confirms'),
                            color: soft,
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
                            color: soft,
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
              ),
            ],
          ),
        ),
        actions: [
          ButtonPair(
            labels: const ['Not Yet', 'Mark Collected'],
            main: FilledButton(
              key: const ValueKey('collect-dialog-confirm'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Mark Collected', textAlign: TextAlign.center),
            ),
            // Grey: it only closes the dialog.
            other: TextButton(
              key: const ValueKey('collect-dialog-not-yet'),
              style: TextButton.styleFrom(
                foregroundColor: soft,
                minimumSize: const Size(48, 48),
              ),
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Not Yet', textAlign: TextAlign.center),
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
  const CollectNote({
    super.key,
    required this.icon,
    required this.text,
    this.color = AppColors.textMuted,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      IconNote(icon: icon, text: text, color: color);
}

// What to take for [orders]: the amount for Pay at Pickup, or "Paid · Card".
class CollectPaymentBox extends StatelessWidget {
  const CollectPaymentBox({
    super.key,
    required this.orders,
    this.short = false,
  });

  final List<VendorOrder> orders;
  // The fewest words and no icon, to save lines at large text.
  final bool short;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = orders.every((order) => order.paidByCard);
    return InfoBox(
      key: const ValueKey('collect-payment'),
      icon: short
          ? null
          : card
          ? Icons.credit_card
          : Icons.payments_outlined,
      tone: card ? InfoTone.success : InfoTone.warning,
      child: Text(
        short ? _shortPaymentText(orders) : collectPaymentText(orders),
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
