import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/loading_pulse.dart';
import '../../../../core/widgets/nav_bar_fade.dart';
import '../widgets/size_fade.dart';
import '../../../map/presentation/providers/user_location_provider.dart';
import '../../../orders/data/order_repository.dart';
import '../../../sales/domain/sales_summary.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../../profile/data/profile_repository.dart';
import '../widgets/for_you_info_sheet.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import '../providers/listing_changes.dart';
import '../widgets/listing_image.dart';
import '../widgets/listing_card.dart';
import '../widgets/running_out_strip.dart';
import '../../../seller_profile/data/map_warmup.dart';
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../widgets/favourites_strip.dart';
import '../widgets/quick_add_button.dart';
import '../../domain/search_filters.dart';
import '../providers/search_shortcut.dart';

class CustomerHomePage extends StatefulWidget {
  const CustomerHomePage({super.key, required this.name});

  static const Key gridKey = ValueKey('home-grid');

  final String name;

  @override
  State<CustomerHomePage> createState() => _CustomerHomePageState();
}

class _CustomerHomePageState extends State<CustomerHomePage>
    with AutoRefresh, SingleTickerProviderStateMixin {
  static const double _loadMoreDistance = 400;

  // Two cards a row, or one with large text or on a narrow screen; every
  // card in the grid is as tall as the one with the most text.
  static SliverGridDelegate _gridLayout(
    BuildContext context,
    double width,
    List<Listing> listings,
  ) {
    final columns = ListingCard.columnsFor(context, width);
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisExtent: ListingCard.heightWithActions(
        context,
        width: ListingCard.cardWidthFor(width, columns),
        listings: listings,
      ),
      mainAxisSpacing: AppSpacing.sm,
      crossAxisSpacing: AppSpacing.sm,
    );
  }

  // How long Home waits for everything before showing what it has, with
  // placeholders for the rest.
  static const Duration _showAnyway = Duration(milliseconds: 800);

  // Late enough for Home to have settled.
  static const Duration _warmUpMapAfter = Duration(seconds: 2);

  final ScrollController _scroll = ScrollController();
  late final ListingChanges _changes;
  // The food fades in and Home rises once its first load and Your Favourites
  // are both back, like Search's start screen. The greeting shows at once.
  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final Animation<double> _appearCurve = CurvedAnimation(
    parent: _appear,
    curve: Curves.easeOutCubic,
  );
  bool _favouritesBack = false;

  List<Listing>? _listings;
  List<Listing> _runningOut = const [];
  List<Listing> _orderAgain = const [];
  Recommendations _recommended = Recommendations.none;
  String? _error;
  // A reload that failed while earlier food is still showing.
  String? _refreshError;
  String? _loadMoreError;
  Timer? _showTimer;
  Timer? _mapTimer;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _page = 1;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _changes = context.read<ListingChanges>();
    _changes.addListener(_load);
    _load();
    _showTimer = Timer(_showAnyway, () {
      if (mounted) _appear.forward();
    });
    _mapTimer = Timer(_warmUpMapAfter, _warmUpMap);
  }

  // Lets the map open faster from Search. It can hold up a frame or two, so
  // it waits while the page is scrolling.
  void _warmUpMap() {
    if (_scroll.hasClients && _scroll.position.isScrollingNotifier.value) {
      _mapTimer = Timer(_warmUpMapAfter, _warmUpMap);
    } else {
      warmUpMaps();
    }
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
    _showTimer?.cancel();
    _mapTimer?.cancel();
    _appear.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < _loadMoreDistance &&
        _loadMoreError == null) {
      _loadMore();
    }
  }

  Future<List<Listing>> _fetchRunningOut(ListingRepository repository) async {
    try {
      return await repository.fetchRunningOut();
    } on ApiException {
      return const [];
    }
  }

  // Edit Food Preferences opens the same page as Profile. Coming back to Home
  // loads For You again with the new choices.
  Future<void> _explainForYou() async {
    final canEdit = context.read<ProfileRepository?>() != null;
    final edit = await showForYouInfo(context, canEditPrefs: canEdit);
    if (edit && mounted) {
      await context.push<String>(AppRoutes.customerProfileFoodPrefs);
    }
  }

  // Home still works without these strips when they can't load.
  Future<Recommendations> _fetchRecommendations(
    ListingRepository repository,
  ) async {
    try {
      return await repository.fetchRecommendations(
        near: context.read<UserLocationProvider?>()?.position,
      );
    } on ApiException {
      return Recommendations.none;
    }
  }

  Future<List<Listing>> _fetchOrderAgain() async {
    try {
      return await context.read<OrderRepository>().fetchOrderAgain();
    } on ApiException {
      return const [];
    }
  }

  // A timed refresh never replaces a load still waiting for the server, so a
  // slow first load still ends in its food or its error.
  @override
  Future<void> autoRefresh() async {
    if (_page == 1 && !_loadingMore && !_loading) await _load(silent: true);
  }

  bool _loading = false;

  Future<void> _load({bool silent = false}) async {
    final request = ++_requestId;
    _loading = true;
    try {
      await _fetch(request);
    } finally {
      if (request == _requestId) _loading = false;
    }
  }

  Future<void> _fetch(int request) async {
    final repository = context.read<ListingRepository>();
    final runningOut = _fetchRunningOut(repository);
    final orderAgain = _fetchOrderAgain();
    final recommended = _fetchRecommendations(repository);
    try {
      final first = await repository.fetchAvailable();
      final strip = await runningOut;
      final again = await orderAgain;
      final picked = await recommended;
      if (!mounted || request != _requestId) return;
      setState(() {
        _listings = first.listings;
        _runningOut = strip;
        _orderAgain = again;
        _recommended = picked;
        _hasMore = first.hasMore;
        _page = 1;
        _error = null;
        _refreshError = null;
        _loadMoreError = null;
        _loadingMore = false;
      });
      unawaited(
        preloadCardPhotos(context, [
          ...picked.forYou,
          ...strip,
          ...picked.savedMostToday,
          ...again,
          ...first.listings,
        ]),
      );
    } on ApiException catch (e) {
      _failed(request, e.message);
    } catch (_) {
      _failed(request, ServerMessages.unreadable);
    }
  }

  // Without food on screen the page says why; with earlier food still
  // showing, a note above it says it couldn't be refreshed.
  void _failed(int request, String message) {
    if (!mounted || request != _requestId) return;
    setState(() {
      if (_listings == null) {
        _error = message;
      } else {
        _refreshError = message;
      }
    });
  }

  Future<void> _open(Listing listing) async {
    preloadListingPhoto(context, listing);
    final message = await context.push<String>(
      AppRoutes.foodDetailsFor(listing.id),
    );
    if (!mounted || message == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    await _load();
  }

  void _showVendor(Listing listing) =>
      showVendorPane(context, listing: listing, onOpenListing: _open);

  void _prefetchVendor(Listing listing) =>
      context.read<ListingRepository>().prefetchVendorInfo(listing.id);

  void _retry() {
    setState(() {
      _listings = null;
      _error = null;
      _refreshError = null;
    });
    _load();
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _loadingMore) return;
    final request = _requestId;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final next = await context.read<ListingRepository>().fetchAvailable(
        page: _page + 1,
      );
      if (!mounted || request != _requestId) return;
      final seen = {for (final item in _listings!) item.id};
      setState(() {
        _listings = [
          ..._listings!,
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

  // Room under the page for the floating tab bar.
  double _bottomSpace(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + AppSpacing.md;

  Widget _whatsNewHeading(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      0,
      AppSpacing.md,
      AppSpacing.sm,
    ),
    sliver: SliverToBoxAdapter(
      child: _SectionTitle(
        icon: Icons.new_releases,
        color: Theme.of(context).colorScheme.primary,
        text: "What's New",
      ),
    ),
  );

  Widget _grid(List<Listing> listings, {bool placeholders = false}) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          if (placeholders) {
            return SliverLoadingPulse(
              sliver: SliverGrid.builder(
                gridDelegate: _gridLayout(
                  context,
                  constraints.crossAxisExtent,
                  listings,
                ),
                itemCount: 4,
                itemBuilder: (context, index) => DecoratedBox(
                  key: const ValueKey('listing-placeholder'),
                  decoration: BoxDecoration(
                    color: AppColors.field,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                ),
              ),
            );
          }
          // Each row is only as tall as its own cards, so one long name
          // doesn't stretch every card.
          final width = constraints.crossAxisExtent;
          final columns = ListingCard.columnsFor(context, width);
          final cardWidth = ListingCard.cardWidthFor(width, columns);
          final rows = (listings.length / columns).ceil();
          return SliverList.builder(
            key: CustomerHomePage.gridKey,
            itemCount: rows,
            itemBuilder: (context, row) {
              final start = row * columns;
              final cards = listings.sublist(
                start,
                math.min(start + columns, listings.length),
              );
              return Padding(
                padding: EdgeInsets.only(
                  bottom: row == rows - 1 ? 0 : AppSpacing.sm,
                ),
                child: SizedBox(
                  height: ListingCard.heightWithActions(
                    context,
                    width: cardWidth,
                    listings: cards,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < columns; i++) ...[
                        if (i > 0) const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: i < cards.length
                              ? ListingCard(
                                  listing: cards[i],
                                  showBadges: true,
                                  onTap: () => _open(cards[i]),
                                  onShowVendor: () => _showVendor(cards[i]),
                                  onPressDown: () => _prefetchVendor(cards[i]),
                                  actions: ListingActions(listing: cards[i]),
                                  actionsWidth: ListingActions.widthOf(context),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  List<Widget> _feed(BuildContext context) {
    final bottom = _bottomSpace(context);

    if (_error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.sm + bottom,
            ),
            child: Center(
              child: LoadError(
                key: const ValueKey('home-error'),
                title: "Couldn't load food",
                message: _error!,
                onRetry: _retry,
              ),
            ),
          ),
        ),
      ];
    }

    final loaded = _listings;
    if (loaded == null) {
      return [
        _whatsNewHeading(context),
        _grid(const [], placeholders: true),
        SliverToBoxAdapter(child: SizedBox(height: bottom)),
      ];
    }

    final now = DateTime.now();
    final listings = [
      for (final item in loaded)
        if (item.isAvailableAt(now)) item,
    ];
    if (listings.isEmpty) {
      // Kept compact at large text so Check Again shows above the tab bar.
      final large = LargeText.isLarge(context);
      final gap = large ? AppSpacing.sm : AppSpacing.md;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              gap,
              AppSpacing.lg,
              gap + bottom,
            ),
            child: Column(
              key: const ValueKey('home-empty'),
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!large || !LargeText.isSmallScreen(context)) ...[
                  Icon(
                    Icons.fastfood_outlined,
                    size: large ? 40 : 56,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  SizedBox(height: gap),
                ],
                Text(
                  'No food available right now',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  'Check back later for surplus food.',
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: gap),
                FilledButton.tonal(
                  key: const ValueKey('home-empty-refresh'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(160, 48),
                  ),
                  onPressed: _retry,
                  child: const Text('Check Again', textAlign: TextAlign.center),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    // The keys keep the cards when a strip above comes or goes.
    return [
      KeyedSubtree(
        key: const ValueKey('home-feed-heading'),
        child: _whatsNewHeading(context),
      ),
      KeyedSubtree(
        key: const ValueKey('home-feed-grid'),
        child: _grid(listings),
      ),
      SliverToBoxAdapter(
        key: const ValueKey('home-feed-end'),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md + bottom,
          ),
          child: _loadMoreFooter(),
        ),
      ),
    ];
  }

  Widget _loadMoreFooter() {
    if (_loadingMore) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _loadMoreError;
    if (error == null) return const SizedBox.shrink();
    return LoadError(
      title: "Couldn't load more food",
      message: error,
      onRetry: _loadMore,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_appear.isDismissed &&
        ((_favouritesBack && _listings != null) || _error != null)) {
      _appear.forward();
    }
    return SlideTransition(
      position: Tween(
        begin: const Offset(0, 0.03),
        end: Offset.zero,
      ).animate(_appearCurve),
      child: _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final runningOut = [
      for (final item in _runningOut)
        if (item.isAvailableAt(now)) item,
    ];
    final orderAgain = [
      for (final item in _orderAgain)
        if (item.isAvailableAt(now)) item,
    ];
    final forYou = [
      for (final item in _recommended.forYou)
        if (item.isAvailableAt(now)) item,
    ];
    final savedMostToday = [
      for (final item in _recommended.savedMostToday)
        if (item.isAvailableAt(now)) item,
    ];
    // With no food to show at large text, the subtitle steps aside so the
    // message and its button fit above the tab bar.
    final noFood =
        _error != null ||
        (_listings != null &&
            !_listings!.any((item) => item.isAvailableAt(now)));
    final showSubtitle = !(noFood && LargeText.isLarge(context));

    return SafeArea(
      bottom: false,
      child: NavBarFade(
        child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            controller: _scroll,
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Greeting(
                        name: widget.name,
                        // A narrow phone at large text needs the room for the
                        // message too.
                        small:
                            !showSubtitle && LargeText.isSmallScreen(context),
                      ),
                      if (showSubtitle) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          "Grab affordable meals before they're gone!",
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                      SizeFadeSwitcher(
                        child: _refreshError == null
                            ? const SizedBox(
                                key: ValueKey('home-fresh'),
                                width: double.infinity,
                              )
                            : _RefreshNote(
                                key: const ValueKey('home-refresh-failed'),
                                message: _refreshError!,
                                onRetry: () => _load(),
                              ),
                      ),
                      SizedBox(
                        height: showSubtitle ? AppSpacing.lg : AppSpacing.sm,
                      ),
                    ],
                  ),
                ),
              ),
              for (final sliver in [
                _pickedStrip(
                  name: 'for-you',
                  icon: Icons.auto_awesome,
                  title: 'For You',
                  listings: forYou,
                  onInfo: _explainForYou,
                ),
                SliverToBoxAdapter(
                  child: FavouritesStrip(
                    heading: _SectionTitle(
                      icon: Icons.favorite,
                      color: theme.colorScheme.error,
                      text: 'Your Favourites',
                    ),
                    refreshWith: _listings,
                    onOpen: _open,
                    onShowVendor: _showVendor,
                    onPressDown: _prefetchVendor,
                    onFirstLoad: () => setState(() => _favouritesBack = true),
                    onSeeAll: () => SearchShortcut.open(
                      context,
                      const SearchFilters(favouritesOnly: true),
                    ),
                  ),
                ),
                if (runningOut.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.sm,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _SectionTitle(
                        icon: Icons.local_fire_department,
                        color: AppColors.lowStock,
                        text: 'Running Out Soon',
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: RunningOutStrip(
                      listings: runningOut,
                      onOpen: _open,
                      onShowVendor: _showVendor,
                      onPressDown: _prefetchVendor,
                      actionsFor: (listing) => ListingActions(listing: listing),
                      actionsWidth: ListingActions.widthOf(context),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.lg),
                  ),
                ],
                _pickedStrip(
                  name: 'saved-today',
                  icon: Icons.eco,
                  title: 'Others Saved These Today',
                  listings: savedMostToday,
                ),
                if (orderAgain.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.sm,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _SectionTitle(
                        icon: Icons.replay,
                        color: theme.colorScheme.primary,
                        text: 'Order Again',
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: RunningOutStrip(
                      key: const ValueKey('order-again-strip'),
                      listings: orderAgain,
                      onOpen: _open,
                      onShowVendor: _showVendor,
                      onPressDown: _prefetchVendor,
                      actionsFor: (listing) => ListingActions(listing: listing),
                      actionsWidth: ListingActions.widthOf(context),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.lg),
                  ),
                ],
                ..._feed(context),
              ])
                SliverFadeTransition(
                  key: sliver.key == null ? null : ValueKey(sliver.key),
                  opacity: _appearCurve,
                  sliver: sliver,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on _CustomerHomePageState {
  // A strip that folds open when it has food and closed when it has none.
  Widget _pickedStrip({
    required String name,
    required IconData icon,
    required String title,
    required List<Listing> listings,
    VoidCallback? onInfo,
  }) {
    final theme = Theme.of(context);
    return SliverToBoxAdapter(
      key: ValueKey('$name-strip'),
      child: FoldSwitcher(
        child: listings.isEmpty
            ? SizedBox.shrink(key: ValueKey('$name-none'))
            : Column(
                key: ValueKey('$name-shown'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Flexible(
                          child: _SectionTitle(
                            icon: icon,
                            color: theme.colorScheme.primary,
                            text: title,
                          ),
                        ),
                        if (onInfo != null)
                          IconButton(
                            key: ValueKey('$name-info'),
                            tooltip: 'Why These?',
                            icon: Icon(
                              Icons.info_outline,
                              size: LargeText.icon(context, 20),
                              color: AppColors.textMuted,
                            ),
                            onPressed: onInfo,
                          ),
                      ],
                    ),
                  ),
                  // Cards fade to the new ones when the picks change.
                  AnimatedSwitcher(
                    duration: FoldSwitcher.duration,
                    child: RunningOutStrip(
                      key: ValueKey(listings.map((item) => item.id).join()),
                      listings: listings,
                      onOpen: _open,
                      onShowVendor: _showVendor,
                      onPressDown: _prefetchVendor,
                      actionsFor: (listing) => ListingActions(listing: listing),
                      actionsWidth: ListingActions.widthOf(context),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
      ),
    );
  }
}

// The first name only: the full name can be long, and Profile shows it.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.name, this.small = false});

  final String name;
  final bool small;

  TextSpan _span(BuildContext context, String lead) => TextSpan(
    text: lead,
    children: [
      TextSpan(
        text: firstNameOf(name),
        style: TextStyle(color: Theme.of(context).colorScheme.primary),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = (small ? textTheme.titleLarge : textTheme.headlineSmall)
        ?.copyWith(fontWeight: FontWeight.w800);

    return LayoutBuilder(
      builder: (context, constraints) {
        final oneLine = _span(context, 'Welcome back, ');
        final painter = TextPainter(
          text: TextSpan(style: style, children: [oneLine]),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout(maxWidth: constraints.maxWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();

        return Text.rich(
          fits ? oneLine : _span(context, 'Welcome back,\n'),
          style: style,
        );
      },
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
        Flexible(child: Text(text, style: style)),
      ],
    );
  }
}

// Earlier food stays on screen when a reload fails; this says so, with a way
// to try again.
class _RefreshNote extends StatelessWidget {
  const _RefreshNote({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: InfoBox(
        icon: Icons.cloud_off_outlined,
        action: SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: const ValueKey('home-refresh-retry'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onRetry,
            child: const Text('Try Again', textAlign: TextAlign.center),
          ),
        ),
        child: Text("Couldn't refresh. Showing food from earlier. $message"),
      ),
    );
  }
}
