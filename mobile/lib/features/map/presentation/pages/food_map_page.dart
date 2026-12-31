import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../listings/data/listing_repository.dart';
import '../../../listings/domain/search_filters.dart';
import '../../../listings/domain/smart_search.dart';
import '../../../listings/presentation/widgets/active_filter_chips.dart';
import '../../../listings/presentation/widgets/filter_sheet.dart';
import '../../../listings/presentation/widgets/size_fade.dart';
import '../../../listings/presentation/widgets/understood_note.dart';
import '../../../seller_profile/domain/geo_point.dart';
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../../domain/distance.dart';
import '../../domain/map_stall.dart';
import '../providers/user_location_provider.dart';
import '../widgets/location_note.dart';
import '../widgets/stall_marker.dart';

// fitNow is the first view, set without animating.
enum MapMove { fitNow, fitAll, showMe, zoomIn, zoomOut }

// What the map draws; kept apart from Google's widget so tests can stand in.
class StallMapView {
  const StallMapView({
    required this.stalls,
    required this.here,
    required this.onStallTap,
    required this.moves,
    this.padding = EdgeInsets.zero,
    this.onReady,
  });

  final List<MapStall> stalls;
  final GeoPoint? here;
  final ValueChanged<MapStall> onStallTap;
  // Each new value moves the camera once.
  final ValueListenable<(MapMove, int)?> moves;
  // Covered by the search card on top and the phone's bar at the bottom.
  final EdgeInsets padding;
  // Called once the first view has been drawn.
  final VoidCallback? onReady;
}

typedef StallMapBuilder = Widget Function(
  BuildContext context,
  StallMapView view,
);

Widget googleStallMap(BuildContext context, StallMapView view) =>
    GoogleStallMap(view: view);

// What the map shows for Search's text, filters and understood sentence.
// Null [keyword] means the sentence still has to be read.
({String typed, String? keyword, SearchFilters shown, SearchPlace? place})
_mapViewOf(
  String query,
  SearchFilters filters,
  SearchUnderstanding? understanding,
) {
  final typed = query.trim().replaceAll(RegExp(r'\s+'), ' ');
  final place = understanding?.place;
  final nearPlace = place != null && filters.sort == SearchSort.nearest;
  return (
    typed: typed,
    keyword: understanding == null && isSentence(typed)
        ? null
        : understanding?.keyword ?? shortenedKeyword(typed),
    shown: nearPlace ? filters : filters.copyWith(sort: null),
    place: nearPlace ? place : null,
  );
}

// Starts loading the stalls the map would show for this search, so it opens
// with them.
void preloadFoodMap(
  BuildContext context, {
  String query = '',
  SearchFilters filters = SearchFilters.none,
  SearchUnderstanding? understanding,
}) {
  final view = _mapViewOf(query, filters, understanding);
  final keyword = view.keyword;
  if (keyword == null) return;
  context.read<ListingRepository>().preloadMap(
    query: keyword,
    filters: view.shown,
    near: view.place?.point,
    within: view.place?.within,
  );
}

// Opened from Search with its text and filters, and what a searched sentence
// was understood as. Location is asked here, over Search, so the map slides in
// afterwards; the stalls start loading at the same time. A sentence Search
// hasn't read yet is read when the map opens. Each search changed on the map
// goes to [onSearchChanged], so Search shows the same when it is back.
Future<void> openFoodMap(
  BuildContext context, {
  String query = '',
  SearchFilters filters = SearchFilters.none,
  SearchUnderstanding? understanding,
  ValueChanged<MapSearch>? onSearchChanged,
}) async {
  final view = _mapViewOf(query, filters, understanding);
  final keyword = view.keyword;
  final firstLoad = keyword == null
      ? null
      : (context.read<ListingRepository>().fetchMap(
          query: keyword,
          filters: view.shown,
          near: view.place?.point,
          within: view.place?.within,
        )..ignore());
  // Asks only while the customer uses location; switched off in the app,
  // opening the map doesn't switch it back on.
  final location = context.read<UserLocationProvider?>();
  if (location != null && location.enabled) await location.askPermission();
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => FoodMapPage(
        query: view.typed,
        filters: view.shown,
        firstLoad: firstLoad,
        understanding: understanding,
        onSearchChanged: onSearchChanged,
      ),
    ),
  );
}

class FoodMapPage extends StatefulWidget {
  const FoodMapPage({
    super.key,
    this.query = '',
    this.filters = SearchFilters.none,
    this.mapBuilder = googleStallMap,
    this.firstLoad,
    this.understanding,
    this.onSearchChanged,
  });

  // The veil lifts by itself after this, even if the map hasn't said so.
  static const Duration revealAfter = Duration(seconds: 2);
  static const Duration revealFade = Duration(milliseconds: 300);

  static const String title = 'Nearby Food';
  static const int maxKeywordLength = 100;
  static const String emptyMessage = 'No food on sale right now.';
  static const String noMatchMessage = 'No stalls match your search.';
  // The search card grows with what it holds, so a location note and its
  // button always show; past this share of the map it scrolls inside.
  static const double maxCardShare = 0.9;
  static const String hint = 'Search by food or stall';
  static const String shortHint = 'Food or stall';

  final String query;
  final SearchFilters filters;
  final StallMapBuilder mapBuilder;
  // Stalls already loading when the map icon was tapped.
  final Future<List<MapStall>>? firstLoad;
  // What [query] was understood as, when it is a sentence Search has read.
  final SearchUnderstanding? understanding;
  final ValueChanged<MapSearch>? onSearchChanged;

  @override
  State<FoodMapPage> createState() => _FoodMapPageState();
}

class _FoodMapPageState extends State<FoodMapPage> with AutoRefresh {
  final ValueNotifier<(MapMove, int)?> _moves = ValueNotifier(null);
  final GlobalKey _cardKey = GlobalKey();
  late SearchFilters _filters = widget.filters;
  late String _query = widget.understanding?.keyword ?? widget.query;
  late final TextEditingController _keyword = TextEditingController(
    text: widget.query,
  );
  List<MapStall>? _stalls;
  String? _error;
  bool _serverDown = false;
  double _cardHeight = 0;
  int _requestId = 0;
  int _moveId = 0;
  bool _fitted = false;
  bool _firstFitDone = false;
  bool _locationDone = false;
  bool _revealed = false;
  bool _veilGone = false;
  Timer? _revealTimer;
  late Future<List<MapStall>>? _firstLoad = widget.firstLoad;
  // What the last searched sentence asked for, the sentence itself and the
  // filters before it.
  late SearchUnderstanding? _understood = widget.understanding;
  late String? _sentence = widget.understanding == null ? null : widget.query;
  SearchFilters _filtersBefore = SearchFilters.none;
  bool _reading = false;
  Timer? _readingTimer;

  SearchPlace? get _nearPlace =>
      _filters.sort == SearchSort.nearest ? _understood?.place : null;

  bool get _searching => _query.isNotEmpty || _filters.hasFilters;

  @override
  void initState() {
    super.initState();
    _keyword.addListener(_onKeywordChanged);
    _revealTimer = Timer(FoodMapPage.revealAfter, _reveal);
    if (widget.understanding == null && isSentence(widget.query)) {
      _query = '';
      _readSentence(widget.query);
    } else {
      _query = shortenedKeyword(_query);
      _load();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  void _onKeywordChanged() {
    if (_keyword.text.trim().isEmpty && _query.isNotEmpty) _search('');
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    _readingTimer?.cancel();
    _moves.dispose();
    _keyword.dispose();
    super.dispose();
  }

  @override
  Future<void> autoRefresh() async {
    context.read<UserLocationProvider?>()?.refreshIfAllowed();
    await _load(silent: true);
  }

  void _reveal() {
    _revealTimer?.cancel();
    if (mounted && !_revealed) setState(() => _revealed = true);
  }

  // Location was already asked when the map icon was tapped.
  Future<void> _locate() async {
    final location = context.read<UserLocationProvider?>();
    if (location != null) await location.locate();
    if (!mounted) return;
    setState(() => _locationDone = true);
    _fitOnce();
  }

  void _fitOnce() {
    if (_fitted || !_locationDone || _stalls == null) return;
    _fitted = true;
    _move(_firstFitDone ? MapMove.fitAll : MapMove.fitNow);
    _firstFitDone = true;
  }

  void _move(MapMove move) => _moves.value = (move, ++_moveId);

  Future<void> _load({bool silent = false}) async {
    final request = ++_requestId;
    if (!silent) setState(() => _error = null);
    try {
      final repository = context.read<ListingRepository>();
      final early = _firstLoad;
      _firstLoad = null;
      final stalls =
          await (early ??
              repository.fetchMap(
                query: _query,
                filters: _filters,
                near: _nearPlace?.point,
                within: _nearPlace?.within,
              ));
      if (!mounted || request != _requestId) return;
      setState(() {
        _stalls = stalls;
        _error = null;
      });
      _fitOnce();
      // Stall details load in the background so a pin opens its pane filled.
      for (final stall in stalls) {
        repository.prefetchVendorInfo(stall.listing.id, all: true);
      }
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      if (_stalls == null || !silent) {
        setState(() {
          _error = e.message;
          _serverDown = e.statusCode == null || e.statusCode! >= 500;
        });
      }
      _reveal();
    }
  }

  void _retry() {
    setState(() => _stalls = null);
    _load();
  }

  void _changeFilters(SearchFilters next) {
    final understood = _understood;
    if (understood?.place != null && next.sort != SearchSort.nearest) {
      _understood = understood!.withoutPlace();
    }
    setState(() {
      _filters = next;
      _fitted = false;
    });
    _load();
    _report();
  }

  void _report() => widget.onSearchChanged?.call(
    MapSearch(
      text: _keyword.text.trim(),
      filters: _filters,
      understanding: _understood,
    ),
  );

  // A search here only changes the map, not the Search tab.
  // The keyboard only comes back when the search box is tapped again, so a
  // sheet closing doesn't hand focus back to the box.
  void _hideKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  void _search(String text) {
    _hideKeyboard();
    final typed = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (_sentence != null && typed == _sentence) return;
    final dropped = _dropUnderstanding();
    if (isSentence(typed)) {
      _readSentence(typed);
      return;
    }
    final query = shortenedKeyword(typed);
    if (query == _query && !dropped) return;
    setState(() {
      _query = query;
      _stopReading();
      _fitted = false;
    });
    _load();
    _report();
  }

  // The sentence's filters go with it, and the earlier ones come back.
  bool _dropUnderstanding() {
    if (_understood == null) return false;
    setState(() {
      _filters = _filtersBefore;
      _understood = null;
      _sentence = null;
      _filtersBefore = SearchFilters.none;
    });
    return true;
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

  Future<void> _readSentence(String sentence) async {
    final request = ++_requestId;
    setState(() => _error = null);
    _startReading();
    try {
      final understood = await context
          .read<ListingRepository>()
          .understandSearch(
            sentence,
            here: context.read<UserLocationProvider?>()?.position,
          );
      if (!mounted || request != _requestId) return;
      setState(() {
        _stopReading();
        _filtersBefore = _filters;
        _understood = understood;
        _sentence = sentence;
        _filters = understood.place != null
            ? understood.filters
            : understood.filters.copyWith(sort: null);
        _query = shortenedKeyword(understood.keyword);
        _fitted = false;
      });
      _load();
      _report();
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _stopReading();
        _error = e.message;
        _serverDown = e.statusCode == null || e.statusCode! >= 500;
      });
    } catch (_) {
      // An answer that can't be read still searches the words typed.
      if (!mounted || request != _requestId) return;
      setState(() {
        _stopReading();
        _query = shortenedKeyword(sentence);
        _fitted = false;
      });
      _load();
    }
  }

  void _removeKeyword() {
    _understood = _understood?.withoutKeyword();
    _query = '';
  }

  void _clearSearch() {
    final dropped = _dropUnderstanding();
    _keyword.clear();
    if (!dropped) return _search('');
    _hideKeyboard();
    setState(() {
      _query = '';
      _stopReading();
      _fitted = false;
    });
    _load();
    _report();
  }

  Future<void> _openFilters() async {
    FocusScope.of(context).unfocus();
    final next = await showFilterSheet(
      context,
      current: _filters,
      hasKeyword: _query.isNotEmpty,
      showSort: false,
    );
    if (next == null || !mounted) return;
    _changeFilters(next);
  }

  void _openStall(MapStall stall) {
    _hideKeyboard();
    _showStall(stall);
  }

  void _showStall(MapStall stall) => showVendorPane(
    context,
    listing: stall.listing,
    allItems: true,
    first: _searching ? stall.matches : const [],
  );

  // Keeps the map's camera clear of the search card.
  void _measureCard() {
    final height = _cardKey.currentContext?.size?.height;
    if (height != null && height != _cardHeight && mounted) {
      setState(() => _cardHeight = height);
    }
  }

  String get _heading {
    if (_query.isNotEmpty) return 'Results for "$_query"';
    if (_filters.hasFilters) return 'Best Matches';
    return 'Food Near You';
  }

  @override
  Widget build(BuildContext context) {
    final here = context.watch<UserLocationProvider?>()?.position;
    final stalls = _stalls;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    // The keyboard leaves no room for the map buttons under the search card.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureCard());

    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(FoodMapPage.title),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            Positioned.fill(
              child: widget.mapBuilder(
                context,
                StallMapView(
                  stalls: stalls ?? const [],
                  here: here,
                  onStallTap: _openStall,
                  moves: _moves,
                  onReady: _reveal,
                  padding: EdgeInsets.only(
                    top: _cardHeight + AppSpacing.sm,
                    bottom: bottomInset,
                  ),
                ),
              ),
            ),
            // Covers the map until its first view is drawn, then fades out
            // and is removed.
            if (!_veilGone)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: _revealed,
                  child: AnimatedOpacity(
                    key: const ValueKey('map-veil'),
                    opacity: _revealed ? 0 : 1,
                    duration: FoodMapPage.revealFade,
                    curve: Curves.easeOut,
                    onEnd: () {
                      if (_revealed && mounted) {
                        setState(() => _veilGone = true);
                      }
                    },
                    child: ColoredBox(
                      color: Theme.of(context).colorScheme.surface,
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                  ),
                ),
              ),
            if (_revealed && stalls == null && _error == null)
              const Center(child: CircularProgressIndicator()),
            Positioned(
              top: AppSpacing.sm,
              left: AppSpacing.md,
              right: AppSpacing.md,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    key: _cardKey,
                    constraints: BoxConstraints(
                      maxHeight:
                          constraints.maxHeight * FoodMapPage.maxCardShare,
                    ),
                    child: _SearchCard(
                      heading: _heading,
                      keyword: _keyword,
                      filters: _filters,
                      hasKeyword: _query.isNotEmpty,
                      onSearch: _search,
                      onClear: _clearSearch,
                      onFilters: _openFilters,
                      onChanged: _changeFilters,
                      understood: _understood,
                      showNote: stalls != null && stalls.isNotEmpty,
                      locationChecked: _locationDone,
                      reading: _reading,
                      onKeywordRemoved: _removeKeyword,
                    ),
                  ),
                  if (_error != null)
                    MapBanner(
                      icon: _serverDown
                          ? Icons.power_off_outlined
                          : Icons.error_outline,
                      text: _error!,
                      action: 'Try Again',
                      onAction: _retry,
                    )
                  else if (stalls != null && stalls.isEmpty)
                    MapBanner(
                      icon: Icons.info_outline,
                      text: _searching
                          ? FoodMapPage.noMatchMessage
                          : FoodMapPage.emptyMessage,
                    ),
                ],
              ),
            ),
            // Google's own zoom buttons can't be moved, so these replace them,
            // stacked above My Location and clear of the Google logo.
            if (!typing)
              Positioned(
                right: AppSpacing.md,
                bottom: AppSpacing.xl + bottomInset,
                child: Column(
                  key: const ValueKey('map-buttons'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FloatingActionButton.small(
                      key: const ValueKey('zoom-in'),
                      heroTag: null,
                      tooltip: 'Zoom In',
                      onPressed: () => _move(MapMove.zoomIn),
                      child: Icon(Icons.add, size: LargeText.icon(context, 24)),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    FloatingActionButton.small(
                      key: const ValueKey('zoom-out'),
                      heroTag: null,
                      tooltip: 'Zoom Out',
                      onPressed: () => _move(MapMove.zoomOut),
                      child: Icon(
                        Icons.remove,
                        size: LargeText.icon(context, 24),
                      ),
                    ),
                    if (here != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      FloatingActionButton.small(
                        key: const ValueKey('my-location'),
                        heroTag: null,
                        tooltip: 'My Location',
                        onPressed: () => _move(MapMove.showMe),
                        child: Icon(
                          Icons.my_location,
                          size: LargeText.icon(context, 24),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// The floating card at the top of the map: what is shown, the filter button,
// active filters and the location note.
class _SearchCard extends StatelessWidget {
  const _SearchCard({
    required this.heading,
    required this.keyword,
    required this.filters,
    required this.hasKeyword,
    required this.onSearch,
    required this.onClear,
    required this.onFilters,
    required this.onChanged,
    this.understood,
    this.showNote = true,
    this.locationChecked = false,
    this.reading = false,
    this.onKeywordRemoved,
  });

  final String heading;
  final TextEditingController keyword;
  final SearchFilters filters;
  final bool hasKeyword;
  final ValueChanged<String> onSearch;
  final VoidCallback onClear;
  final VoidCallback onFilters;
  final ValueChanged<SearchFilters> onChanged;
  final SearchUnderstanding? understood;
  // Nothing found says so on its own, so the note stays out of the way.
  final bool showNote;
  // Location has been checked once, so an unasked state can offer Allow.
  final bool locationChecked;
  final bool reading;
  final VoidCallback? onKeywordRemoved;

  // The short hint when the full one would be cut, as on Search.
  static String _hintFor(
    BuildContext context,
    double width, {
    required bool clearShown,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: FoodMapPage.hint,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final full = painter.width;
    painter.dispose();
    final icon = math.max(48.0, LargeText.icon(context, 20) + AppSpacing.lg);
    final room =
        width - icon * (clearShown ? 2 : 1) - AppSpacing.md * 2 - AppSpacing.sm;
    return full <= room ? FoodMapPage.hint : FoodMapPage.shortHint;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = filters.copyWith(sort: null).activeCount;
    final read = understood;
    final sentenceKeyword = read?.keyword ?? '';
    return DecoratedBox(
      key: const ValueKey('map-card'),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        boxShadow: AppShadows.card,
      ),
      // The location note stays under the scrolling part, so its button is
      // always in view.
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ScrollEdgeFade(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.xs,
                    AppSpacing.xs,
                    0,
                  ),
                  // Each line under the search box opens and closes its own height,
                  // and the card follows.
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.near_me_outlined,
                            size: LargeText.icon(context, 20),
                            color: AppColors.primary,
                          ),
                          SizedBox(
                            width: LargeText.gap(context, AppSpacing.sm),
                          ),
                          Expanded(
                            child: Text(
                              heading,
                              key: const ValueKey('map-heading'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('map-filter-button'),
                            tooltip: 'Filters',
                            onPressed: onFilters,
                            icon: FilterCountIcon(
                              count: count,
                              size: LargeText.icon(context, 24),
                            ),
                          ),
                          // Room for the count on the grown icon.
                          if (LargeText.isLarge(context))
                            const SizedBox(width: AppSpacing.sm),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: keyword,
                          builder: (context, value, _) => LayoutBuilder(
                            builder: (context, box) => TextField(
                              key: const ValueKey('map-search-box'),
                              controller: keyword,
                              textInputAction: TextInputAction.search,
                              inputFormatters: [
                                LengthLimitingTextInputFormatter(
                                  FoodMapPage.maxKeywordLength,
                                ),
                              ],
                              onSubmitted: onSearch,
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: _hintFor(
                                  context,
                                  box.maxWidth,
                                  clearShown: value.text.isNotEmpty,
                                ),
                                hintMaxLines: 1,
                                prefixIcon: Icon(
                                  Icons.search,
                                  size: LargeText.icon(context, 20),
                                ),
                                suffixIcon: value.text.isEmpty
                                    ? null
                                    : IconButton(
                                        key: const ValueKey('map-search-clear'),
                                        tooltip: 'Clear',
                                        icon: Icon(
                                          Icons.close,
                                          size: LargeText.icon(context, 20),
                                        ),
                                        onPressed: onClear,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizeFadeSwitcher(
                        child: reading
                            ? const Padding(
                                key: ValueKey('map-reading'),
                                padding: EdgeInsets.only(right: AppSpacing.sm),
                                child: AiReading(),
                              )
                            : read != null &&
                                  showNote &&
                                  UnderstoodNote.hasContent(
                                    read,
                                    showLocation: false,
                                  )
                            ? Padding(
                                key: ValueKey(UnderstoodNote.keyFor(read)),
                                padding: const EdgeInsets.only(
                                  right: AppSpacing.sm,
                                ),
                                child: UnderstoodNote(
                                  understanding: read,
                                  showLocation: false,
                                ),
                              )
                            : const SizedBox(
                                key: ValueKey('map-no-note'),
                                width: double.infinity,
                              ),
                      ),
                      SizeFadeSwitcher(
                        child:
                            filters.hasFilters ||
                                filters.sort != null ||
                                sentenceKeyword.isNotEmpty
                            ? Padding(
                                key: const ValueKey('map-chips'),
                                padding: const EdgeInsets.only(
                                  right: AppSpacing.sm,
                                ),
                                child: ActiveFilterChips(
                                  filters: filters,
                                  hasKeyword: hasKeyword,
                                  onChanged: onChanged,
                                  keyword: sentenceKeyword,
                                  onKeywordRemoved: onKeywordRemoved,
                                  nearLabel: read?.place == null
                                      ? null
                                      : 'Near ${read!.place!.name}',
                                ),
                              )
                            : const SizedBox(
                                key: ValueKey('map-no-chips'),
                                width: double.infinity,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            LocationNote(
              askWhenUnknown: locationChecked,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm + AppSpacing.xs,
                AppSpacing.xs,
                0,
              ),
            ),
            if (!LocationNote.showsAction(
              context.watch<UserLocationProvider?>(),
              askWhenUnknown: locationChecked,
            ))
              const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
  }
}

// The look of the "Waking up the server" banner, for the map's own
// errors and empty results.
class MapBanner extends StatelessWidget {
  const MapBanner({
    super.key,
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      key: const ValueKey('map-banner'),
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.primaryPale,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.primarySoft),
            boxShadow: AppShadows.card,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + AppSpacing.xs,
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: LargeText.icon(context, 20),
                  color: AppColors.primary,
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                Expanded(
                  child: Text(
                    text,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (action != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: onAction,
                    child: Text(action!, textAlign: TextAlign.center),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// The distance to a stall, or null without the customer's location.
String? stallDistance(MapStall stall, GeoPoint? here) =>
    distanceBetween(here, stall.location);

class GoogleStallMap extends StatefulWidget {
  const GoogleStallMap({super.key, required this.view});

  // Further than this from every stall, the customer is left out of the
  // opening view so the map doesn't zoom out to the whole country.
  static const double nearbyMetres = 20000;
  // From this zoom in, pins show the stall name under them.
  static const double namesZoom = 17;

  final StallMapView view;

  @override
  State<GoogleStallMap> createState() => _GoogleStallMapState();
}

class _GoogleStallMapState extends State<GoogleStallMap> {
  static const double _startZoom = 16;
  static const double _closeZoom = 17;
  static const double _fitPadding = 64;

  GoogleMapController? _controller;
  StallMarkerIcons? _icons;
  Map<String, StallIcon> _drawn = {};
  bool _showNames = false;
  bool _waitingReady = false;
  (MapMove, int)? _pending;
  double _scale = 1;
  double _pixelRatio = 1;

  LatLng _latLng(GeoPoint point) => LatLng(point.lat, point.lng);

  @override
  void initState() {
    super.initState();
    widget.view.moves.addListener(_onMove);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = Theme.of(context).colorScheme;
    final scale = LargeText.iconScale(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (_icons == null || scale != _scale || pixelRatio != _pixelRatio) {
      _icons = StallMarkerIcons(
        fill: colors.primary,
        onFill: colors.onPrimary,
        labelText: colors.onSurface,
        labelFill: colors.surface,
      );
      _scale = scale;
      _pixelRatio = pixelRatio;
      _drawn = {};
      _drawIcons();
    }
  }

  @override
  void didUpdateWidget(GoogleStallMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view.moves != widget.view.moves) {
      oldWidget.view.moves.removeListener(_onMove);
      widget.view.moves.addListener(_onMove);
    }
    _drawIcons();
  }

  @override
  void dispose() {
    widget.view.moves.removeListener(_onMove);
    _controller?.dispose();
    super.dispose();
  }

  // One drawing per count, or per count and label when names show.
  String _iconKey(MapStall stall) => _showNames
      ? '${stall.count}|${stall.stallName}|'
            '${stallDistance(stall, widget.view.here) ?? ''}'
      : '${stall.count}';

  Future<void> _drawIcons() async {
    final icons = _icons!;
    final missing = [
      for (final stall in widget.view.stalls)
        if (!_drawn.containsKey(_iconKey(stall))) stall,
    ];
    for (final stall in missing) {
      final key = _iconKey(stall);
      final icon = await icons.icon(
        stall.count,
        name: _showNames ? stall.stallName : null,
        distance: _showNames ? stallDistance(stall, widget.view.here) : null,
        scale: _scale,
        pixelRatio: _pixelRatio,
      );
      if (!mounted || icons != _icons) return;
      setState(() => _drawn = {..._drawn, key: icon});
    }
  }

  String _pinId(MapStall stall) =>
      '${stall.stallName}-${stall.location.lat}-${stall.location.lng}';

  void _onCameraMove(CameraPosition position) {
    final showNames = position.zoom >= GoogleStallMap.namesZoom;
    if (showNames == _showNames) return;
    setState(() => _showNames = showNames);
    _drawIcons();
  }

  void _onMove() {
    final move = widget.view.moves.value;
    if (move == null) return;
    if (_controller == null) {
      _pending = move;
      return;
    }
    _apply(move.$1);
  }

  List<GeoPoint> _fitPoints() {
    final stalls = [for (final stall in widget.view.stalls) stall.location];
    final here = widget.view.here;
    final nearby =
        here != null &&
        stalls.any(
          (point) => metresBetween(here, point) <= GoogleStallMap.nearbyMetres,
        );
    return [...stalls, if (here != null && (nearby || stalls.isEmpty)) here];
  }

  Future<void> _apply(MapMove move) async {
    final controller = _controller;
    if (controller == null) return;
    final here = widget.view.here;
    if (move == MapMove.zoomIn || move == MapMove.zoomOut) {
      await controller.animateCamera(
        move == MapMove.zoomIn ? CameraUpdate.zoomIn() : CameraUpdate.zoomOut(),
      );
      return;
    }
    if (move == MapMove.showMe && here != null) {
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(_latLng(here), _closeZoom),
      );
      return;
    }
    final now = move == MapMove.fitNow;
    final points = _fitPoints();
    if (points.isEmpty) {
      if (now) widget.view.onReady?.call();
      return;
    }
    final lats = points.map((point) => point.lat);
    final lngs = points.map((point) => point.lng);
    final update = points.length == 1
        ? CameraUpdate.newLatLngZoom(_latLng(points.first), _closeZoom)
        : CameraUpdate.newLatLngBounds(
            LatLngBounds(
              southwest: LatLng(lats.reduce(math.min), lngs.reduce(math.min)),
              northeast: LatLng(lats.reduce(math.max), lngs.reduce(math.max)),
            ),
            _fitPadding,
          );
    if (now) {
      _waitingReady = true;
      await controller.moveCamera(update);
    } else {
      await controller.animateCamera(update);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: _latLng(GeoPoint.utmSkudai),
        zoom: _startZoom,
      ),
      padding: widget.view.padding,
      onMapCreated: (controller) {
        _controller = controller;
        final pending = _pending;
        _pending = null;
        if (pending != null) _apply(pending.$1);
      },
      onCameraMove: _onCameraMove,
      onCameraIdle: () {
        if (!_waitingReady) return;
        _waitingReady = false;
        widget.view.onReady?.call();
      },
      markers: {
        for (final stall in widget.view.stalls)
          Marker(
            markerId: MarkerId(_pinId(stall)),
            position: _latLng(stall.location),
            icon:
                (_drawn[_iconKey(stall)] ?? _drawn['${stall.count}'])?.icon ??
                BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueGreen,
                ),
            anchor:
                (_drawn[_iconKey(stall)] ?? _drawn['${stall.count}'])?.anchor ??
                StallMarkerIcons.anchor,
            consumeTapEvents: true,
            onTap: () => widget.view.onStallTap(stall),
          ),
      },
      myLocationEnabled: widget.view.here != null,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
    );
  }
}
