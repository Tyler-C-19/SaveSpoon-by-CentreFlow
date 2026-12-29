import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../../core/utils/money_format.dart';
import '../../../payments/domain/payment.dart';
import '../../../payments/presentation/widgets/info_bubble.dart';
import '../../../payments/presentation/widgets/payment_method_picker.dart';

// The Cart's bottom bar: how the customer will pay, the total and Place Order.
// A floating rounded card like the nav bar under it. On phones a full-width
// Place Order goes under the total and the method, which share one line when
// they fit; on a wide screen everything shares one row when it fits.
// Without [card] (the app has no Stripe key) there is no method.
class CheckoutBar extends StatelessWidget {
  const CheckoutBar({
    super.key,
    required this.total,
    required this.method,
    required this.onPlaceOrder,
    required this.placing,
    this.card,
    this.showMethod = true,
    this.onMethodChanged,
  });

  final double total;
  final PaymentMethod method;
  final CardChoice? card;
  // False when the page shows the method itself, in a [CheckoutMethod].
  final bool showMethod;
  final ValueChanged<PaymentMethod>? onMethodChanged;
  final VoidCallback? onPlaceOrder;
  final bool placing;

  // Below this width the bar always stacks, so phones share one layout.
  static const double rowFrom = 600;

  // "RM 12.50" never breaks between the currency and the amount.
  static String moneyText(double value) =>
      formatMoney(value).replaceAll(' ', '\u00A0');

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
    if (MediaQuery.sizeOf(context).width < rowFrom) return false;
    final button = measure('Place Order', buttonStyle) + 2 * AppSpacing.md;
    final summary = hasMethod
        ? _MethodButton.widthFor(context, method)
        : measure('Total RM 0.00', theme.textTheme.titleLarge);
    return width >= button + AppSpacing.sm + summary;
  }

  // The amount on one line, after its [label] if given.
  static double _totalWidth(BuildContext context, Text? label, Text amount) {
    final painter = TextPainter(
      text: TextSpan(
        children: [
          if (label != null) ...[
            TextSpan(text: label.data, style: label.style),
            const TextSpan(text: '  '),
          ],
          TextSpan(text: amount.data, style: amount.style),
        ],
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  Future<void> _change(BuildContext context, CardChoice card) async {
    final picked = await _pickMethod(context, method, card);
    if (picked != null) onMethodChanged?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final choice = showMethod ? card : null;

    final totalLabel = Text(
      'Total',
      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
    );
    final amount = Text(
      moneyText(this.total),
      key: const ValueKey('cart-total'),
      style: theme.textTheme.titleLarge?.copyWith(
        color: colors.primary,
        fontWeight: FontWeight.w800,
      ),
    );
    // "Total" goes above the amount when the two don't fit on one line, so
    // the amount is never split.
    final total = LayoutBuilder(
      builder: (context, box) {
        if (_totalWidth(context, totalLabel, amount) > box.maxWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [totalLabel, amount],
          );
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            totalLabel,
            const SizedBox(width: AppSpacing.xs),
            Flexible(child: amount),
          ],
        );
      },
    );
    final methodButton = choice == null
        ? null
        : _MethodButton(
            method: method,
            note: choice.available ? null : choice.note,
            onTap: placing ? null : () => _change(context, choice),
          );
    // Over the button: the total with the method beside it ("Total" goes above
    // the amount when that makes room), or the method filling the next line
    // when the two don't fit.
    Widget stackedSummary(double width) {
      if (methodButton == null) return total;
      final beside =
          _totalWidth(context, null, amount) +
              AppSpacing.sm +
              _MethodButton.widthFor(context, method) <=
          width;
      if (beside) {
        return Row(
          key: const ValueKey('checkout-bar-summary-row'),
          children: [
            Expanded(child: total),
            const SizedBox(width: AppSpacing.sm),
            _MethodButton(
              method: method,
              note: choice!.available ? null : choice.note,
              gapAbove: false,
              onTap: placing ? null : () => _change(context, choice),
            ),
          ],
        );
      }
      return Column(
        key: const ValueKey('checkout-bar-summary-stacked'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          total,
          _MethodButton(
            method: method,
            note: choice!.available ? null : choice.note,
            fill: true,
            onTap: placing ? null : () => _change(context, choice),
          ),
        ],
      );
    }

    final summary = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [total, ?methodButton],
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
          // Even on all sides; one row stays short.
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + AppSpacing.xs,
            vertical: AppSpacing.sm,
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
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        stackedSummary(box.maxWidth),
                        const SizedBox(height: AppSpacing.xs),
                        button,
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

Future<PaymentMethod?> _pickMethod(
  BuildContext context,
  PaymentMethod method,
  CardChoice card,
) => showModalBottomSheet<PaymentMethod>(
  context: context,
  // Above the nav bar, like every sheet opened from a tab.
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _MethodSheet(selected: method, card: card),
);

// The payment method on its own line, for a page that scrolls it with the
// items instead of keeping it in the bar.
class CheckoutMethod extends StatelessWidget {
  const CheckoutMethod({
    super.key,
    required this.method,
    required this.card,
    required this.onChanged,
  });

  final PaymentMethod method;
  final CardChoice card;
  final ValueChanged<PaymentMethod>? onChanged;

  @override
  Widget build(BuildContext context) => _MethodButton(
    method: method,
    note: card.available ? null : card.note,
    fill: true,
    onTap: onChanged == null
        ? null
        : () async {
            final picked = await _pickMethod(context, method, card);
            if (picked != null) onChanged!(picked);
          },
  );
}

// "Card Payment ▾" under the total: a tinted pill that opens the method
// sheet (big, so it is easy to tap). When card can't be
// used there is nothing to change: the pill turns grey without the arrow and
// an (i) beside it holds the reason in a small bubble.
class _MethodButton extends StatelessWidget {
  const _MethodButton({
    required this.method,
    required this.onTap,
    this.note,
    this.fill = false,
    this.gapAbove = true,
  });

  // The pill's padding either side.
  static const double sidePadding = 10;

  // The pill's width: icon, gap, name and the drop-down arrow (a locked one
  // has its (i) where the arrow is).
  static double widthFor(BuildContext context, PaymentMethod method) {
    final painter = TextPainter(
      text: TextSpan(
        text: method.label,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width +
        LargeText.icon(context, 16) +
        LargeText.gap(context, AppSpacing.xs) +
        LargeText.icon(context, 20) +
        2 * sidePadding;
  }

  final PaymentMethod method;
  final VoidCallback? onTap;
  final String? note;
  // Fills its own line, its words centred.
  final bool fill;
  final bool gapAbove;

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
            size: LargeText.icon(context, 16),
            color: color,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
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
            Icon(
              Icons.arrow_drop_down,
              size: LargeText.icon(context, 20),
              color: color,
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Icon(
                Icons.info_outline,
                size: LargeText.icon(context, 18),
                color: color,
              ),
            ),
        ],
      ),
    );
    final sized = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Align(widthFactor: fill ? null : 1, heightFactor: 1, child: pill),
    );
    return Padding(
      padding: EdgeInsets.only(top: gapAbove ? AppSpacing.xs : 0),
      child: Row(
        key: const ValueKey('checkout-bar-method'),
        mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Flexible(
            fit: fill ? FlexFit.tight : FlexFit.loose,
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
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHeading('Payment Method'),
        Flexible(
          child: ScrollEdgeFade(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: PaymentMethodPicker(
                selected: _method,
                card: widget.card,
                showTitle: false,
                onChanged: (method) {
                  setState(() => _method = method);
                  Navigator.of(context).pop(method);
                },
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
