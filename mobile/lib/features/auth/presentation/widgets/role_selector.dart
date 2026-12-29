import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'word_fit_text.dart';

class RoleSelector extends StatelessWidget {
  const RoleSelector({super.key, required this.role, required this.onChanged});

  // About the width "Customer" needs at normal text size.
  static const double _wordRoom = 84;
  static const double _border = 1.5;
  static const String _vendorLine = 'Sell leftover stock';
  static const String _customerLine = 'Buy surplus food';

  final String role;
  final ValueChanged<String> onChanged;

  static bool _onOneLine(BuildContext context, String text, double width) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style
            .merge(Theme.of(context).textTheme.bodySmall),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final fits = painter.width <= width - _border * 2;
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'I want to join as',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final vendor = _RoleCard(
              title: 'Vendor',
              icon: Icons.storefront_outlined,
              description: _vendorLine,
              selected: role == 'vendor',
              onTap: () => onChanged('vendor'),
            );
            final customer = _RoleCard(
              title: 'Customer',
              icon: Icons.shopping_bag_outlined,
              description: _customerLine,
              selected: role == 'customer',
              onTap: () => onChanged('customer'),
            );
            final cardText =
                (constraints.maxWidth - AppSpacing.sm) / 2 - AppSpacing.md * 2;
            final fitsSideBySide =
                cardText >= MediaQuery.textScalerOf(context).scale(_wordRoom) &&
                _onOneLine(context, _vendorLine, cardText) &&
                _onOneLine(context, _customerLine, cardText);
            if (!fitsSideBySide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  vendor,
                  const SizedBox(height: AppSpacing.sm),
                  customer,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: vendor),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: customer),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.icon,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: selected ? colors.primaryContainer : AppColors.field,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(
              color: selected ? colors.primary : Colors.transparent,
              width: RoleSelector._border,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: selected ? colors.primary : AppColors.textMuted,
              ),
              const SizedBox(height: AppSpacing.xs),
              WordFitText(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              Text(
                description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
