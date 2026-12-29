import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/chip_row.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../providers/listing_changes.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import '../widgets/add_listing_button.dart';
import '../widgets/listing_card.dart';
import '../widgets/listing_card_rows.dart';
import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import 'relist_page.dart';

enum ListingSort { newest, lowStock, pricing, popularity }

extension on ListingSort {
  String get label => switch (this) {
    ListingSort.newest => 'Newest',
    ListingSort.lowStock => 'Low Stock',
    ListingSort.pricing => 'Pricing',
    ListingSort.popularity => 'Popularity',
  };
}

// Newest first is how the server sends them; the others keep that order on ties.
List<Listing> sortListings(List<Listing> listings, ListingSort sort) {
  final int Function(Listing a, Listing b)? compare = switch (sort) {
    ListingSort.newest => null,
    ListingSort.lowStock => (a, b) => a.quantityAvailable.compareTo(
      b.quantityAvailable,
    ),
    ListingSort.pricing => (a, b) => a.discountedPrice.compareTo(
      b.discountedPrice,
    ),
    ListingSort.popularity => (a, b) => b.soldCount.compareTo(a.soldCount),
  };
  if (compare == null) return [...listings];
  final indexed = listings.indexed.toList()
    ..sort((a, b) {
      final result = compare(a.$2, b.$2);
      return result != 0 ? result : a.$1.compareTo(b.$1);
    });
  return [for (final (_, listing) in indexed) listing];
}

// Listed means customers can see and order it now; everything else is unlisted.
// Just-relisted items first, then listed, then unlisted; the chosen sort
// still orders items within each group.
List<Listing> prioritiseListings(
  List<Listing> listings,
  Set<String> relistedIds,
  DateTime now,
) => [
  for (final item in listings)
    if (relistedIds.contains(item.id)) item,
  for (final item in listings)
    if (!relistedIds.contains(item.id) && item.isAvailableAt(now)) item,
  for (final item in listings)
    if (!relistedIds.contains(item.id) && !item.isAvailableAt(now)) item,
];

List<Listing> filterListings(
  List<Listing> listings,
  bool? listedOnly,
  DateTime now,
) => listedOnly == null
    ? listings
    : [
        for (final item in listings)
          if (item.isAvailableAt(now) == listedOnly) item,
      ];

class VendorListingsPage extends StatefulWidget {
  const VendorListingsPage({super.key});

  @override
  State<VendorListingsPage> createState() => _VendorListingsPageState();
}

class _VendorListingsPageState extends State<VendorListingsPage>
    with AutoRefresh, ReloadOnListingChanges {
  List<Listing>? _listings;
  String? _error;
  ListingSort _sort = ListingSort.newest;
  // Null shows all; true only listed; false only unlisted.
  bool? _listedOnly;
  final Set<String> _relistedIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> autoRefresh() => _load(silent: true);

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _listings = null;
        _error = null;
      });
    }
    try {
      final listings = await context.read<ListingRepository>().fetchMine();
      if (mounted) {
        setState(() {
          _listings = listings;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      _failed(e.message, silent: silent);
    } catch (_) {
      _failed(ServerMessages.unreadable, silent: silent);
    }
  }

  void _failed(String message, {required bool silent}) {
    if (!mounted) return;
    if (_listings == null) {
      setState(() => _error = message);
    } else if (!silent) {
      showFailureSnackBar(
        context,
        what: "Couldn't load your listings.",
        reason: message,
        onRetry: _load,
      );
    }
  }

  // Centred in the room left under the heading, above the nav bar, with a
  // Try Again button that stays in view.
  Widget _scrollable(Widget child) =>
      SliverStateArea(padding: EdgeInsets.zero, child: child);

  Future<void> _addListing() async {
    final mine = _listings ?? const <Listing>[];
    final result = await context.push<Listing>(
      AppRoutes.vendorAddListing,
      extra: mine,
    );
    if (result == null || !mounted) return;
    // A listing the vendor already had was relisted from the same-name popup.
    if (mine.any((item) => item.id == result.id)) {
      _relisted(result);
      return;
    }
    setState(() => _listings = [result, ...mine]);
  }

  Future<void> _relistListing(Listing listing) async {
    final relisted = await context.push<Listing>(
      AppRoutes.vendorRelistFor(listing.id),
      extra: listing,
    );
    if (relisted != null && mounted) _relisted(relisted);
  }

  void _relisted(Listing listing) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(relistedMessage(listing))));
    _relistedIds.add(listing.id);
    _load(silent: true);
  }

  Future<void> _openListing(Listing listing) async {
    await context.push<void>(
      AppRoutes.vendorListingFor(listing.id),
      extra: listing,
    );
    if (!mounted) return;
    await _load(silent: true);
    // A newer listedAt means it was relisted from its own page.
    final latest = _listings
        ?.where((item) => item.id == listing.id)
        .firstOrNull;
    final before = listing.listedAt;
    final after = latest?.listedAt;
    if (before != null && after != null && after.isAfter(before) && mounted) {
      setState(() => _relistedIds.add(listing.id));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The ribbon lasts only while the vendor stays on this tab.
    if (!TickerMode.valuesOf(context).enabled) _relistedIds.clear();
  }

  // One labelled group of single-choice chips on one line that scrolls
  // sideways. The label sits at the left, or above the chips when it would
  // take too much of the row.
  Widget _chipRow<T>(
    String label,
    List<(String, T)> options,
    T selected,
    ValueChanged<T> onChanged,
  ) {
    final style = Theme.of(context).textTheme.labelLarge
        ?.copyWith(color: AppColors.textMuted);
    final heading = Text(label, style: style);
    final chips = ChipRow(
      key: ValueKey('listing-chips-$label'),
      padding: EdgeInsets.zero,
      children: [
        for (final (text, value) in options)
          ChoiceChip(
            label: Text(text),
            selected: selected == value,
            onSelected: (_) => setState(() => onChanged(value)),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelWidth = [
          for (final text in _chipLabels) textWidthOf(context, text, style),
        ].reduce((a, b) => a > b ? a : b);
        if (LargeText.isLarge(context) ||
            labelWidth > constraints.maxWidth * 0.3) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [heading, chips],
          );
        }
        return Row(
          children: [
            SizedBox(width: labelWidth + AppSpacing.sm, child: heading),
            Expanded(child: chips),
          ],
        );
      },
    );
  }

  static const List<String> _chipLabels = ['Show', 'Sort By'];

  Widget _chips() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _chipRow<bool?>(
        _chipLabels[0],
        const [('All', null), ('Listed', true), ('Unlisted', false)],
        _listedOnly,
        (value) => _listedOnly = value,
      ),
      const SizedBox(height: AppSpacing.xs),
      _chipRow<ListingSort>(
        _chipLabels[1],
        [for (final sort in ListingSort.values) (sort.label, sort)],
        _sort,
        (value) => _sort = value,
      ),
    ],
  );

  Widget _bodySliver(BuildContext context) {
    if (_error != null) {
      return _scrollable(
        LoadError(
          title: "Couldn't load your listings",
          message: _error!,
          onRetry: _load,
        ),
      );
    }
    final loaded = _listings;
    if (loaded == null) {
      return _scrollable(const CircularProgressIndicator());
    }
    if (loaded.isEmpty) {
      return _scrollable(
        const StateMessage(
          icon: Icons.fastfood_outlined,
          title: 'No listings yet',
          message: 'Add your surplus food so customers can find it.',
        ),
      );
    }
    final now = DateTime.now();
    final listings = prioritiseListings(
      sortListings(filterListings(loaded, _listedOnly, now), _sort),
      _relistedIds,
      now,
    );
    if (listings.isEmpty) {
      return _scrollable(
        Text(
          _listedOnly == true
              ? 'Nothing is listed right now.'
              : 'Nothing is unlisted right now.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.textMuted),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      sliver: ListingCardRows(
        listings: listings,
        showBadges: false,
        cardBuilder: (listing) => ListingCard(
          key: ValueKey(listing.id),
          listing: listing,
          onTap: () => _openListing(listing),
          relisted: _relistedIds.contains(listing.id),
          onRelist: () => _relistListing(listing),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final headingStyle = Theme.of(context).textTheme.headlineSmall
        ?.copyWith(fontWeight: FontWeight.w800);
    return SafeArea(
      child: ScrollEdgeFade(
        // The tab shell fades the top.
        start: false,
        child: RefreshIndicator(
          onRefresh: () => _load(silent: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.md,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // One line: the button drops to its icon when the
                      // title needs the room.
                      HeadingWithAction(
                        title: 'All Listings',
                        style: headingStyle,
                        label: AddListingButton.label,
                        button: AddListingButton(onPressed: _addListing),
                        iconButton: AddListingButton(
                          onPressed: _addListing,
                          iconOnly: true,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (_listings?.isNotEmpty ?? false) ...[
                        _chips(),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                sliver: _bodySliver(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
