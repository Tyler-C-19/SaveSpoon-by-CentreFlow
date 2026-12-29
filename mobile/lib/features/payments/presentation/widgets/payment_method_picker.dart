import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../domain/payment.dart';
import 'info_bubble.dart';

// Whether card can pay for this order, and if not, why.
class CardChoice {
  const CardChoice({required this.available, this.note});

  // Every stall takes card and the total is at least RM 2.00.
  final bool available;
  final String? note;
}

// Pay at Pickup (always there) and Card, shown in the order confirmation. Card
// is greyed out with a short note when it can't be used (faded and struck
// through, with a "no" sign for its radio, so it doesn't look tappable).
class PaymentMethodPicker extends StatelessWidget {
  const PaymentMethodPicker({
    super.key,
    required this.selected,
    required this.card,
    required this.onChanged,
    this.showTitle = true,
  });

  final PaymentMethod selected;
  final CardChoice card;
  final ValueChanged<PaymentMethod> onChanged;
  // Off inside a sheet, whose own heading names it.
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = card.available ? null : card.note;
    return Column(
      key: const ValueKey('payment-method-picker'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle) ...[
          Text(
            'Payment Method',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        _Option(
          key: const ValueKey('pay-at-pickup-option'),
          icon: Icons.payments_outlined,
          label: PaymentMethod.payAtPickup.label,
          selected: selected == PaymentMethod.payAtPickup,
          onTap: () => onChanged(PaymentMethod.payAtPickup),
        ),
        _Option(
          key: const ValueKey('card-option'),
          icon: Icons.credit_card,
          label: PaymentMethod.card.label,
          selected: selected == PaymentMethod.card,
          onTap: card.available ? () => onChanged(PaymentMethod.card) : null,
          // Why not, in an (i) beside it like the cart's: no
          // crossing out and no extra line.
          note: note,
        ),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.note,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = onTap != null;
    final color = !enabled
        ? AppColors.textMuted
        : selected
        ? colors.primary
        : colors.onSurface;
    final row = Semantics(
      selected: selected,
      enabled: enabled,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            children: [
              Icon(
                !enabled
                    ? Icons.block
                    : selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                size: LargeText.icon(context, 20),
                color: color,
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
              Icon(icon, size: LargeText.icon(context, 18), color: color),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final reason = note;
    if (enabled || reason == null) {
      return enabled ? row : Opacity(opacity: 0.6, child: row);
    }
    return Row(
      children: [
        Expanded(child: Opacity(opacity: 0.6, child: row)),
        InfoBubble(
          key: const ValueKey('card-note'),
          message: reason,
          iconSize: LargeText.icon(context, 18),
        ),
      ],
    );
  }
}
