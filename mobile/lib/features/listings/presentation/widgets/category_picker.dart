import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../domain/listing.dart';

IconData categoryIcon(String? category) => switch (category) {
  'Rice' => Icons.rice_bowl_rounded,
  'Noodles' => Icons.ramen_dining_rounded,
  'Desserts' => Icons.cake_rounded,
  'Snacks' => Icons.cookie_rounded,
  'Drinks' => Icons.local_cafe_rounded,
  _ => Icons.restaurant_rounded,
};

class CategoryPicker extends StatelessWidget {
  const CategoryPicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final String? selected;
  final ValueChanged<String> onChanged;

  // Fewer columns when a name wouldn't fit its tile at full size, so names
  // are never shrunk.
  static int _columnsFor(BuildContext context, double width) {
    var columns = LargeText.isLarge(context) ? 2 : 3;
    final style = _CategoryTile.labelStyle(context);
    var widest = 0.0;
    for (final category in ListingOptions.categories) {
      final painter = TextPainter(
        text: TextSpan(text: category, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    double tile(int count) =>
        (width - AppSpacing.sm * (count - 1)) / count - AppSpacing.sm - 4;
    while (columns > 1 && widest > tile(columns)) {
      columns--;
    }
    return columns;
  }

  @override
  Widget build(BuildContext context) {
    // Tiles grow with the text, and large text gets two columns.
    final textScale = LargeText.scaleOf(context);
    final radius = _CategoryTile.radiusFor(context);
    return LayoutBuilder(
      builder: (context, constraints) => GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _columnsFor(context, constraints.maxWidth),
          mainAxisSpacing: AppSpacing.sm,
          crossAxisSpacing: AppSpacing.sm,
          mainAxisExtent: radius * 2 + 32 + 22 * textScale,
        ),
        children: [
          for (final category in ListingOptions.categories)
            _CategoryTile(
              label: category,
              isSelected: category == selected,
              onTap: () => onChanged(category),
            ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  static double radiusFor(BuildContext context) => LargeText.icon(context, 22);

  static TextStyle? labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: isSelected,
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: isSelected ? colors.primaryContainer : AppColors.field,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(
            color: isSelected ? colors.primary : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: radiusFor(context),
                  backgroundColor: isSelected
                      ? colors.primary
                      : colors.primaryContainer,
                  child: Icon(
                    categoryIcon(label),
                    size: LargeText.icon(context, 24),
                    color: isSelected ? colors.onPrimary : colors.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: labelStyle(context)?.copyWith(
                      color: isSelected ? colors.primary : colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
