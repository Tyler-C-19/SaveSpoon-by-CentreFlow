import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/chip_row.dart';
import '../../domain/listing.dart';
import '../../domain/search_filters.dart';
import 'filter_sheet.dart';
import 'size_fade.dart';

// One removable chip per active filter or chosen sort, under the search box,
// on one line that scrolls sideways and fades at an edge with more past it.
// Clear All ends the line. A [keyword] read from a sentence gets its own chip
// first.
class ActiveFilterChips extends StatefulWidget {
  const ActiveFilterChips({
    super.key,
    required this.filters,
    required this.hasKeyword,
    required this.onChanged,
    this.keyword,
    this.onKeywordRemoved,
    this.nearLabel,
  });

  static const Duration leaving = sizeFadeDuration;

  final SearchFilters filters;
  final bool hasKeyword;
  final ValueChanged<SearchFilters> onChanged;
  final String? keyword;
  // Called just before [onChanged] when the keyword chip goes.
  final VoidCallback? onKeywordRemoved;
  // Names the Nearest sort's starting point, such as "Near FC".
  final String? nearLabel;

  @override
  State<ActiveFilterChips> createState() => _ActiveFilterChipsState();
}

class _ActiveFilterChipsState extends State<ActiveFilterChips> {
  // Chips fading and closing up before their filter is removed.
  final Set<String> _leaving = {};
  Timer? _remove;

  @override
  void didUpdateWidget(ActiveFilterChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filters != widget.filters ||
        oldWidget.keyword != widget.keyword) {
      _leaving.clear();
    }
  }

  @override
  void dispose() {
    _remove?.cancel();
    super.dispose();
  }

  void _removeChip(Set<String> keys) {
    setState(() => _leaving.addAll(keys));
    _remove?.cancel();
    _remove = Timer(sizeFadeDurationOf(context), () {
      // Several quick taps remove every chip that was tapped; removing them
      // all is the same as Clear All.
      var next = widget.filters.forKeyword(hasKeyword: widget.hasKeyword);
      if (_leaving.contains('keyword')) widget.onKeywordRemoved?.call();
      if (_leaving.containsAll([for (final (key, _, _) in _chips(next)) key])) {
        widget.onChanged(SearchFilters.none);
        return;
      }
      for (final key in _leaving) {
        for (final (chipKey, _, without) in _chips(next)) {
          if (chipKey == key) next = without;
        }
      }
      widget.onChanged(next);
    });
  }

  List<(String, String, SearchFilters)> _chips(SearchFilters shown) => [
    if (widget.keyword case final keyword? when keyword.isNotEmpty)
      ('keyword', '"$keyword"', shown),
    if (shown.sort != null)
      (
        'sort',
        shown.sort == SearchSort.nearest && widget.nearLabel != null
            ? widget.nearLabel!
            : shown.sort!.label,
        shown.copyWith(sort: null),
      ),
    for (final category in ListingOptions.categories)
      if (shown.categories.contains(category))
        (
          'category-$category',
          category,
          shown.copyWith(categories: {...shown.categories}..remove(category)),
        ),
    if (shown.halalOnly)
      ('halal', 'Halal Only', shown.copyWith(halalOnly: false)),
    if (shown.maxPrice != null)
      (
        'max-price',
        maxPriceLabel(shown.maxPrice),
        shown.copyWith(maxPrice: null),
      ),
    for (final allergen in ListingOptions.allergens)
      if (shown.avoid.contains(allergen))
        (
          'avoid-$allergen',
          'Avoid ${allergenLabel(allergen)}',
          shown.copyWith(avoid: {...shown.avoid}..remove(allergen)),
        ),
    if (shown.favouritesOnly)
      ('favourites', 'Favourites', shown.copyWith(favouritesOnly: false)),
    if (shown.openNow)
      ('open-now', 'Pickup Open Now', shown.copyWith(openNow: false)),
    if (shown.takesCard)
      ('takes-card', 'Takes Card', shown.copyWith(takesCard: false)),
  ];

  @override
  Widget build(BuildContext context) {
    final chips = _chips(
      widget.filters.forKeyword(hasKeyword: widget.hasKeyword),
    );
    if (chips.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      // Clear All comes last on the line, so it never sits over a chip.
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: ChipRow(
          key: const ValueKey('active-filter-row'),
          padding: EdgeInsets.zero,
          spacing: 0,
          children: [
            for (final (key, label, _) in chips)
              SizeFadeLeave(
                key: ValueKey('active-filter-space-$key'),
                axis: Axis.horizontal,
                leaving: _leaving.contains(key),
                child: Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: InputChip(
                    key: ValueKey('active-filter-$key'),
                    label: Text(label),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    deleteIcon: Icon(
                      Icons.close,
                      size: LargeText.buttonIcon(context),
                    ),
                    onDeleted: () => _removeChip({key}),
                    deleteButtonTooltipMessage: 'Remove',
                  ),
                ),
              ),
            TextButton(
              key: const ValueKey('active-filter-clear-all'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () =>
                  _removeChip({for (final (key, _, _) in chips) key}),
              child: const Text(
                'Clear All',
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
