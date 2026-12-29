import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/option_grid.dart';
import '../../../../core/widgets/switch_row.dart';
import '../../domain/listing_repeat.dart';
import '../../domain/listing_validators.dart';
import 'icon_text_field.dart';
import 'size_fade.dart';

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

  // All seven on one row when they fit, else rows of four (4 + 3), else two.
  static int _dayColumns(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge;
    var widest = 0.0;
    for (final day in ListingRepeat.everyDay) {
      final painter = TextPainter(
        text: TextSpan(text: ListingRepeat.dayName(day), style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    for (final columns in [7, 4, 2]) {
      if (widest + OptionGrid.chipPadding <=
          OptionGrid.widthFor(width, columns)) {
        return columns;
      }
    }
    return 1;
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
        SwitchRow(
          switchKey: const ValueKey('repeat-switch'),
          title: const Text('Repeat on Set Days'),
          subtitle: SizeFadeSwitcher(
            inTurn: true,
            child: Text(
              draft.on ? onCaption : offCaption,
              key: ValueKey(draft.on),
            ),
          ),
          value: draft.on,
          onChanged: enabled ? _switch : null,
        ),
        SizeFadeSwitcher(
          child: draft.on
              ? Column(
                  key: const ValueKey('repeat-details'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Equal-width day pills in even rows; a chosen day also
                    // gets a green edge, so colour isn't the only sign.
                    LayoutBuilder(
                      builder: (context, constraints) => OptionGrid(
                        columns: _dayColumns(context, constraints.maxWidth),
                        children: [
                          for (final day in ListingRepeat.everyDay)
                            FilterChip(
                              key: ValueKey('repeat-day-$day'),
                              label: OptionLabel(ListingRepeat.dayName(day)),
                              selected: draft.days.contains(day),
                              showCheckmark: false,
                              side: BorderSide(
                                color: draft.days.contains(day)
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outlineVariant,
                                width: draft.days.contains(day) ? 2 : 1,
                              ),
                              onSelected: enabled ? (_) => _toggle(day) : null,
                            ),
                        ],
                      ),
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
                    IconTextField(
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
