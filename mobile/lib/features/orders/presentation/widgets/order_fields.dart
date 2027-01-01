import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/plain_words_tap.dart';
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../../domain/order.dart';
import 'arrival_time_sheet.dart';
import 'order_card.dart';
import 'order_text.dart';

// The stall's name on one line, ending in "..." when long, with an arrow at
// the end; the whole row opens the stall. Plain text with no listing to open
// it from.
class OrderStallRow extends StatelessWidget {
  const OrderStallRow({
    super.key,
    required this.stallName,
    required this.listingId,
    this.itemName = '',
  });

  final String stallName;
  final String? listingId;
  final String itemName;

  // The tap area is 48 dp tall but the name sits at its top, close under the
  // food's name, and the rest is the gap to what follows. A block after the
  // row therefore has its gap below it, and [gapAfter] ends the group.
  static const double gapAfter = AppSpacing.xs;
  static const double gapBelow = AppSpacing.lg - gapAfter;
  static const EdgeInsets _inset = EdgeInsets.fromLTRB(
    AppSpacing.xs,
    3,
    AppSpacing.xs,
    21,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final listingId = this.listingId;
    final color = listingId == null
        ? AppColors.textMuted
        : theme.colorScheme.primary;
    final style = theme.textTheme.bodyMedium?.copyWith(color: color);
    final row = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        LineIcon(
          Icons.storefront_outlined,
          key: const ValueKey('stall-name-icon'),
          base: 18,
          color: color,
          style: style,
        ),
        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
        Flexible(
          child: Text(
            stallName,
            key: const ValueKey('order-stall-name'),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (listingId != null)
          Icon(
            Icons.chevron_right,
            size: LargeText.icon(context, 20),
            color: color,
          ),
      ],
    );
    if (listingId == null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(padding: _inset, child: row),
      );
    }
    return Semantics(
      button: true,
      label: 'Open $stallName',
      excludeSemantics: true,
      child: PlainWordsTap(
        key: const ValueKey('stall-name-link'),
        onTap: () => showVendorPaneFor(
          context,
          listingId: listingId,
          stallName: stallName,
          itemName: itemName,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(padding: _inset, child: row),
        ),
      ),
    );
  }
}

// The customer's optional arrival time, inside the pickup window.
class ArrivalField extends StatelessWidget {
  const ArrivalField({
    super.key,
    required this.order,
    required this.busy,
    required this.onChange,
  });

  final Order order;
  final bool busy;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final time = order.arriveAround;
    final canChange = order.arrivalSavesLeft > 0;

    return Padding(
      key: const ValueKey('arrival-field'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TwoLineIcon(
            Icons.directions_walk,
            color: colors.primary,
            titleStyle: theme.textTheme.labelLarge,
            lineStyle: theme.textTheme.bodyMedium,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Arrival Time', style: theme.textTheme.labelLarge),
                Text(
                  time == null
                      ? 'Not set. Let the stall know when to expect you.'
                      : keepTimes(
                          "I'll arrive around ${arrivalTimeLabel(context, time)}",
                        ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                if (!canChange)
                  Padding(
                    key: const ValueKey('arrival-locked'),
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LineIcon(
                          Icons.lock_outline,
                          base: 14,
                          color: AppColors.textMuted,
                          style: theme.textTheme.bodySmall,
                        ),
                        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
                        Flexible(
                          child: Text(
                            "Can't be changed again",
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (canChange)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('arrival-change'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      onPressed: busy ? null : onChange,
                      child: Text(
                        time == null
                            ? 'Set Arrival Time'
                            : 'Change Arrival Time',
                        textAlign: TextAlign.center,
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

class OrderSectionCard extends StatelessWidget {
  const OrderSectionCard({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: AppSpacing.sm),
          ...children,
        ],
      ),
    );
  }
}

// Two fields side by side, each half the width; the second may be absent.
// On a narrow card or at large text they stack, so labels and prices never
// break mid-phrase.
class OrderFieldPair extends StatelessWidget {
  const OrderFieldPair(this.first, this.second, {super.key});

  // The narrowest card (inside its padding) that still has two columns at
  // normal text: a card on a 360 dp wide screen.
  static const double twoColumnWidth = 290;

  final Widget? first;
  final Widget? second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
      if (scale >= 1.3 || box.maxWidth < twoColumnWidth * scale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [?first, ?second],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first ?? const SizedBox.shrink()),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: second ?? const SizedBox.shrink()),
        ],
      );
    },
  );
}

class OrderField extends StatelessWidget {
  const OrderField({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.highlight = false,
    this.valueWidget,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool highlight;
  // Drawn in place of [value], e.g. the payment line with the card's logo.
  final Widget? valueWidget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The same line height whatever the value's size, so the icons of
          // two fields side by side stay level.
          TwoLineIcon(
            icon,
            color: colors.primary,
            titleStyle: theme.textTheme.labelLarge,
            lineStyle: theme.textTheme.bodyMedium,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelLarge),
                valueWidget ??
                    Text(
                      value,
                      style: highlight
                          ? theme.textTheme.titleMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                            )
                          : theme.textTheme.bodyMedium?.copyWith(
                              color: AppColors.textMuted,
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
