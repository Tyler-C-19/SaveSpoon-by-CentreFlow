import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/domain/listing.dart';
import '../../../payments/domain/payment.dart';
import '../../../payments/presentation/widgets/payment_method_picker.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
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
            Text('Confirm your order', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.md),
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
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${line.quantity} x ${line.itemName}',
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Text(moneyLabel(line.lineTotal)),
                                ],
                              ),
                              Text('Pickup: ${line.pickup}', style: muted),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(),
            Row(
              children: [
                Expanded(child: Text('Total', style: totalStyle)),
                Text(
                  moneyLabel(total),
                  key: const ValueKey('confirm-total'),
                  style: totalStyle?.copyWith(color: colors.primary),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (widget.fixedMethod case final fixed?)
              Row(
                key: const ValueKey('confirm-payment-method'),
                children: [
                  Icon(
                    fixed == PaymentMethod.card
                        ? Icons.credit_card
                        : Icons.payments_outlined,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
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
                children: [
                  const Icon(
                    Icons.payments_outlined,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(PaymentMethod.payAtPickup.label, style: muted),
                ],
              ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: _dialogButton,
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('confirm-order'),
                    style: _dialogButton,
                    onPressed: () => Navigator.of(context).pop(_method),
                    // The same words for both methods, like the cart's
                    // button; the card sheet then says Pay.
                    // Shrinks rather than cut off "Place Order" in a
                    // narrow dialog.
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Place Order', maxLines: 1),
                    ),
                  ),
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

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.storefront_outlined, size: 18, color: colors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  stallName,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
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
                  Icon(
                    Icons.location_on_outlined,
                    size: 16,
                    color: colors.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      place,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.primary,
                      ),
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
