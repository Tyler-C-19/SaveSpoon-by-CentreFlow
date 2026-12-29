import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/option_grid.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../map/data/position_source.dart';
import '../../../map/presentation/providers/user_location_provider.dart';
import '../../../map/presentation/widgets/location_note.dart';
import '../../domain/listing.dart';
import '../../domain/search_filters.dart';

const String allergenNote = 'Based on what stalls declare. Check Food Details.';

String maxPriceLabel(double? price) =>
    price == null ? 'Any Price' : 'Up to ${moneyLabel(price)}';

// Returns the new filters, or null when closed without applying.
Future<SearchFilters?> showFilterSheet(
  BuildContext context, {
  required SearchFilters current,
  required bool hasKeyword,
  bool showSort = true,
}) => showModalBottomSheet<SearchFilters>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) =>
      FilterSheet(current: current, hasKeyword: hasKeyword, showSort: showSort),
);

class FilterSheet extends StatefulWidget {
  const FilterSheet({
    super.key,
    required this.current,
    required this.hasKeyword,
    this.showSort = true,
  });

  // The sheet never covers more than this share of the screen; it scrolls inside.
  static const double maxShare = 0.9;

  final SearchFilters current;
  final bool hasKeyword;
  // The map has no order, so its sheet leaves out Sort By.
  final bool showSort;

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late SearchFilters _draft = widget.current.forKeyword(
    hasKeyword: widget.hasKeyword,
  );

  SearchSort get _defaultSort =>
      widget.hasKeyword ? SearchSort.bestMatch : SearchSort.recommended;

  void _update(SearchFilters next) => setState(() => _draft = next);

  bool _nearestBlocked = false;
  bool _locating = false;

  static const String noFix = "Couldn't find your location. Try again.";

  // Nearest needs the customer's location, so picking it asks for it.
  Future<void> _pickNearest(UserLocationProvider location) async {
    if (location.position == null) {
      setState(() => _locating = true);
      await location.requestAndLocate();
      if (!mounted) return;
      setState(() => _locating = false);
    }
    if (location.position == null) {
      setState(() => _nearestBlocked = true);
      return;
    }
    setState(() => _nearestBlocked = false);
    _update(_draft.copyWith(sort: SearchSort.nearest));
  }

  Set<String> _toggled(Set<String> values, String value) =>
      values.contains(value)
      ? ({...values}..remove(value))
      : {...values, value};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = widget.current.forKeyword(hasKeyword: widget.hasKeyword);
    final changed = _draft != current;
    final location = context.watch<UserLocationProvider?>();
    final sorts = [
      for (final sort in SearchSort.values)
        if ((sort != SearchSort.bestMatch || widget.hasKeyword) &&
            (sort != SearchSort.nearest || location != null))
          sort,
    ];
    final selectedSort = _draft.sortFor(hasKeyword: widget.hasKeyword);
    final price = _draft.maxPrice ?? SearchFilters.highestMaxPrice;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * FilterSheet.maxShare,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeading('Filter and Sort'),
          Flexible(
            child: ScrollEdgeFade(
              maskKey: const ValueKey('filter-sheet-fade'),
              child: SingleChildScrollView(
                key: const ValueKey('filter-sheet-scroll'),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.showSort) ...[
                      const _Heading('Sort By'),
                      _Options(
                        labels: [for (final sort in sorts) sort.label],
                        children: [
                          for (final sort in sorts)
                            ChoiceChip(
                              key: ValueKey('sort-${sort.value}'),
                              showCheckmark: false,
                              label: _Choice(
                                sort.label,
                                selected: sort == selectedSort,
                              ),
                              selected: sort == selectedSort,
                              side: _edge(context, sort == selectedSort),
                              onSelected: _locating
                                  ? null
                                  : (_) => sort == SearchSort.nearest
                                        ? _pickNearest(location!)
                                        : _update(
                                            _draft.copyWith(
                                              sort: sort == _defaultSort
                                                  ? null
                                                  : sort,
                                            ),
                                          ),
                            ),
                        ],
                      ),
                      if (_nearestBlocked && location != null)
                        location.access == LocationAccess.allowed
                            ? Padding(
                                key: const ValueKey('nearest-no-fix'),
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.xs,
                                ),
                                child: Text(
                                  noFix,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              )
                            : const LocationNote.compact(
                                padding: EdgeInsets.only(top: AppSpacing.xs),
                              ),
                    ],
                    const _Heading('Category'),
                    _Options(
                      labels: ListingOptions.categories,
                      children: [
                        for (final category in ListingOptions.categories)
                          FilterChip(
                            key: ValueKey('filter-category-$category'),
                            showCheckmark: false,
                            label: _Choice(
                              category,
                              selected: _draft.categories.contains(category),
                            ),
                            selected: _draft.categories.contains(category),
                            side: _edge(
                              context,
                              _draft.categories.contains(category),
                            ),
                            onSelected: (_) => _update(
                              _draft.copyWith(
                                categories: _toggled(
                                  _draft.categories,
                                  category,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const _Heading('Show Only'),
                    _Options(
                      labels: const [
                        'Halal Only',
                        'Favourites',
                        'Pickup Open Now',
                        'Takes Card',
                      ],
                      children: [
                        FilterChip(
                          key: const ValueKey('filter-halal'),
                          showCheckmark: false,
                          label: _Choice(
                            'Halal Only',
                            selected: _draft.halalOnly,
                          ),
                          selected: _draft.halalOnly,
                          side: _edge(context, _draft.halalOnly),
                          onSelected: (value) =>
                              _update(_draft.copyWith(halalOnly: value)),
                        ),
                        FilterChip(
                          key: const ValueKey('filter-favourites'),
                          showCheckmark: false,
                          label: _Choice(
                            'Favourites',
                            selected: _draft.favouritesOnly,
                          ),
                          selected: _draft.favouritesOnly,
                          side: _edge(context, _draft.favouritesOnly),
                          onSelected: (value) =>
                              _update(_draft.copyWith(favouritesOnly: value)),
                        ),
                        FilterChip(
                          key: const ValueKey('filter-open-now'),
                          showCheckmark: false,
                          label: _Choice(
                            'Pickup Open Now',
                            selected: _draft.openNow,
                          ),
                          selected: _draft.openNow,
                          side: _edge(context, _draft.openNow),
                          onSelected: (value) =>
                              _update(_draft.copyWith(openNow: value)),
                        ),
                        FilterChip(
                          key: const ValueKey('filter-takes-card'),
                          showCheckmark: false,
                          label: _Choice(
                            'Takes Card',
                            selected: _draft.takesCard,
                          ),
                          selected: _draft.takesCard,
                          side: _edge(context, _draft.takesCard),
                          onSelected: (value) =>
                              _update(_draft.copyWith(takesCard: value)),
                        ),
                      ],
                    ),
                    _Heading('Max Price: ${maxPriceLabel(_draft.maxPrice)}'),
                    Slider(
                      key: const ValueKey('filter-max-price'),
                      value: price,
                      min: SearchFilters.lowestMaxPrice,
                      max: SearchFilters.highestMaxPrice,
                      divisions:
                          (SearchFilters.highestMaxPrice -
                                  SearchFilters.lowestMaxPrice)
                              .round(),
                      label: maxPriceLabel(_draft.maxPrice),
                      onChanged: (value) => _update(
                        _draft.copyWith(
                          maxPrice: value >= SearchFilters.highestMaxPrice
                              ? null
                              : value,
                        ),
                      ),
                    ),
                    const _Heading('Avoid Allergens'),
                    _Options(
                      labels: [
                        for (final allergen in ListingOptions.allergens)
                          allergenLabel(allergen),
                      ],
                      children: [
                        for (final allergen in ListingOptions.allergens)
                          FilterChip(
                            key: ValueKey('filter-avoid-$allergen'),
                            showCheckmark: false,
                            label: _Choice(
                              allergenLabel(allergen),
                              selected: _draft.avoid.contains(allergen),
                            ),
                            selected: _draft.avoid.contains(allergen),
                            side: _edge(
                              context,
                              _draft.avoid.contains(allergen),
                            ),
                            onSelected: (_) => _update(
                              _draft.copyWith(
                                avoid: _toggled(_draft.avoid, allergen),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    InfoBox.text(allergenNote),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: _footer(context, changed),
          ),
        ],
      ),
    );
  }

  // Side by side, or at large text two full-width rows with Apply on top.
  Widget _footer(BuildContext context, bool changed) {
    final theme = Theme.of(context);
    final reset = OutlinedButton(
      key: const ValueKey('filter-reset'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: theme.colorScheme.primary,
        side: BorderSide(
          color: _draft.isEmpty
              ? theme.colorScheme.outlineVariant
              : theme.colorScheme.primary,
          width: 1.5,
        ),
      ),
      onPressed: _draft.isEmpty ? null : () => _update(SearchFilters.none),
      child: const Text('Reset', textAlign: TextAlign.center),
    );
    final apply = FilledButton(
      key: const ValueKey('filter-apply'),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: changed ? () => Navigator.of(context).pop(_draft) : null,
      child: const Text('Apply', textAlign: TextAlign.center),
    );
    if (LargeText.isLarge(context)) {
      return Column(
        key: const ValueKey('filter-buttons-stacked'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          apply,
          const SizedBox(height: AppSpacing.sm),
          reset,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: reset),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: apply),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.sm),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

// Chips of one width in rows of 2 or 3, or 1 when a label needs it.
class _Options extends StatelessWidget {
  const _Options({required this.labels, required this.children});

  final List<String> labels;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      OptionGrid(labels: labels, children: children);
}

// A chip's words with a tick in front once it is picked, so the choice never
// rests on colour alone. Where the tick leaves too little room, both are drawn
// a little smaller, so picking a chip never moves the others.
class _Choice extends StatelessWidget {
  const _Choice(this.text, {required this.selected});

  final String text;
  final bool selected;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: selected
        ? FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check,
                  size: LargeText.icon(context, 16),
                  color: DefaultTextStyle.of(context).style.color,
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
                Text(text, maxLines: 1),
              ],
            ),
          )
        : Text(
            text,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
  );
}

// A picked chip gets a 2 dp brand-green edge, so the pick never rests on
// colour fill alone.
BorderSide _edge(BuildContext context, bool selected) {
  final colors = Theme.of(context).colorScheme;
  return selected
      ? BorderSide(color: colors.primary, width: 2)
      : BorderSide(color: colors.outlineVariant);
}

// The filter icon with the number of filters on, set out at the icon's
// top-right corner so the icon itself still shows.
class FilterCountIcon extends StatelessWidget {
  const FilterCountIcon({super.key, required this.count, this.size});

  final int count;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    return Badge(
      isLabelVisible: count > 0,
      offset: Offset(ltr ? 12 : -12, -6),
      label: Text('$count', textScaler: LargeText.ribbonScaler(context)),
      child: Icon(Icons.tune, size: size),
    );
  }
}
