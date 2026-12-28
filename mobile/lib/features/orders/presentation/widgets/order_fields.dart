import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/order.dart';
import 'arrival_time_sheet.dart';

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
          Icon(Icons.directions_walk, size: 20, color: colors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Arrival Time', style: theme.textTheme.labelLarge),
                Text(
                  time == null
                      ? 'Not set. Let the vendor know when to expect you.'
                      : "I'll arrive around ${arrivalTimeLabel(context, time)}",
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                if (!canChange)
                  Padding(
                    key: const ValueKey('arrival-locked'),
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lock_outline,
                          size: 14,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: AppSpacing.xs),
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
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: busy ? null : onChange,
                      child: Text(
                        time == null
                            ? 'Set Arrival Time'
                            : 'Change Arrival Time',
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
class OrderFieldPair extends StatelessWidget {
  const OrderFieldPair(this.first, this.second, {super.key});

  final Widget? first;
  final Widget? second;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: first ?? const SizedBox.shrink()),
      const SizedBox(width: AppSpacing.sm),
      Expanded(child: second ?? const SizedBox.shrink()),
    ],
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
          Icon(icon, size: 20, color: colors.primary),
          const SizedBox(width: AppSpacing.sm),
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
