import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/auto_refresh.dart';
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
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../widgets/favourites_strip.dart';
import '../widgets/icon_scale.dart';
import '../widgets/quick_add_button.dart';
import '../../domain/search_filters.dart';
import '../providers/search_shortcut.dart';

class CustomerHomePage extends StatefulWidget {
  const CustomerHomePage({super.key, required this.name});

  final String name;

  @override
  State<CustomerHomePage> createState() => _CustomerHomePageState();
}

class _CustomerHomePageState extends State<CustomerHomePage>
    with AutoRefresh, SingleTickerProviderStateMixin {
  static const double _loadMoreDistance = 400;

  // Cards are taller by the row of buttons under their text.
  static SliverGridDelegate _gridLayout(BuildContext context) =>
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisExtent: ListingCard.heightWithActions(context),
        mainAxisSpacing: AppSpacing.sm,
        crossAxisSpacing: AppSpacing.sm,
      );

  final ScrollController _scroll = ScrollController();
  late final ListingChanges _changes;
  // Home fades and rises in once its first load and Your Favourites are both
  // back, like Search's start screen.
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
  String? _loadMoreError;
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
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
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

  @override
  Future<void> autoRefresh() async {
    if (_page == 1 && !_loadingMore) await _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    final request = ++_requestId;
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
        _loadMoreError = null;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      if (_listings == null) {
        setState(() => _error = e.message);
      } else if (!silent) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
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
    }
  }

  List<Widget> _feed(BuildContext context) {
    const sidePadding = EdgeInsets.symmetric(horizontal: AppSpacing.md);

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
                TextButton(onPressed: _retry, child: const Text('Try again')),
              ],
            ),
          ),
        ),
      ];
    }

    final loaded = _listings;
    if (loaded == null) {
      return [
        SliverPadding(
          padding: sidePadding,
          sliver: SliverGrid.builder(
            gridDelegate: _gridLayout(context),
            itemCount: 4,
            itemBuilder: (context, index) => DecoratedBox(
              key: const ValueKey('listing-placeholder'),
              decoration: BoxDecoration(
                color: AppColors.field,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
            ),
          ),
        ),
      ];
    }

    final now = DateTime.now();
    final listings = [
      for (final item in loaded)
        if (item.isAvailableAt(now)) item,
    ];
    if (listings.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.fastfood_outlined,
                  size: 56,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'No food available right now',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  'Check back later for surplus food.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: sidePadding,
        sliver: SliverGrid.builder(
          gridDelegate: _gridLayout(context),
          itemCount: listings.length,
          itemBuilder: (context, index) => ListingCard(
            listing: listings[index],
            showBadges: true,
            onTap: () => _open(listings[index]),
            onShowVendor: () => _showVendor(listings[index]),
            onPressDown: () => _prefetchVendor(listings[index]),
            actions: ListingActions(listing: listings[index]),
            actionsWidth: ListingActions.widthOf(context),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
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
    return Column(
      children: [
        Text(error, textAlign: TextAlign.center),
        TextButton(onPressed: _loadMore, child: const Text('Try again')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_appear.isDismissed &&
        _favouritesBack &&
        (_listings != null || _error != null)) {
      _appear.forward();
    }
    return FadeTransition(
      opacity: _appearCurve,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.03),
          end: Offset.zero,
        ).animate(_appearCurve),
        child: _content(context),
      ),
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

    return SafeArea(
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
                    _Greeting(name: widget.name),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      "Grab affordable meals before they're gone!",
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                ),
              ),
            ),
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
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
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
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
            ],
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              sliver: SliverToBoxAdapter(
                child: _SectionTitle(
                  icon: Icons.new_releases,
                  color: theme.colorScheme.primary,
                  text: "What's New",
                ),
              ),
            ),
            ..._feed(context),
          ],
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
                            tooltip: 'Why these?',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.info_outline,
                              size: 18,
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
  const _Greeting({required this.name});

  final String name;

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
    final style = Theme.of(context).textTheme.headlineSmall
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
    return Row(
      children: [
        Icon(icon, size: 22 * iconScale(context), color: color),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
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
