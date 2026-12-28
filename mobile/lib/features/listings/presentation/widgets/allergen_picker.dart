import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/listing.dart';
import '../../domain/listing_validators.dart';

class AllergenPicker extends StatelessWidget {
  const AllergenPicker({
    super.key,
    required this.selected,
    required this.onToggled,
    required this.otherAllergens,
    required this.onSuggest,
    required this.isSuggesting,
    required this.usedAi,
    required this.confirmed,
    required this.onConfirmed,
    this.foundNothing = false,
  });

  final Set<String> selected;
  final ValueChanged<String> onToggled;
  final TextEditingController otherAllergens;
  final VoidCallback onSuggest;
  final bool isSuggesting;
  final bool usedAi;
  final bool confirmed;
  final ValueChanged<bool> onConfirmed;
  final bool foundNothing;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Allergens', style: textTheme.titleMedium),
        Text(
          'Let AI suggest them from your item name and description.',
          style: textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
        ),
      ],
    );
    final suggest = Tooltip(
      message: 'Suggest allergens with SaveSpoon AI',
      child: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
        onPressed: isSuggesting ? null : onSuggest,
        icon: isSuggesting
            ? SizedBox.square(
                dimension: LargeText.buttonIcon(context, 16),
                child: const CircularProgressIndicator(strokeWidth: 2),
              )
            : LargeText.buttonLead(context, const Icon(Icons.auto_awesome)),
        label: Text(
          isSuggesting ? 'Thinking…' : 'SaveSpoon AI',
          textAlign: TextAlign.center,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // On narrow screens or with large text the button goes under the
        // helper so the helper keeps the full width.
        LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth < 320 || LargeText.isLarge(context)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading,
                    const SizedBox(height: AppSpacing.sm),
                    suggest,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: AppSpacing.sm),
                    suggest,
                  ],
                ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          // Large chips fill their tap area, which spaces the rows otherwise.
          runSpacing: LargeText.isLarge(context) ? AppSpacing.sm : 0,
          children: [
            for (final allergen in ListingOptions.allergens)
              FilterChip(
                label: Text(allergenLabel(allergen)),
                selected: selected.contains(allergen),
                onSelected: (_) => onToggled(allergen),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        AppTextField(
          label: 'Other allergens (optional)',
          controller: otherAllergens,
          validator: ListingValidators.otherAllergens,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Separate with commas, such as "Cashew, Almond". '
          'Leave empty for "None declared".',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppColors.textMuted),
        ),
        if (usedAi) ...[
          const SizedBox(height: AppSpacing.sm),
          InfoBox(
            key: const ValueKey('ai-allergen-warning'),
            icon: Icons.warning_amber_rounded,
            tone: InfoTone.warning,
            action: Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  "I've checked the allergens",
                  style: TextStyle(color: AppColors.onWarning),
                ),
                value: confirmed,
                onChanged: (value) => onConfirmed(value ?? false),
              ),
            ),
            child: Text(
              foundNothing
                  ? "SaveSpoon AI found no allergens, but that doesn't "
                        'mean the food is free of them. SaveSpoon AI can '
                        'make mistakes. Check these allergens before saving.'
                  : 'SaveSpoon AI can make mistakes. Check these '
                        'allergens before saving.',
            ),
          ),
        ],
      ],
    );
  }
}
