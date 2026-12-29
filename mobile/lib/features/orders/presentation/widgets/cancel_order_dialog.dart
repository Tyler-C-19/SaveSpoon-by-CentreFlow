import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/dialog_buttons.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../domain/order.dart';

// The reason field's hint, in full at every size: it wraps when long.
String reasonHint(BuildContext context) => 'Choose a reason';

class CancelChoice {
  const CancelChoice({this.reason, this.wholeCheckout = false});

  final CancelReason? reason;
  final bool wholeCheckout;
}

// One order, from Order Details or a single-item Order Placed page.
// Returns null when the customer keeps the order.
Future<CancelChoice?> showCancelOrderDialog(
  BuildContext context,
  Order order,
) => showDialog<CancelChoice>(
  context: context,
  builder: (context) => _CancelOrderDialog(orders: [order]),
);

// Every order from a checkout that was just placed.
Future<CancelChoice?> showCancelCheckoutDialog(
  BuildContext context,
  List<Order> orders,
) => showDialog<CancelChoice>(
  context: context,
  builder: (context) => _CancelOrderDialog(orders: orders),
);

class _CancelOrderDialog extends StatefulWidget {
  const _CancelOrderDialog({required this.orders});

  final List<Order> orders;

  @override
  State<_CancelOrderDialog> createState() => _CancelOrderDialogState();
}

class _CancelOrderDialogState extends State<_CancelOrderDialog> {
  CancelReason? _reason;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final destructive = AppButtonStyles.dangerFilled(context);
    // Darker than the page's grey: the dialog's surface is tinted.
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final orders = widget.orders;
    final several = orders.length > 1;
    final order = orders.first;
    final others = several ? const <CheckoutItem>[] : order.checkoutOrders;
    final otherCancellable = several ? 0 : order.otherCancellable;

    void close({required bool wholeCheckout}) => Navigator.pop(
      context,
      CancelChoice(reason: _reason, wholeCheckout: wholeCheckout),
    );

    return AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: Text(several ? 'Cancel These Orders?' : 'Cancel This Order?'),
      content: ScrollEdgeFade(
        maskKey: const ValueKey('cancel-dialog-fade'),
        child: SingleChildScrollView(
          child: SizedBox(
            width: DialogButtons.cancelRow(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in orders)
                  _ItemLine(
                    '${item.quantity} x ${item.itemName}',
                    item.stallName,
                  ),
                const SizedBox(height: AppSpacing.xs),
                Text("This can't be undone.", style: muted),
                // Paid by card: the money goes back.
                if (orders.any((item) => item.paidByCard)) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    cancelPaymentNote(orders),
                    key: const ValueKey('cancel-refund-note'),
                    style: muted,
                  ),
                ],
                if (others.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    others.length == 1
                        ? 'This item was ordered together with 1 other item in '
                              'the same checkout:'
                        : 'This item was ordered together with ${others.length} '
                              'other items in the same checkout:',
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  for (final other in others)
                    _ItemLine(
                      '${other.quantity} x ${other.itemName}',
                      other.canCancel
                          ? other.stallName
                          : '${other.stallName}, can no longer be cancelled',
                    ),
                ],
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<CancelReason>(
                  key: const ValueKey('cancel-reason'),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                  ),
                  // The dense box is always one line tall, so it is only for
                  // reasons that fit on one.
                  isDense: fitsDialogField(
                    context,
                    CancelReason.values.map((reason) => reason.label),
                  ),
                  itemHeight: null,
                  hint: Text(reasonHint(context), softWrap: true),
                  selectedItemBuilder: (context) => [
                    // The box is as tall as its tallest child, so only the
                    // chosen reason takes room.
                    for (final reason in CancelReason.values)
                      if (reason == _reason)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(reason.label, softWrap: true),
                        )
                      else
                        const SizedBox.shrink(),
                  ],
                  items: [
                    for (final reason in CancelReason.values)
                      DropdownMenuItem(
                        value: reason,
                        child: Text(reason.label),
                      ),
                  ],
                  onChanged: (reason) => setState(() => _reason = reason),
                ),
              ],
            ),
          ),
        ),
      ),
      actionsOverflowAlignment: OverflowBarAlignment.center,
      actions: [
        DialogButtons(
          stacked: true,
          mainFirst: [
            if (!several)
              FilledButton(
                key: const ValueKey('cancel-this-order'),
                style: destructive,
                onPressed: () => close(wholeCheckout: false),
                child: Text(
                  otherCancellable > 0
                      ? 'Cancel This Order Only'
                      : 'Cancel Order',
                  textAlign: TextAlign.center,
                ),
              ),
            if (several || otherCancellable > 0)
              FilledButton(
                key: const ValueKey('cancel-all-orders'),
                style: destructive,
                onPressed: () => close(wholeCheckout: true),
                child: Text(
                  'Cancel All ${several ? orders.length : otherCancellable + 1} '
                  'Orders',
                  textAlign: TextAlign.center,
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                several ? 'Keep Orders' : 'Keep Order',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ItemLine extends StatelessWidget {
  const _ItemLine(this.title, this.detail);

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(
              text: '  ($detail)',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        style: theme.textTheme.bodyMedium,
      ),
    );
  }
}
