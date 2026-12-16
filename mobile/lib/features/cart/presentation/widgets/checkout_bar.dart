import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/domain/listing.dart';
import '../../../payments/domain/payment.dart';
import '../../../payments/presentation/widgets/info_bubble.dart';
import '../../../payments/presentation/widgets/payment_method_picker.dart';

// The Cart's bottom bar: how the customer will pay, the total and Place Order,
// always in view. A floating rounded card like the nav bar under it, on one row
// when it fits: the total with the method under it, and a pill Place Order. On
// a narrow screen or with large text the button goes under. Without [card] (the
// app has no Stripe key) there is no method.
class CheckoutBar extends StatelessWidget {
  const CheckoutBar({
    super.key,
    required this.total,
    required this.method,
    required this.onPlaceOrder,
    required this.placing,
    this.card,
    this.onMethodChanged,
  });

  final double total;
  final PaymentMethod method;
  final CardChoice? card;
  final ValueChanged<PaymentMethod>? onMethodChanged;
  final VoidCallback? onPlaceOrder;
  final bool placing;

  // Whether the total, the method and the button fit on one row, measured
  // with the phone's own text size rather than guessed from the width.
  static bool fitsOneRow(
    BuildContext context,
    double width, {
    required PaymentMethod method,
    required bool hasMethod,
    bool hasNote = false,
  }) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double measure(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final measured = painter.width;
      painter.dispose();
      return measured;
    }

    final buttonStyle =
        theme.filledButtonTheme.style?.textStyle?.resolve(const {}) ??
        theme.textTheme.labelLarge;
    final button = measure('Place Order', buttonStyle) + 2 * AppSpacing.md;
    // The method line: icon, gap, name and the drop-down arrow.
    final summary = hasMethod
        ? measure(
                method.label,
                theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ) +
              16 +
              AppSpacing.xs +
              20 +
              // A locked one has its (i) where the arrow is.
              2 * _MethodButton.sidePadding
        : measure('Total RM 0.00', theme.textTheme.titleLarge);
    return width >= button + AppSpacing.sm + summary;
  }

  Future<void> _change(BuildContext context, CardChoice card) async {
    final picked = await showModalBottomSheet<PaymentMethod>(
      context: context,
      // Above the nav bar, like every sheet opened from a tab.
      useRootNavigator: true,
      showDragHandle: true,
      builder: (context) => _MethodSheet(selected: method, card: card),
    );
    if (picked != null) onMethodChanged?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final choice = card;

    final summary = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              'Total',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  moneyLabel(total),
                  key: const ValueKey('cart-total'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (choice != null)
          _MethodButton(
            method: method,
            note: choice.available ? null : choice.note,
            onTap: placing ? null : () => _change(context, choice),
          ),
      ],
    );
    final button = FilledButton(
      key: const ValueKey('checkout-bar-place'),
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      ),
      onPressed: placing ? null : onPlaceOrder,
      child: placing
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : const Text('Place Order', maxLines: 1),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Material(
        key: const ValueKey('checkout-bar'),
        color: colors.surface,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg + AppSpacing.sm),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: LayoutBuilder(
            builder: (context, box) =>
                fitsOneRow(
                  context,
                  box.maxWidth,
                  method: method,
                  hasMethod: choice != null,
                  hasNote: choice != null && !choice.available,
                )
                ? Row(
                    key: const ValueKey('checkout-bar-row'),
                    children: [
                      Expanded(child: summary),
                      const SizedBox(width: AppSpacing.sm),
                      button,
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      summary,
                      const SizedBox(height: AppSpacing.xs),
                      button,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

// "Card Payment ▾" under the total: a tinted pill that opens the method
// sheet (big, so it is easy to tap). When card can't be
// used there is nothing to change: the pill turns grey without the arrow and
// an (i) beside it holds the reason in a small bubble.
class _MethodButton extends StatelessWidget {
  const _MethodButton({required this.method, required this.onTap, this.note});

  // The pill's padding either side, counted in [CheckoutBar.fitsOneRow].
  static const double sidePadding = 10;

  final PaymentMethod method;
  final VoidCallback? onTap;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reason = note;
    final locked = reason != null;
    // A method that can't change looks like one that can, the same pill, with
    // an (i) where the arrow is that says why.
    final color = colors.primary;
    final pill = Padding(
      padding: const EdgeInsets.symmetric(horizontal: sidePadding, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            method == PaymentMethod.card
                ? Icons.credit_card
                : Icons.payments_outlined,
            size: 16,
            color: color,
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              method.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              semanticsLabel: locked
                  ? 'Payment: ${method.label}'
                  : 'Payment: ${method.label}. Change',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (!locked)
            Icon(Icons.arrow_drop_down, size: 20, color: color)
          else
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Icon(Icons.info_outline, size: 18, color: color),
            ),
        ],
      ),
    );
    final sized = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Align(widthFactor: 1, heightFactor: 1, child: pill),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        key: const ValueKey('checkout-bar-method'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Material(
              color: AppColors.primaryPale,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: reason != null
                  ? InfoBubble(
                      key: const ValueKey('checkout-bar-card-note'),
                      message: reason,
                      child: sized,
                    )
                  : InkWell(
                      key: const ValueKey('checkout-bar-change'),
                      onTap: onTap,
                      child: sized,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MethodSheet extends StatefulWidget {
  const _MethodSheet({required this.selected, required this.card});

  final PaymentMethod selected;
  final CardChoice card;

  @override
  State<_MethodSheet> createState() => _MethodSheetState();
}

class _MethodSheetState extends State<_MethodSheet> {
  late PaymentMethod _method = widget.selected;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaymentMethodPicker(
            selected: _method,
            card: widget.card,
            onChanged: (method) {
              setState(() => _method = method);
              Navigator.of(context).pop(method);
            },
          ),
        ],
      ),
    ),
  );
}
