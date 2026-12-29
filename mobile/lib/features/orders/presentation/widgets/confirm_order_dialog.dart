import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/dialog_buttons.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/utils/money_format.dart';
import '../../../payments/domain/payment.dart';
import '../../../payments/presentation/widgets/payment_method_picker.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import 'order_card.dart' show LineIcon;
import 'order_text.dart';

class OrderLine {
  const OrderLine({
    required this.itemName,
    required this.stallName,
    required this.quantity,
    required this.lineTotal,
    required this.pickup,
    this.pickupAddress,
  });

  final String itemName;
  final String stallName;
  final String? pickupAddress;
  final int quantity;
  final double lineTotal;
  final String pickup;
}

// Returns how the customer will pay, or null when they go back. Without
// [card] (the app has no Stripe key) only Pay at Pickup is shown.
// [initialMethod] is where the picker starts (the last method used). With
// [fixedMethod] (the cart chose it in its bottom bar) the dialog only shows it.
Future<PaymentMethod?> showConfirmOrderDialog(
  BuildContext context, {
  required List<OrderLine> lines,
  required double total,
  CardChoice? card,
  PaymentMethod initialMethod = PaymentMethod.payAtPickup,
  PaymentMethod? fixedMethod,
}) => showDialog<PaymentMethod>(
  context: context,
  builder: (context) => _ConfirmOrderDialog(
    lines: lines,
    total: total,
    card: card,
    initialMethod: initialMethod,
    fixedMethod: fixedMethod,
  ),
);

class _ConfirmOrderDialog extends StatefulWidget {
  const _ConfirmOrderDialog({
    required this.lines,
    required this.total,
    this.card,
    this.initialMethod = PaymentMethod.payAtPickup,
    this.fixedMethod,
  });

  final List<OrderLine> lines;
  final double total;
  final CardChoice? card;
  final PaymentMethod initialMethod;
  final PaymentMethod? fixedMethod;

  @override
  State<_ConfirmOrderDialog> createState() => _ConfirmOrderDialogState();
}

class _ConfirmOrderDialogState extends State<_ConfirmOrderDialog> {
  // Pay at Pickup is always accepted, so it is the fallback.
  late PaymentMethod _method =
      widget.fixedMethod ??
      (widget.initialMethod == PaymentMethod.card &&
              widget.card?.available != true
          ? PaymentMethod.payAtPickup
          : widget.initialMethod);

  List<OrderLine> get lines => widget.lines;
  double get total => widget.total;

  Map<String, List<OrderLine>> get _byStall {
    final groups = <String, List<OrderLine>>{};
    for (final line in lines) {
      (groups[line.stallName] ??= []).add(line);
    }
    return groups;
  }

  Widget _itemName(OrderLine line) => Text(
    '${line.quantity} x ${line.itemName}',
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final totalStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w800,
    );

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Confirm Your Order',
                style: theme.dialogTheme.titleTextStyle,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            // Everything but the buttons scrolls, so at large text nothing
            // is cut off and the buttons stay in view.
            Flexible(
              child: _EdgeFade(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final group in _byStall.entries) ...[
                      _StallHeader(
                        stallName: group.key,
                        address: group.value.first.pickupAddress,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      for (final line in group.value)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // At large text the price goes under the name, so the
                              // name gets the whole width.
                              if (LargeText.isLarge(context)) ...[
                                _itemName(line),
                                Text(formatMoney(line.lineTotal)),
                              ] else
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: _itemName(line)),
                                    const SizedBox(width: AppSpacing.sm),
                                    Text(formatMoney(line.lineTotal)),
                                  ],
                                ),
                              Text(
                                keepTimes('Pickup: ${line.pickup}'),
                                style: muted,
                              ),
                            ],
                          ),
                        ),
                    ],
                    const Divider(),
                    Row(
                      children: [
                        Expanded(child: Text('Total', style: totalStyle)),
                        Text(
                          formatMoney(total),
                          key: const ValueKey('confirm-total'),
                          style: totalStyle?.copyWith(color: colors.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (widget.fixedMethod case final fixed?)
                      Row(
                        key: const ValueKey('confirm-payment-method'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LineIcon(
                            fixed == PaymentMethod.card
                                ? Icons.credit_card
                                : Icons.payments_outlined,
                            base: 18,
                            color: colors.onSurfaceVariant,
                            style: muted,
                          ),
                          SizedBox(
                            width: LargeText.gap(context, AppSpacing.xs),
                          ),
                          Expanded(child: Text(fixed.label, style: muted)),
                        ],
                      )
                    else if (widget.card case final card?)
                      PaymentMethodPicker(
                        selected: _method,
                        card: card,
                        onChanged: (method) => setState(() => _method = method),
                      )
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LineIcon(
                            Icons.payments_outlined,
                            base: 18,
                            color: colors.onSurfaceVariant,
                            style: muted,
                          ),
                          SizedBox(
                            width: LargeText.gap(context, AppSpacing.xs),
                          ),
                          Expanded(
                            child: Text(
                              PaymentMethod.payAtPickup.label,
                              style: muted,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            // Side by side when both fit, else stacked with Place Order on top.
            DialogButtons(
              mainFirst: [
                FilledButton(
                  key: const ValueKey('confirm-order'),
                  style: _dialogButton,
                  onPressed: () => Navigator.of(context).pop(_method),
                  child: const Text('Place Order', textAlign: TextAlign.center),
                ),
                OutlinedButton(
                  style: _dialogButton,
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Back', textAlign: TextAlign.center),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Less side padding than the default, so both buttons' words fit at the
// dialog's width.
final ButtonStyle _dialogButton = ButtonStyle(
  padding: const WidgetStatePropertyAll(
    EdgeInsets.symmetric(horizontal: AppSpacing.sm),
  ),
  minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
);

class _StallHeader extends StatelessWidget {
  const _StallHeader({required this.stallName, required this.address});

  final String stallName;
  final String? address;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final place = address;
    final nameStyle = theme.textTheme.titleSmall?.copyWith(
      color: colors.primary,
      fontWeight: FontWeight.w700,
    );
    final placeStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.primary,
    );

    return Container(
      padding: const EdgeInsets.all(InfoBox.padding),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LineIcon(
                Icons.storefront_outlined,
                base: 18,
                color: colors.primary,
                style: nameStyle,
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
              Expanded(
                child: Text(
                  stallName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: nameStyle,
                ),
              ),
            ],
          ),
          if (place != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LineIcon(
                    Icons.location_on_outlined,
                    base: 16,
                    color: colors.primary,
                    style: placeStyle,
                  ),
                  SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
                  Expanded(
                    child: Text(
                      place,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: placeStyle,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// The order lines scroll when there are many, fading out at the top or bottom
// while there is more to see, like the filter chips.
class _EdgeFade extends StatelessWidget {
  const _EdgeFade({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollEdgeFade(
    maskKey: const ValueKey('confirm-lines-fade'),
    child: SingleChildScrollView(child: child),
  );
}
