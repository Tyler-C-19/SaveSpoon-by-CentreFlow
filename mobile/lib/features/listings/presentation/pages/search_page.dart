import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/chip_row.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/nav_bar_fade.dart';
import '../../../orders/presentation/widgets/list_change.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../../seller_profile/presentation/pages/stall_page.dart';
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../../../seller_profile/presentation/widgets/verified_badge.dart';
import '../../../map/presentation/widgets/distance_pill.dart';
import '../../../map/presentation/widgets/location_note.dart';
import '../../../map/presentation/pages/food_map_page.dart';
import '../../../map/presentation/providers/user_location_provider.dart';
import '../../../seller_profile/domain/geo_point.dart';
import '../../data/listing_repository.dart';
import '../../data/recent_searches.dart';
import '../../data/saved_filters.dart';
import '../../domain/listing.dart';
import '../../domain/search_filters.dart';
import '../../domain/smart_search.dart';
import '../providers/favourites_provider.dart';
import '../providers/listing_changes.dart';
import '../providers/search_shortcut.dart';
import '../widgets/active_filter_chips.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/quick_add_button.dart';
import '../widgets/listing_image.dart';
import '../widgets/category_picker.dart';
import '../widgets/search_result_row.dart';
import '../widgets/understood_note.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    this.store = const SecureRecentSearchStore(),
    this.filterStore = const SessionSearchFilterStore(),
  });

  static const Duration typingPause = Duration(milliseconds: 150);
  static const int maxLength = 100;
  static const Duration preloadMapAfter = Duration(milliseconds: 800);
  static const String hint = 'Search by food or stall';
  static const String shortHint = 'Food or stall';
  static const String aiFallbackNote =
      "SaveSpoon AI couldn't read your search right now, so these are plain "
      'search results.';
  // Tapping one searches for it, when there are no recent searches yet.
  static const List<String> examples = [
    'nasi lemak',
    'halal lunch under RM 5',
    'roti',
  ];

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
  List<NamedStall> _stalls = const [];
  // What the last searched sentence asked for, and the filters before it.
  SearchUnderstanding? _understood;
  SearchFilters _filtersBefore = SearchFilters.none;
  // The AI is reading a sentence.
  bool _reading = false;
  // The AI couldn't read the last sentence, so plain results show instead.
  bool _aiFallback = false;
  Timer? _readingTimer;
  Timer? _mapAhead;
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
    _readingTimer?.cancel();
    _mapAhead?.cancel();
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

  // The words actually searched for: a sentence's food or stall words, or
  // what was typed, cut to the longest keyword.
  String get _keyword => _understood?.keyword ?? shortenedKeyword(_query);

  // The sentence's filters go with it, and the earlier ones come back.
  void _dropUnderstanding({bool restore = true}) {
    if (_understood == null) return;
    final next = restore ? _filtersBefore : SearchFilters.none;
    _understood = null;
    _filtersBefore = SearchFilters.none;
    setState(() => _filters = next);
    widget.filterStore.write(_accountId, next).catchError((_) {});
  }

  // Any change starts again from the first page.
  void _applyFilters(SearchFilters next, {bool browse = false}) {
    final understood = _understood;
    if (understood != null) {
      if (next.sort != SearchSort.nearest && understood.nearLabel != null) {
        _understood = understood.withoutPlace();
      }
      if (_keyword.isEmpty && next.forKeyword(hasKeyword: false).isEmpty) {
        _dropUnderstanding(restore: false);
        _clear();
        return;
      }
    }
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
      hasKeyword: _keyword.isNotEmpty,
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
    _dropUnderstanding();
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
    isSentence(term) ? _smartSearch(term) : _search(term);
  }

  void _searchFor(String term, {bool remember = true}) {
    _typing?.cancel();
    _controller.text = term;
    _focus.unfocus();
    if (remember) _remember(term);
    _dropUnderstanding();
    isSentence(term) ? _smartSearch(term) : _search(term);
  }

  void _clear() {
    _typing?.cancel();
    _dropUnderstanding();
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
      _stalls = const [];
      _error = null;
      _loadMoreError = null;
      _stopReading();
      _aiFallback = false;
      _searching = false;
      _hasMore = false;
      _loadingMore = false;
    });
    _startFade.forward(from: 0);
  }

  // Nearest falls back to the default sort while the location is unknown.
  // For You sends the location too, when known, so distance counts.
  ({SearchFilters filters, GeoPoint? near, int? within}) get _sent {
    if (_filters.sort != SearchSort.nearest) {
      final recommended =
          _filters.sortFor(hasKeyword: _keyword.isNotEmpty) ==
          SearchSort.recommended;
      final near = recommended
          ? context.read<UserLocationProvider?>()?.position
          : null;
      return (filters: _filters, near: near, within: null);
    }
    final place = _understood?.place;
    if (place != null) {
      return (filters: _filters, near: place.point, within: place.within);
    }
    final near = context.read<UserLocationProvider?>()?.position;
    return near == null
        ? (filters: _filters.copyWith(sort: null), near: null, within: null)
        : (filters: _filters, near: near, within: null);
  }

  // Earlier results stay on screen while the next search loads.
  Future<void> _search(
    String term, {
    bool silent = false,
    bool aiFallback = false,
  }) async {
    final request = ++_requestId;
    if (!silent) {
      setState(() {
        _query = term;
        _aiFallback = aiFallback;
        _stopReading();
        _searching = true;
        _error = null;
        _loadMoreError = null;
      });
    }
    try {
      final sent = _sent;
      final found = await context.read<ListingRepository>().search(
        _keyword,
        filters: sent.filters,
        near: sent.near,
        within: sent.within,
      );
      if (!mounted || request != _requestId) return;
      setState(() => _show(found, fresh: !silent));
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      if (silent) return;
      setState(() => _showError(e.message));
    } catch (_) {
      if (!mounted || request != _requestId || silent) return;
      setState(() => _showError(ServerMessages.unreadable));
    }
  }

  void _show(SearchResults found, {required bool fresh}) {
    if (fresh) {
      _resultSet++;
      _goneIds.clear();
      _newIds.clear();
      _messageLeaving = false;
      _preloadMap();
    }
    _stopReading();
    _results = fresh
        ? found.listings
        : _keepLeaving(_results ?? const [], found.listings);
    _otherStalls = fresh
        ? found.otherStalls
        : _keepLeaving(_otherStalls, found.otherStalls);
    _stalls = found.stalls;
    _hasMore = found.hasMore;
    _page = 1;
    _searching = false;
    _error = null;
    _loadMoreError = null;
    _loadingMore = false;
  }

  // Once the results settle, the map's stalls for them start loading, so the
  // map opens without waiting.
  void _preloadMap() {
    _mapAhead?.cancel();
    _mapAhead = Timer(SearchPage.preloadMapAfter, () {
      if (!mounted) return;
      preloadFoodMap(
        context,
        query: _controller.text,
        filters: _filters,
        understanding: _understood,
      );
    });
  }

  void _showError(String message) {
    _stopReading();
    _searching = false;
    _results = null;
    _otherStalls = const [];
    _stalls = const [];
    _error = message;
  }

  // The sparkle only shows when the AI takes long enough to notice.
  void _startReading() {
    _readingTimer?.cancel();
    _readingTimer = Timer(AiReading.showAfter, () {
      if (mounted) setState(() => _reading = true);
    });
  }

  void _stopReading() {
    _readingTimer?.cancel();
    _reading = false;
  }

  // Reads the sentence into filters on the server, then shows what they find.
  Future<void> _smartSearch(String term) async {
    final request = ++_requestId;
    setState(() {
      _query = term;
      _browsing = false;
      _aiFallback = false;
      _searching = true;
      _error = null;
      _loadMoreError = null;
    });
    _startReading();
    try {
      final found = await context.read<ListingRepository>().smartSearch(
        term,
        here: context.read<UserLocationProvider?>()?.position,
      );
      if (!mounted || request != _requestId) return;
      final understood = found.understanding;
      if (_understood == null) _filtersBefore = _filters;
      widget.filterStore
          .write(_accountId, understood.filters)
          .catchError((_) {});
      if (_scroll.hasClients) _scroll.jumpTo(0);
      setState(() {
        _understood = understood;
        _filters = understood.filters;
        _show(found.results, fresh: true);
      });
    } on ApiException {
      // When the AI is down or busy, the words typed are still searched, with
      // a note saying so.
      if (!mounted || request != _requestId) return;
      _search(term, aiFallback: true);
    } catch (_) {
      // An answer that can't be read still searches the words typed.
      if (!mounted || request != _requestId) return;
      _search(term);
    }
  }

  Future<void> _refresh() async {
    if (!_showingResults) return;
    if (_results == null) return _search(_query);
    final request = _requestId;
    try {
      final sent = _sent;
      final found = await context.read<ListingRepository>().search(
        _keyword,
        filters: sent.filters,
        near: sent.near,
        within: sent.within,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _results = _keepLeaving(_results ?? const [], found.listings);
        _otherStalls = _keepLeaving(_otherStalls, found.otherStalls);
        _stalls = found.stalls;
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
        _keyword,
        page: _page + 1,
        filters: sent.filters,
        near: sent.near,
        within: sent.within,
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
    } catch (_) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loadMoreError = ServerMessages.unreadable;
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

  void _openStall(NamedStall stall) {
    _focus.unfocus();
    if (_query.isNotEmpty) _remember(_query);
    openStallPage(context, stall.listing);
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

  // The map and filter buttons sit inside the box while there is room for
  // the words, then beside it; when that would leave the box too narrow to
  // read, the box takes the full width and the buttons share the row below.
  Widget _searchBox() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final iconButton = LargeText.icon(context, 24) + AppSpacing.md;
        final button = iconButton < 48 ? 48.0 : iconButton;
        final buttons = button * 2;
        final hasSuffix =
            _controller.text.isNotEmpty || (_searching && _results != null);
        final ends = button * (hasSuffix ? 2 : 1);
        final full = _textWidth(SearchPage.hint);
        // Laid out as if the clear button always showed, so the field stays
        // put (and keeps the keyboard) as typing starts or the box empties.
        final typing = width - buttons - button * 2;
        final inside = LargeText.scaleOf(context) < 1.3 && typing >= 180;
        final beside = !inside && !LargeText.isLarge(context) && typing >= 180;
        // The field's own padding on both sides and a little slack, so the
        // full hint is only used when it shows whole.
        final room =
            width -
            ends -
            AppSpacing.md * 2 -
            AppSpacing.sm -
            (inside || beside ? buttons : 0);
        final hint = full <= room ? SearchPage.hint : SearchPage.shortHint;
        final field = TextField(
          key: const ValueKey('search-box'),
          controller: _controller,
          focusNode: _focus,
          // Text, not multiline, so Enter is the Search key.
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.search,
          inputFormatters: [
            FilteringTextInputFormatter.deny(
              RegExp(r'\s*\n\s*'),
              replacementString: ' ',
            ),
            LengthLimitingTextInputFormatter(SearchPage.maxLength),
          ],
          onChanged: _onChanged,
          onSubmitted: _onSubmitted,
          // A long search wraps onto more lines rather than showing its end.
          minLines: 1,
          maxLines: LargeText.isLarge(context) ? 2 : 3,
          decoration: InputDecoration(
            hintText: hint,
            hintMaxLines: 1,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: !hasSuffix && !inside
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_searching && _results != null)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          child: SizedBox.square(
                            key: ValueKey('search-progress'),
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      if (_controller.text.isNotEmpty)
                        IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close),
                          onPressed: _clear,
                        ),
                      if (inside) ...[_mapButton(), _filterButton()],
                    ],
                  ),
          ),
        );
        if (inside) return field;
        if (beside) {
          return Row(
            children: [
              Expanded(child: field),
              _mapButton(),
              _filterButton(),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field,
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, box) {
                final half = (box.maxWidth - AppSpacing.sm) / 2;
                final paired =
                    _WideButton.widthFor(context, 'Map') <= half &&
                    _WideButton.widthFor(
                          context,
                          _filtersLabel(_activeFilterCount),
                        ) <=
                        half;
                if (paired) {
                  return Row(
                    children: [
                      Expanded(child: _mapButton(wide: true)),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: _filterButton(wide: true)),
                    ],
                  );
                }
                return Column(
                  key: const ValueKey('search-buttons-stacked'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _mapButton(wide: true),
                    const SizedBox(height: AppSpacing.sm),
                    _filterButton(wide: true),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }

  double _textWidth(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: Theme.of(context).textTheme.bodyLarge),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  // Shows what was last searched on the map, loading it while the map is still
  // open. Search keeps its own sort, as the map has none, unless the map kept
  // a sentence's place.
  void _takeMapSearch(MapSearch back) {
    if (!mounted) return;
    _typing?.cancel();
    final understood = back.understanding;
    final keptSort = _understood?.place != null ? null : _filters.sort;
    if (understood == null) {
      _filtersBefore = SearchFilters.none;
    } else if (_understood == null) {
      _filtersBefore = _filters;
    }
    _understood = understood;
    _controller.text = back.text;
    final filters = back.filters.sort == null
        ? back.filters.copyWith(sort: keptSort)
        : back.filters;
    setState(() => _filters = filters);
    widget.filterStore.write(_accountId, filters).catchError((_) {});
    final text = _clean(back.text);
    if (understood == null ? text.isEmpty : _keyword.isEmpty) {
      if (filters.forKeyword(hasKeyword: false).isEmpty) {
        _understood = null;
        _controller.clear();
        _showStart();
        return;
      }
    }
    _browsing = text.isEmpty;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _search(text);
  }

  void _showMap() {
    _focus.unfocus();
    openFoodMap(
      context,
      query: _controller.text,
      filters: _filters,
      understanding: _understood,
      onSearchChanged: _takeMapSearch,
    );
  }

  // [wide]: a button filling its share of the row under the search box,
  // with its name when the name fits.
  Widget _mapButton({bool wide = false}) {
    const key = ValueKey('search-map-button');
    if (wide) {
      return _WideButton(
        buttonKey: key,
        tooltip: 'Map',
        label: 'Map',
        icon: const Icon(Icons.map_outlined),
        onPressed: _showMap,
      );
    }
    return IconButton(
      key: key,
      tooltip: 'Map',
      onPressed: _showMap,
      icon: const Icon(Icons.map_outlined),
    );
  }

  int get _activeFilterCount =>
      _filters.forKeyword(hasKeyword: _keyword.isNotEmpty).activeCount;

  // On the wide button the count is in the words, so no badge sits against
  // them.
  String _filtersLabel(int count) => count > 0 ? 'Filters ($count)' : 'Filters';

  Widget _filterButton({bool wide = false}) {
    const key = ValueKey('filter-button');
    final count = _activeFilterCount;
    final icon = FilterCountIcon(count: count);
    if (wide) {
      return _WideButton(
        buttonKey: key,
        tooltip: 'Filter and Sort',
        label: _filtersLabel(count),
        icon: const Icon(Icons.tune),
        onPressed: _openFilters,
      );
    }
    return IconButton(
      key: key,
      tooltip: 'Filter and Sort',
      onPressed: _openFilters,
      icon: icon,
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
          key: const ValueKey('category-row'),
          height: _CategoryTile.sizeOf(context),
          child: ChipRow(
            children: [
              for (final category in ListingOptions.categories)
                _CategoryTile(
                  category: category,
                  onTap: () => _browseCategory(category),
                ),
            ],
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
      SliverToBoxAdapter(
        child: _recent.isEmpty
            ? _examples(context)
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
                            child: const Text(
                              'Clear All',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      ChipRow(
                        key: const ValueKey('recent-row'),
                        padding: EdgeInsets.zero,
                        spacing: 0,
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
      if (_recent.isNotEmpty)
        SliverToBoxAdapter(child: SizedBox(height: _bottomSpace(context))),
    ];
  }

  // With no recent searches yet, a few searches to try fill the start screen.
  Widget _examples(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('search-examples'),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.lg + _bottomSpace(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.lightbulb_outline,
            color: theme.colorScheme.primary,
            text: 'Try Searching For',
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Type a food or stall name, or describe what you want and '
            'SaveSpoon AI will find it.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ChipRow(
            key: const ValueKey('search-example-row'),
            padding: EdgeInsets.zero,
            children: [
              for (final term in SearchPage.examples)
                ActionChip(
                  key: ValueKey('search-example-$term'),
                  avatar: Icon(Icons.search, color: theme.colorScheme.primary),
                  label: Text(term),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onPressed: () => _searchFor(term, remember: false),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // Room under the page for the floating tab bar.
  double _bottomSpace(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + NavBarFade.height;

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
    final bottom = _bottomSpace(context);
    if (_error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg + bottom,
            ),
            child: Center(
              child: LoadError(
                key: const ValueKey('search-error'),
                title: "Couldn't search right now",
                message: _error!,
                onRetry: () => _search(_query),
              ),
            ),
          ),
        ),
      ];
    }

    final loaded = _results;
    if (loaded == null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: bottom),
            child: const Center(child: CircularProgressIndicator()),
          ),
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
          : _understood == null && isSentence(_query)
          ? 'Press Search to let SaveSpoon AI read your sentence.'
          : filtered
          ? 'Try another word, or remove a filter.'
          : 'Try another word, or check the spelling.',
    );
    if (results.isEmpty) {
      if (_searching) return const [];
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: bottom),
            child: Center(
              child: FadeSlideIn(
                key: ValueKey('no-results-$_resultSet'),
                index: 0,
                child: message,
              ),
            ),
          ),
        ),
      ];
    }

    final others = _available(_otherStalls);
    final sort = _filters
        .forKeyword(hasKeyword: _keyword.isNotEmpty)
        .sortFor(hasKeyword: _keyword.isNotEmpty);
    final place = _understood?.place;
    final stalls = [
      for (final stall in _stalls)
        if (stall.listing.isAvailableAt(DateTime.now())) stall,
    ];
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
      if (stalls.isNotEmpty) ...[
        _heading(Icons.storefront_outlined, 'Stalls'),
        SliverToBoxAdapter(
          child: _StallsRow(stalls: stalls, onOpen: _openStall),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
      ],
      _heading(
        sort == SearchSort.bestMatch ? Icons.auto_awesome : Icons.sort,
        sort == SearchSort.nearest && place != null
            ? 'Nearest to ${place.name}'
            : sort.label,
      ),
      ..._rows(results),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: _loadMoreFooter(),
        ),
      ),
      if (others.isNotEmpty) ...[
        _heading(Icons.storefront, 'Other Stalls You Might Like'),
        ..._rows(others),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
      ],
      SliverToBoxAdapter(child: SizedBox(height: bottom)),
    ];
  }

  Widget _loadMoreFooter() {
    if (_loadingMore) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _loadMoreError;
    if (error == null) return const SizedBox.shrink();
    return LoadError(
      title: "Couldn't load more results",
      message: error,
      onRetry: _loadMore,
    );
  }

  Widget _chips() {
    final understood = _understood;
    final keyword = understood?.keyword ?? '';
    final shown = _filters.forKeyword(hasKeyword: _keyword.isNotEmpty);
    if (shown.activeCount == 0 && keyword.isEmpty) {
      return const SizedBox(key: ValueKey('no-chips'), width: double.infinity);
    }
    return ActiveFilterChips(
      key: const ValueKey('search-chips'),
      filters: _filters,
      hasKeyword: _keyword.isNotEmpty,
      onChanged: _applyFilters,
      keyword: keyword,
      onKeywordRemoved: () => _understood = _understood?.withoutKeyword(),
      nearLabel: understood?.nearLabel,
    );
  }

  // Nearest was picked but the location is off: one line with Turn On.
  Widget _nearestNote() {
    final wantsNearest =
        _showingResults &&
        _filters.sort == SearchSort.nearest &&
        _understood?.place == null;
    if (!wantsNearest) {
      return const SizedBox(
        key: ValueKey('no-nearest-note'),
        width: double.infinity,
      );
    }
    return const LocationNote.compact(
      key: ValueKey('nearest-location-note'),
      padding: EdgeInsets.only(top: AppSpacing.xs),
    );
  }

  Widget _understoodNote() {
    if (_reading) return const AiReading();
    if (_aiFallback && _error == null && _query.isNotEmpty) {
      return const _FallbackNote(key: ValueKey('ai-fallback-note'));
    }
    final understood = _understood;
    final found = _results;
    // Nothing found says so on its own, so the note stays out of the way.
    if (understood == null ||
        found == null ||
        _available(found).isEmpty ||
        !UnderstoodNote.hasContent(understood)) {
      return const SizedBox(key: ValueKey('no-note'), width: double.infinity);
    }
    return UnderstoodNote(
      key: ValueKey(UnderstoodNote.keyFor(understood)),
      understanding: understood,
    );
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _arrive, child: _content(context));

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      bottom: false,
      child: NavBarFade(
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
                      // At large text the subtitle folds away once results
                      // show, and on a short phone the heading goes too, so the
                      // results start higher up.
                      FoldSwitcher(
                        child:
                            _showingResults &&
                                LargeText.isLarge(context) &&
                                MediaQuery.sizeOf(context).height < 700
                            ? const SizedBox(
                                key: ValueKey('search-heading-hidden'),
                                width: double.infinity,
                              )
                            : Align(
                                key: const ValueKey('search-heading'),
                                alignment: AlignmentDirectional.topStart,
                                child: Text(
                                  'Search for Surplus Food',
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                      ),
                      FoldSwitcher(
                        child: _showingResults && LargeText.isLarge(context)
                            ? const SizedBox(
                                key: ValueKey('search-subtitle-hidden'),
                                width: double.infinity,
                              )
                            : Align(
                                key: const ValueKey('search-subtitle'),
                                alignment: AlignmentDirectional.topStart,
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    top: AppSpacing.xs,
                                  ),
                                  child: Text(
                                    'Find meals by item or stall, or say what you '
                                    'want',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _searchBox(),
                      FoldSwitcher(child: _understoodNote()),
                      FoldSwitcher(child: _chips()),
                      FoldSwitcher(child: _nearestNote()),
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
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});

  static const double size = 84;

  static double sizeOf(BuildContext context) =>
      size * LargeText.iconScale(context);

  final String category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = LargeText.iconScale(context);
    return SizedBox(
      width: sizeOf(context),
      height: sizeOf(context),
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
                child: Icon(categoryIcon(category), color: colors.primary),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                category,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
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
                size: LargeText.icon(context, 16),
                color: colors.primary,
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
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
                iconSize: LargeText.icon(context, 16),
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

  // Kept compact at large text so the whole message shows above the tab bar.
  @override
  Widget build(BuildContext context) {
    final large = LargeText.isLarge(context);
    return Padding(
      padding: EdgeInsets.all(large ? AppSpacing.sm : AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: large ? 40 : 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          SizedBox(height: large ? AppSpacing.sm : AppSpacing.md),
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
    final style = Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w700);
    final size = LargeText.icon(context, 22);
    final line = MediaQuery.textScalerOf(context)
        .scale((style?.fontSize ?? 22) * (style?.height ?? 1.27));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: line > size ? line : size,
          child: Icon(icon, size: size, color: color),
        ),
        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}

// Up to 3 stalls whose name matches the search, one under another across
// the full width, so their names and details have room.
class _StallsRow extends StatelessWidget {
  const _StallsRow({required this.stalls, required this.onOpen});

  final List<NamedStall> stalls;
  final ValueChanged<NamedStall> onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, stall) in stalls.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpacing.sm),
            _StallCard(stall: stall, onTap: () => onOpen(stall)),
          ],
        ],
      ),
    );
  }
}

class _StallCard extends StatelessWidget {
  const _StallCard({required this.stall, required this.onTap});

  static const double photoSize = 56;

  final NamedStall stall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // "160 m" never splits across two lines.
    final away = distanceAwayFrom(
      context,
      stall.listing.pickupLocation,
    )?.replaceFirst(' ', '\u00A0');
    final items = stall.itemsOnSale == 1
        ? '1 item on sale'
        : '${stall.itemsOnSale} items on sale';
    return Card(
      key: ValueKey('stall-card-${stall.listing.id}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: SizedBox.square(
                  dimension: LargeText.icon(context, photoSize),
                  child: ListingImage(
                    url: stall.photoUrl,
                    category: stall.listing.category,
                    iconSize: LargeText.icon(context, 24),
                  ),
                ),
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StallNameText(
                      stall.stallName,
                      verified: stall.verified,
                      maxLines: 2,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      away == null ? items : '$items · $away',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Said above plain results when SaveSpoon AI couldn't read a sentence.
class _FallbackNote extends StatelessWidget {
  const _FallbackNote({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: InfoBox.text(SearchPage.aiFallbackNote),
    );
  }
}

// A button filling its share of a row: its icon and name, or only the icon
// (with the name as a tooltip) when the name doesn't fit.
class _WideButton extends StatelessWidget {
  const _WideButton({
    required this.buttonKey,
    required this.tooltip,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final Key buttonKey;
  final String tooltip;
  final String label;
  final Widget icon;
  final VoidCallback onPressed;

  static double widthFor(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width =
        painter.width +
        LargeText.buttonIcon(context) +
        AppSpacing.sm * 3 +
        AppSpacing.md;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: OutlinedButton.icon(
        key: buttonKey,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        ),
        onPressed: onPressed,
        icon: LargeText.buttonLead(context, icon),
        label: Text(
          label,
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
