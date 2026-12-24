import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../domain/listing_repeat.dart';
import '../../domain/listing_validators.dart';

// What the vendor has chosen so far; [value] is what gets saved.
class RepeatDraft {
  RepeatDraft([ListingRepeat? saved])
    : on = saved != null,
      days = {...saved?.days ?? ListingRepeat.everyDay},
      stock = TextEditingController(text: saved?.quantity.toString() ?? '');

  bool on;
  final Set<int> days;
  final TextEditingController stock;

  bool get isValid =>
      !on || (days.isNotEmpty && ListingValidators.stock(stock.text) == null);

  ListingRepeat? get value => on && isValid
      ? ListingRepeat(
          days: days.toList()..sort(),
          quantity: int.parse(stock.text.trim()),
        )
      : null;

  bool changedFrom(ListingRepeat? saved) {
    final now = value;
    return now == null ? saved != null : !now.sameAs(saved);
  }

  void dispose() => stock.dispose();
}

const String onCaption =
    'After each pickup ends, the next round goes on sale by itself at the '
    'same times.';
const String offCaption = 'Off. Relist it yourself after each pickup ends.';

class RepeatSettings extends StatelessWidget {
  const RepeatSettings({
    super.key,
    required this.draft,
    required this.onChanged,
    this.fallbackStock,
    this.enabled = true,
    this.showErrors = false,
  });

  final RepeatDraft draft;
  final VoidCallback onChanged;
  // Copied into "Stock each day" when repeating is first turned on.
  final String Function()? fallbackStock;
  final bool enabled;
  final bool showErrors;

  void _switch(bool on) {
    draft.on = on;
    if (on && draft.stock.text.trim().isEmpty) {
      draft.stock.text = fallbackStock?.call().trim() ?? '';
    }
    onChanged();
  }

  void _toggle(int day) {
    if (!draft.days.remove(day)) draft.days.add(day);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const ValueKey('repeat-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Repeat on set days'),
          subtitle: FoldSwitcher(
            child: Text(
              draft.on ? onCaption : offCaption,
              key: ValueKey(draft.on),
            ),
          ),
          value: draft.on,
          onChanged: enabled ? _switch : null,
        ),
        FoldSwitcher(
          child: draft.on
              ? Column(
                  key: const ValueKey('repeat-details'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final day in ListingRepeat.everyDay)
                          FilterChip(
                            key: ValueKey('repeat-day-$day'),
                            label: Text(ListingRepeat.dayName(day)),
                            selected: draft.days.contains(day),
                            showCheckmark: false,
                            onSelected: enabled ? (_) => _toggle(day) : null,
                          ),
                      ],
                    ),
                    if (showErrors && draft.days.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(
                          'Choose at least one day.',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      key: const ValueKey('repeat-stock'),
                      label: 'Stock each day',
                      icon: Icons.inventory_2_outlined,
                      controller: draft.stock,
                      keyboardType: TextInputType.number,
                      validator: ListingValidators.stock,
                    ),
                  ],
                )
              : const SizedBox.shrink(key: ValueKey('repeat-off')),
        ),
      ],
    );
  }
}
