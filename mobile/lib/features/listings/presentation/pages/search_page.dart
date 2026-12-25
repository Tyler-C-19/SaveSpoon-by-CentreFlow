import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../orders/presentation/widgets/list_change.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../../../map/presentation/pages/food_map_page.dart';
import '../../../map/presentation/providers/user_location_provider.dart';
import '../../../seller_profile/domain/geo_point.dart';
import '../../data/listing_repository.dart';
import '../../data/recent_searches.dart';
import '../../data/saved_filters.dart';
import '../../domain/listing.dart';
import '../../domain/search_filters.dart';
import '../providers/favourites_provider.dart';
import '../providers/listing_changes.dart';
import '../providers/search_shortcut.dart';
import '../widgets/active_filter_chips.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/icon_scale.dart';
import '../widgets/quick_add_button.dart';
import '../widgets/listing_image.dart';
import '../widgets/category_picker.dart';
import '../widgets/search_result_row.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    this.store = const SecureRecentSearchStore(),
    this.filterStore = const SessionSearchFilterStore(),
  });

  static const Duration typingPause = Duration(milliseconds: 150);
  static const int maxLength = 50;

  final RecentSearchStore store;
  final SearchFilterStore filterStore;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage>
    with AutoRefresh, TickerProviderStateMixin {
  static const double _loadMoreDistance = 400;

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  late final ListingChanges _changes;
  late final String _accountId;
  Timer? _typing;

  String _query = '';
  SearchFilters _filters = SearchFilters.none;
  // Showing filtered results with no keyword, after a filter or category tap.
  bool _browsing = false;
  // Goes up with each new list of results, so its rows fade in once.
  int _resultSet = 0;
  // Recent searches fading out before they're removed.
  final Set<String> _leaving = {};
  // Results gone since the last refresh, folding away before they're removed.
  final Set<String> _goneIds = {};
  // Results that came back or are new since the last refresh, growing in.
  final Set<String> _newIds = {};
  // The no-results message folding away as results come back.
  bool _messageLeaving = false;
  bool _clearingRecent = false;
  // Fades the page in when it opens from a shortcut such as View All.
  late final AnimationController _arrive = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: SearchShortcut.filters.value == null ? 1 : 0,
  );
  // The start screen stays hidden until the saved filters have loaded, then
  // fades in, as it does when coming back to it.
  late final AnimationController _startFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  List<Listing>? _results;
  List<Listing> _otherStalls = const [];
  List<String> _recent = const [];
  String? _error;
  String? _loadMoreError;
  bool _searching = false;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _page = 1;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _accountId = context.read<AuthProvider>().user?.id ?? '';
    _scroll.addListener(_onScroll);
    _changes = context.read<ListingChanges>();
    _changes.addListener(_refresh);
    _loadHearts();
    _loadRecent();
    _loadFilters();
    SearchShortcut.filters.addListener(_takeShortcut);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takeShortcut();
    });
  }

  @override
  void dispose() {
    SearchShortcut.filters.removeListener(_takeShortcut);
    _arrive.dispose();
    _startFade.dispose();
    _typing?.cancel();
    _changes.removeListener(_refresh);
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  static String _clean(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ');

  Future<void> _loadRecent() async {
    try {
      final saved = await widget.store.read(_accountId);
      if (mounted) setState(() => _recent = saved);
    } catch (_) {
      // Recent searches are a convenience, so a storage failure shows none.
    }
  }

  Future<void> _loadFilters() async {
    try {
      final saved = await widget.filterStore.read(_accountId);
      if (!mounted || saved.isEmpty || !_filters.isEmpty) return;
      setState(() => _filters = saved);
      // With no keyword, shows what the saved filters find rather than the
      // start screen under their chips.
      if (_query.isEmpty) {
        _browsing = !saved.forKeyword(hasKeyword: false).isEmpty;
        if (!_browsing) return;
      }
      _search(_query);
    } catch (_) {
      // Saved filters are a convenience, so a storage failure starts with none.
    } finally {
      if (mounted && !_showingResults) _startFade.forward();
    }
  }

  bool get _showingResults => _query.isNotEmpty || _browsing;

  // Any change starts again from the first page.
  void _applyFilters(SearchFilters next, {bool browse = false}) {
    setState(() => _filters = next);
    widget.filterStore.write(_accountId, next).catchError((_) {});
    final browsing = (browse || _browsing) && !next.isEmpty;
    if (_query.isEmpty && !browsing) {
      _showStart();
      return;
    }
    _browsing = _query.isEmpty;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _search(_query);
  }

  Future<void> _openFilters() async {
    _focus.unfocus();
    final next = await showFilterSheet(
      context,
      current: _filters,
      hasKeyword: _query.isNotEmpty,
    );
    if (next == null || !mounted) return;
    _applyFilters(next, browse: true);
  }

  void _takeShortcut() {
    final filters = SearchShortcut.filters.value;
    if (filters == null) return;
    SearchShortcut.filters.value = null;
    _arrive.forward(from: 0);
    _typing?.cancel();
    _focus.unfocus();
    _controller.clear();
    _query = '';
    _applyFilters(filters, browse: true);
  }

  void _browseCategory(String category) {
    _focus.unfocus();
    _applyFilters(_filters.copyWith(categories: {category}), browse: true);
  }

  void _saveRecent(List<String> updated) {
    setState(() => _recent = updated);
    widget.store.write(_accountId, updated).catchError((_) {});
  }

  void _remember(String term) => _saveRecent(withRecentSearch(_recent, term));

  // The search shrinks and fades out first, then is removed. Removing the
  // last one folds the whole section away instead.
  void _forget(String term) {
    final others = _recent.where(
      (item) => item != term && !_leaving.contains(item),
    );
    if (others.isEmpty) return _clearRecent();
    setState(() => _leaving.add(term));
  }

  void _forgotten(String term) {
    _leaving.remove(term);
    _saveRecent([
      for (final item in _recent)
        if (item != term) item,
    ]);
  }

  void _clearRecent() => setState(() => _clearingRecent = true);

  void _cleared() {
    _clearingRecent = false;
    _leaving.clear();
    _saveRecent(const []);
  }

  void _onChanged(String text) {
    _typing?.cancel();
    final term = _clean(text);
    if (term.isEmpty) {
      if (_browsing && !_filters.isEmpty) {
        _typing = Timer(SearchPage.typingPause, () => _search(''));
      } else {
        _showStart();
      }
      return;
    }
    _browsing = false;
    setState(() {});
    _typing = Timer(SearchPage.typingPause, () => _search(term));
  }

  void _onSubmitted(String text) {
    _typing?.cancel();
    final term = _clean(text);
    if (term.isEmpty) return;
    _remember(term);
    _search(term);
  }

  void _searchFor(String term, {bool remember = true}) {
    _typing?.cancel();
    _controller.text = term;
    _focus.unfocus();
    if (remember) _remember(term);
    _search(term);
  }

  void _clear() {
    _typing?.cancel();
    _controller.clear();
    _showStart();
  }

  void _showStart() {
    _requestId++;
    setState(() {
      _query = '';
      _browsing = false;
      _results = null;
      _otherStalls = const [];
      _goneIds.clear();
      _newIds.clear();
      _messageLeaving = false;
      _error = null;
      _loadMoreError = null;
      _searching = false;
      _hasMore = false;
      _loadingMore = false;
    });
    _startFade.forward(from: 0);
  }

  // Nearest falls back to the default sort while the location is unknown.
  ({SearchFilters filters, GeoPoint? near}) get _sent {
    if (_filters.sort != SearchSort.nearest) {
      return (filters: _filters, near: null);
    }
    final near = context.read<UserLocationProvider?>()?.position;
    return near == null
        ? (filters: _filters.copyWith(sort: null), near: null)
        : (filters: _filters, near: near);
  }

  // Earlier results stay on screen while the next search loads.
  Future<void> _search(String term, {bool silent = false}) async {
    final request = ++_requestId;
    if (!silent) {
      setState(() {
        _query = term;
        _searching = true;
        _error = null;
        _loadMoreError = null;
      });
    }
    try {
      final sent = _sent;
      final found = await context.read<ListingRepository>().search(
        term,
        filters: sent.filters,
        near: sent.near,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        if (!silent) {
          _resultSet++;
          _goneIds.clear();
          _newIds.clear();
          _messageLeaving = false;
        }
        _results = silent
            ? _keepLeaving(_results ?? const [], found.listings)
            : found.listings;
        _otherStalls = silent
            ? _keepLeaving(_otherStalls, found.otherStalls)
            : found.otherStalls;
        _hasMore = found.hasMore;
        _page = 1;
        _searching = false;
        _error = null;
        _loadMoreError = null;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      if (silent) return;
      setState(() {
        _searching = false;
        _results = null;
        _otherStalls = const [];
        _error = e.message;
      });
    }
  }

  Future<void> _refresh() async {
    if (!_showingResults) return;
    if (_results == null) return _search(_query);
    final request = _requestId;
    try {
      final sent = _sent;
      final found = await context.read<ListingRepository>().search(
        _query,
        filters: sent.filters,
        near: sent.near,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _results = _keepLeaving(_results ?? const [], found.listings);
        _otherStalls = _keepLeaving(_otherStalls, found.otherStalls);
        _hasMore = found.hasMore;
        _page = 1;
        _loadMoreError = null;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  // Tries again on every refresh until the hearts have loaded.
  void _loadHearts() {
    if (_accountId.isEmpty) return;
    context.read<FavouritesProvider>().ensureLoaded(_accountId);
  }

  @override
  Future<void> autoRefresh() async {
    _loadHearts();
    if (_showingResults &&
        _page == 1 &&
        !_loadingMore &&
        !_searching &&
        _results != null) {
      await _search(_query, silent: true);
    }
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < _loadMoreDistance &&
        _loadMoreError == null) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _loadingMore || _searching || _results == null) return;
    final request = _requestId;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final sent = _sent;
      final next = await context.read<ListingRepository>().search(
        _query,
        page: _page + 1,
        filters: sent.filters,
        near: sent.near,
      );
      if (!mounted || request != _requestId) return;
      final seen = {for (final item in _results!) item.id};
      setState(() {
        _results = [
          ..._results!,
          ...next.listings.where((item) => seen.add(item.id)),
        ];
        _hasMore = next.hasMore;
        _page += 1;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loadMoreError = e.message;
        _loadingMore = false;
      });
    }
  }

  Future<void> _open(Listing listing) async {
    preloadListingPhoto(context, listing);
    _focus.unfocus();
    if (_query.isNotEmpty) _remember(_query);
    final message = await context.push<String>(
      AppRoutes.foodDetailsFor(listing.id),
    );
    // Returning to this screen also refreshes it through AutoRefresh.
    if (!mounted || message == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    await _refresh();
  }

  void _showVendor(Listing listing) {
    _focus.unfocus();
    showVendorPane(context, listing: listing, onOpenListing: _open);
  }

  void _prefetchVendor(Listing listing) =>
      context.read<ListingRepository>().prefetchVendorInfo(listing.id);

  List<Listing> _available(List<Listing> listings) {
    final now = DateTime.now();
    return [
      for (final item in listings)
        if (item.isAvailableAt(now)) item,
    ];
  }

  Widget _searchBox() {
    return TextField(
      key: const ValueKey('search-box'),
      controller: _controller,
      focusNode: _focus,
      textInputAction: TextInputAction.search,
      inputFormatters: [LengthLimitingTextInputFormatter(SearchPage.maxLength)],
      onChanged: _onChanged,
      onSubmitted: _onSubmitted,
      decoration: InputDecoration(
        hintText: 'Search by food or vendor',
        prefixIcon: Icon(Icons.search, size: 24 * iconScale(context)),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_searching && _results != null)
              const SizedBox.square(
                key: ValueKey('search-progress'),
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            if (_controller.text.isNotEmpty)
              IconButton(
                tooltip: 'Clear',
                icon: Icon(Icons.close, size: 24 * iconScale(context)),
                onPressed: _clear,
              ),
            _mapButton(),
            _filterButton(),
          ],
        ),
      ),
    );
  }

  Widget _mapButton() {
    return IconButton(
      key: const ValueKey('search-map-button'),
      tooltip: 'Map',
      onPressed: () {
        _focus.unfocus();
        openFoodMap(context, query: _controller.text, filters: _filters);
      },
      icon: Icon(Icons.map_outlined, size: 24 * iconScale(context)),
    );
  }

  Widget _filterButton() {
    final count = _filters
        .forKeyword(hasKeyword: _query.isNotEmpty)
        .activeCount;
    return IconButton(
      key: const ValueKey('filter-button'),
      tooltip: 'Filter and Sort',
      onPressed: _openFilters,
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: Icon(Icons.tune, size: 24 * iconScale(context)),
      ),
    );
  }

  List<Widget> _startSlivers(BuildContext context) {
    final theme = Theme.of(context);
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        sliver: SliverToBoxAdapter(
          child: _SectionTitle(
            icon: Icons.category_outlined,
            color: theme.colorScheme.primary,
            text: 'Browse by Category',
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: _CategoryTile.size * iconScale(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            itemCount: ListingOptions.categories.length,
            separatorBuilder: (context, index) =>
                const SizedBox(width: AppSpacing.sm),
            itemBuilder: (context, index) {
              final category = ListingOptions.categories[index];
              return _CategoryTile(
                category: category,
                onTap: () => _browseCategory(category),
              );
            },
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
      SliverToBoxAdapter(
        child: _recent.isEmpty
            ? const SizedBox.shrink()
            : _Shrink(
                key: const ValueKey('recent-searches'),
                leaving: _clearingRecent,
                onGone: _cleared,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _SectionTitle(
                              icon: Icons.history,
                              color: theme.colorScheme.primary,
                              text: 'Recent Searches',
                            ),
                          ),
                          TextButton(
                            onPressed: _clearingRecent ? null : _clearRecent,
                            child: const Text('Clear All'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final term in _recent)
                            _Shrink(
                              key: ValueKey('recent-fade-$term'),
                              axis: Axis.horizontal,
                              leaving: _leaving.contains(term),
                              onGone: () => _forgotten(term),
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  right: AppSpacing.sm,
                                ),
                                child: _RecentPill(
                                  key: ValueKey('recent-$term'),
                                  term: term,
                                  onTap: () => _searchFor(term),
                                  onRemove: () => _forget(term),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
      ),
    ];
  }

  // The fresh results, with the ones no longer there kept in their places
  // until they've folded away.
  List<Listing> _keepLeaving(List<Listing> shown, List<Listing> fresh) {
    final freshIds = {for (final item in fresh) item.id};
    final shownIds = {for (final item in shown) item.id};
    _newIds.addAll(freshIds.where((id) => !shownIds.contains(id)));
    if (identical(shown, _results) &&
        _available(shown).isEmpty &&
        _available(fresh).isNotEmpty) {
      _messageLeaving = true;
    }
    final merged = [...fresh];
    for (var i = 0; i < shown.length; i++) {
      final item = shown[i];
      if (freshIds.contains(item.id)) continue;
      _goneIds.add(item.id);
      merged.insert(i.clamp(0, merged.length), item);
    }
    return merged;
  }

  void _drop(String id) {
    if (!mounted) return;
    setState(() {
      _goneIds.remove(id);
      _results = _results?.where((item) => item.id != id).toList();
      _otherStalls = _otherStalls.where((item) => item.id != id).toList();
    });
  }

  List<Widget> _rows(List<Listing> listings) => [
    SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      sliver: SliverList.builder(
        itemCount: listings.length,
        itemBuilder: (context, index) {
          final listing = listings[index];
          return ListChange(
            key: ValueKey('$_resultSet-${listing.id}'),
            arriving: _newIds.contains(listing.id),
            leaving: _goneIds.contains(listing.id),
            onGone: () => _drop(listing.id),
            child: Padding(
              padding: EdgeInsets.only(
                bottom: index < listings.length - 1 ? AppSpacing.sm : 0,
              ),
              child: FadeSlideIn(
                index: index,
                child: SearchResultRow(
                  listing: listing,
                  onTap: () => _open(listing),
                  onShowVendor: () => _showVendor(listing),
                  onPressDown: () => _prefetchVendor(listing),
                  actions: ListingActions(listing: listing),
                ),
              ),
            ),
          );
        },
      ),
    ),
  ];

  Widget _heading(IconData icon, String text) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      0,
      AppSpacing.md,
      AppSpacing.sm,
    ),
    sliver: SliverToBoxAdapter(
      child: _SectionTitle(
        icon: icon,
        color: Theme.of(context).colorScheme.primary,
        text: text,
      ),
    ),
  );

  List<Widget> _resultSlivers(BuildContext context) {
    if (_error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: () => _search(_query),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    final loaded = _results;
    if (loaded == null) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }

    final results = _available(loaded);
    final filtered = _filters.hasFilters;
    final message = _Message(
      icon: Icons.search_off,
      title: _query.isEmpty
          ? 'No food matches your filters'
          : "No results for '$_query'",
      text: _query.isEmpty
          ? 'Try removing a filter.'
          : filtered
          ? 'Try another word, or remove a filter.'
          : 'Try another word, or check the spelling.',
    );
    if (results.isEmpty) {
      if (_searching) return const [];
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: FadeSlideIn(
            key: ValueKey('no-results-$_resultSet'),
            index: 0,
            child: message,
          ),
        ),
      ];
    }

    final others = _available(_otherStalls);
    final sort = _filters
        .forKeyword(hasKeyword: _query.isNotEmpty)
        .sortFor(hasKeyword: _query.isNotEmpty);
    return [
      if (_messageLeaving)
        SliverToBoxAdapter(
          child: ListChange(
            key: ValueKey('no-results-leaving-$_resultSet'),
            leaving: true,
            onGone: () {
              if (mounted) setState(() => _messageLeaving = false);
            },
            child: message,
          ),
        ),
      _heading(
        sort == SearchSort.bestMatch ? Icons.auto_awesome : Icons.sort,
        sort.label,
      ),
      ..._rows(results),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: _loadMoreFooter(),
        ),
      ),
      if (others.isNotEmpty) ...[
        _heading(Icons.storefront, 'Other Vendors You Might Like'),
        ..._rows(others),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
      ],
    ];
  }

  Widget _loadMoreFooter() {
    if (_loadingMore) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _loadMoreError;
    if (error == null) return const SizedBox.shrink();
    return Column(
      children: [
        Text(error, textAlign: TextAlign.center),
        TextButton(onPressed: _loadMore, child: const Text('Try again')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _arrive, child: _content(context));

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.lg,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Search for Surplus Food',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Find meals by item, vendor or category',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _searchBox(),
                    // Opens and closes smoothly as filters come and go.
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      alignment: Alignment.topCenter,
                      child: ActiveFilterChips(
                        filters: _filters,
                        hasKeyword: _query.isNotEmpty,
                        onChanged: _applyFilters,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showingResults)
              ..._resultSlivers(context)
            else
              SliverFadeTransition(
                opacity: _startFade,
                sliver: SliverMainAxisGroup(slivers: _startSlivers(context)),
              ),
          ],
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});

  static const double size = 84;

  final String category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = iconScale(context);
    return SizedBox(
      width: size * scale,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('category-$category'),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 44 * scale,
                height: 44 * scale,
                decoration: const BoxDecoration(
                  color: AppColors.primaryPale,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  categoryIcon(category),
                  size: 24 * scale,
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                category,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Shrinks along [axis] and fades away when [leaving], then calls [onGone].
// Still when the phone asks for reduced motion.
class _Shrink extends StatefulWidget {
  const _Shrink({
    super.key,
    required this.child,
    required this.leaving,
    required this.onGone,
    this.axis = Axis.vertical,
  });

  static const Duration duration = Duration(milliseconds: 260);

  final Widget child;
  final bool leaving;
  final VoidCallback onGone;
  final Axis axis;

  @override
  State<_Shrink> createState() => _ShrinkState();
}

class _ShrinkState extends State<_Shrink> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _Shrink.duration,
    value: 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _Shrink.duration;
  }

  @override
  void didUpdateWidget(_Shrink old) {
    super.didUpdateWidget(old);
    if (widget.leaving && !old.leaving) {
      _controller.reverse().whenComplete(() {
        if (mounted && widget.leaving) widget.onGone();
      });
    } else if (!widget.leaving && old.leaving) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: widget.leaving,
      child: SizeTransition(
        sizeFactor: _curve,
        axis: widget.axis,
        alignment: AlignmentDirectional.topStart,
        child: FadeTransition(opacity: _curve, child: widget.child),
      ),
    );
  }
}

class _RecentPill extends StatelessWidget {
  const _RecentPill({
    super.key,
    required this.term,
    required this.onTap,
    required this.onRemove,
  });

  final String term;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: AppColors.primaryPale,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.sm),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.history,
                size: 16 * iconScale(context),
                color: colors.primary,
              ),
              const SizedBox(width: AppSpacing.xs),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: Text(
                  term,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                iconSize: 16 * iconScale(context),
                onPressed: onRemove,
                icon: Icon(Icons.close, color: colors.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 56 * iconScale(context),
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 22 * iconScale(context), color: color),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
