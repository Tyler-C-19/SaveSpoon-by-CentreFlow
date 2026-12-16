import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/order_group.dart';
import '../../domain/vendor_order.dart';

// The message after cancelling: "Order cancelled.", "2 orders of Nasi Lemak
// cancelled." when they are all the same item (such as a Sold Out batch), or
// "3 orders cancelled." for different items.
String cancelledMessage(List<VendorOrder> done) {
  if (done.length <= 1) return 'Order cancelled.';
  final names = {for (final order in done) order.itemName};
  return names.length == 1
      ? '${done.length} orders of ${names.first} cancelled.'
      : '${done.length} orders cancelled.';
}

class VendorCancelChoice {
  const VendorCancelChoice({required this.reason, this.alsoSameItem = false});

  final VendorCancelReason reason;
  final bool alsoSameItem;
}

// Asks the stall why it is cancelling these orders. Returns null when the
// orders are kept. [sameItemOthers] is how many other customers ordered the
// same item in this pickup round, offered when it has sold out.
Future<VendorCancelChoice?> showVendorCancelDialog(
  BuildContext context, {
  required List<VendorOrder> orders,
  required String customerName,
  int sameItemOthers = 0,
}) => showDialog<VendorCancelChoice>(
  context: context,
  builder: (context) => _VendorCancelDialog(
    lines: [
      for (final order in orders) '${order.quantity} x ${order.itemName}',
    ],
    count: orders.length,
    told: '$customerName is told the reason.',
    sameItemOthers: sameItemOthers,
    paidByCard: orders.any((order) => order.paidByCard),
  ),
);

// Cancel All on the Orders tab: every open order to collect today, with one
// reason for all. [items] is what those orders add up to.
Future<VendorCancelChoice?> showCancelAllTodayDialog(
  BuildContext context, {
  required int count,
  required List<PrepareItem> items,
  bool paidByCard = false,
}) => showDialog<VendorCancelChoice>(
  context: context,
  builder: (context) => _VendorCancelDialog(
    title: count == 1
        ? "Cancel today's order?"
        : "Cancel all $count of today's orders?",
    lines: [for (final item in items) '${item.quantity} x ${item.itemName}'],
    count: count,
    told: count == 1
        ? 'The customer is told the reason.'
        : 'Every customer is told the reason.',
    sameItemOthers: 0,
    paidByCard: paidByCard,
  ),
);

// Card orders are refunded in full when cancelled.
const String cardRefundNote = 'Card payments are refunded.';

class _VendorCancelDialog extends StatefulWidget {
  const _VendorCancelDialog({
    required this.lines,
    required this.count,
    required this.told,
    required this.sameItemOthers,
    this.title,
    this.paidByCard = false,
  });

  // "2 x Nasi Lemak", one per order or item.
  final List<String> lines;
  final int count;
  // "Aisyah is told the reason."
  final String told;
  final int sameItemOthers;
  final String? title;
  // Some of these orders were paid by card, so cancelling refunds them.
  final bool paidByCard;

  @override
  State<_VendorCancelDialog> createState() => _VendorCancelDialogState();
}

class _VendorCancelDialogState extends State<_VendorCancelDialog> {
  VendorCancelReason? _reason;
  bool _alsoSameItem = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.textMuted,
    );
    final several = widget.count > 1;
    final soldOut = _reason == VendorCancelReason.soldOut;
    final others = widget.sameItemOthers;
    final reason = _reason;

    return AlertDialog(
      title: Text(
        widget.title ??
            (several ? 'Cancel these orders?' : 'Cancel this order?'),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in widget.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Text(
                  line,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            Text("${widget.told} This can't be undone.", style: muted),
            // The other orders for a sold-out item may have been paid by
            // card too, so the note shows once they are included.
            if (widget.paidByCard || _alsoSameItem)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  cardRefundNote,
                  key: const ValueKey('vendor-cancel-refund-note'),
                  style: muted,
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<VendorCancelReason>(
              key: const ValueKey('vendor-cancel-reason'),
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Reason'),
              hint: const Text('Choose a reason'),
              items: [
                for (final item in VendorCancelReason.values)
                  DropdownMenuItem(value: item, child: Text(item.label)),
              ],
              onChanged: (value) => setState(() {
                _reason = value;
                if (value != VendorCancelReason.soldOut) _alsoSameItem = false;
              }),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              soldOut
                  ? widget.lines.length > 1
                        ? 'The items will be marked as sold out, so no one '
                              'else can order them.'
                        : 'The item will be marked as sold out, so no one '
                              'else can order it.'
                  : 'The stock goes back on sale.',
              key: const ValueKey('vendor-cancel-stock-note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            if (soldOut && others > 0)
              CheckboxListTile(
                key: const ValueKey('vendor-cancel-same-item'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _alsoSameItem,
                onChanged: (value) =>
                    setState(() => _alsoSameItem = value ?? false),
                title: Text(
                  others == 1
                      ? 'Cancel the 1 other order for this item'
                      : 'Cancel all $others other orders for this item',
                ),
              ),
          ],
        ),
      ),
      // Both buttons share one line and are always the same size: each takes
      // the wider one's width, and on a very narrow screen the pair shrinks
      // together, so their text stays the same size too (the dialog would
      // otherwise stack "Keep Orders" and "Cancel 3 Orders").
      actions: [
        Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: IntrinsicWidth(
              child: Row(
                key: const ValueKey('vendor-cancel-actions'),
                children: [
                  Expanded(
                    child: TextButton(
                      key: const ValueKey('vendor-cancel-keep'),
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        several ? 'Keep Orders' : 'Keep Order',
                        maxLines: 1,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: TextButton(
                      key: const ValueKey('vendor-cancel-confirm'),
                      style: TextButton.styleFrom(foregroundColor: error),
                      onPressed: reason == null
                          ? null
                          : () => Navigator.pop(
                              context,
                              VendorCancelChoice(
                                reason: reason,
                                alsoSameItem: soldOut && _alsoSameItem,
                              ),
                            ),
                      child: Text(
                        several
                            ? 'Cancel ${widget.count} Orders'
                            : 'Cancel Order',
                        maxLines: 1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
