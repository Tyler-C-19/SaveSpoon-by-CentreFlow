import 'package:flutter/material.dart';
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
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../data/order_repository.dart';
import '../../domain/order.dart';
import '../../domain/order_bundle.dart';
import '../widgets/bundle_card.dart';
import '../widgets/fold_switcher.dart';
import '../widgets/list_change.dart';
import '../widgets/order_card.dart';
import '../widgets/pickup_qr.dart';
import '../widgets/stall_rating_box.dart';

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});

  static const Map<OrderTab, (String, String)> emptyText = {
    OrderTab.all: ('No orders yet', 'Orders you place will show here.'),
    OrderTab.upcoming: (
      'No upcoming orders',
      'Orders waiting for pickup will show here.',
    ),
    OrderTab.history: (
      'No past orders',
      'Collected, cancelled and ended orders will show here.',
    ),
    OrderTab.cancelled: (
      'No cancelled orders',
      'Orders you cancel will show here.',
    ),
  };

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> with AutoRefresh {
  static const double _loadMoreDistance = 400;
  static const double _fade = 32;
  static const int _collapsedShown = 3;

  final ScrollController _scroll = ScrollController();

  OrderTab _tab = OrderTab.all;
  List<OrderBundle>? _orders;
  String? _error;
  // A refresh that failed while cards are shown: the cards stay, with a note.
  String? _refreshError;
  String? _loadMoreError;
  bool _loading = false;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _page = 1;
  int _requestId = 0;
  // The last orders push seen, so a new one (an order cancelled or
  // confirmed elsewhere) reloads the list at once.
  int? _seenVersion;
  // Cards that just arrived (they grow in) and cards that just left (they
  // fold away before going), so a refresh doesn't jump.
  Set<String> _arriving = {};
  final Map<String, (int, OrderBundle)> _leaving = {};
  // Older/Later buckets a customer has chosen to expand, keyed by the
  // first order in that run.
  final Set<String> _expandedGroups = {};
  // The error or empty state last scrolled into view, so it is only done once.
  String? _revealed;
  final GlobalKey _stateKey = GlobalKey();
  // Room added under the state so it can snap to a clean edge.
  double _revealRoom = 0;
  final GlobalKey _chipsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < _loadMoreDistance &&
        _loadMoreError == null) {
      _loadMore();
    }
  }

  @override
  Future<void> autoRefresh() async {
    // A timed refresh never replaces a load still waiting for its answer,
    // or that load's error would never be shown.
    if (_loading) return;
    if (_page == 1 && !_loadingMore) await _load(silent: true);
  }

  void _watchPushes() {
    final version = context.select<NotificationsController?, int>(
      (controller) => controller?.ordersVersion ?? 0,
    );
    final seen = _seenVersion;
    _seenVersion = version;
    if (seen != null && seen != version) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) autoRefresh();
      });
    }
  }

  Future<void> _load({bool silent = false}) async {
    final request = ++_requestId;
    final tab = _tab;
    _loading = true;
    try {
      final first = await context.read<OrderRepository>().fetchOrders(tab: tab);
      if (!mounted || request != _requestId) return;
      final before = _orders;
      setState(() {
        if (before != null) _noteChanges(before, first.bundles);
        _orders = first.bundles;
        _hasMore = first.hasMore;
        _page = 1;
        _error = null;
        _refreshError = null;
        _loadMoreError = null;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        if (_orders == null) {
          _error = e.message;
        } else {
          _refreshError = e.message;
        }
      });
    } finally {
      if (request == _requestId) _loading = false;
    }
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _loadingMore) return;
    final request = _requestId;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final next = await context.read<OrderRepository>().fetchOrders(
        tab: _tab,
        page: _page + 1,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        // A card pushed here from page 1 by a new order may still be
        // folding away up there: it is shown here instead, once.
        final shown = {for (final bundle in _orders ?? const []) bundle.key};
        final arrived = [
          for (final bundle in next.bundles)
            if (!shown.contains(bundle.key)) bundle,
        ];
        _leaving.removeWhere(
          (key, _) => arrived.any((bundle) => bundle.key == key),
        );
        _orders = [...?_orders, ...arrived];
        _hasMore = next.hasMore;
        _page++;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = e.message;
      });
    }
  }

  void _noteChanges(List<OrderBundle> before, List<OrderBundle> after) {
    final had = {for (final bundle in before) bundle.key};
    final has = {for (final bundle in after) bundle.key};
    _arriving = has.difference(had);
    for (final (index, bundle) in before.indexed) {
      if (!has.contains(bundle.key)) _leaving[bundle.key] = (index, bundle);
    }
    _leaving.removeWhere((key, _) => has.contains(key));
  }

  // The list with the leaving cards back where they were. A card is never
  // shown twice: two cards with one key break the list.
  List<OrderBundle> _withLeaving(List<OrderBundle> bundles) {
    if (_leaving.isEmpty) return bundles;
    final shown = [...bundles];
    final keys = {for (final bundle in bundles) bundle.key};
    final leaving = _leaving.values.toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (index, bundle) in leaving) {
      if (!keys.add(bundle.key)) continue;
      shown.insert(index.clamp(0, shown.length), bundle);
    }
    return shown;
  }

  void _forgetChanges() {
    _arriving = {};
    _leaving.clear();
  }

  void _showTab(OrderTab tab) {
    if (tab == _tab) return;
    setState(() {
      _forgetChanges();
      _tab = tab;
      _orders = null;
      _error = null;
      _refreshError = null;
      _hasMore = false;
      _loadingMore = false;
      _expandedGroups.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  void _retry() {
    setState(() {
      _forgetChanges();
      _orders = null;
      _error = null;
      _refreshError = null;
    });
    _load();
  }

  // The page under the sheet reloads once the stars are saved.
  void _rate(OrderBundle bundle) {
    final order = bundle.rateOrder;
    if (order == null) return;
    showRateStallSheet(
      context,
      orderId: order.id,
      stallName: bundle.stallName,
      rating: bundle.rating,
      rateUntil: bundle.rateUntil,
      onRated: (_) {
        if (mounted) _load(silent: true);
      },
    );
  }

  // Coming back refreshes the list through AutoRefresh.
  void _openInfo(OrderBundle bundle) => context.push<void>(
    AppRoutes.orderDetailsFor(bundle.lead.id),
    extra: bundle,
  );

  // Buckets by the same date the tab is sorted by (pickup date for
  // Upcoming, placed date otherwise), so same-day orders are always
  // adjacent and the header never has to repeat.
  DateTime _bucketDate(OrderBundle bundle) => _tab == OrderTab.upcoming
      ? bundle.orders
            .map((order) => order.pickupStart)
            .reduce((a, b) => a.isBefore(b) ? a : b)
      : (bundle.placedAt ?? bundle.first.pickupStart);

  // Time alone is enough only under Today, Yesterday or Tomorrow, and only
  // when that header is the day the order was placed.
  bool _headerNamesPlacedDay(String bucket, OrderBundle bundle) {
    final placed = bundle.placedAt;
    if (placed == null) return true;
    final header = _bucketDate(bundle);
    return const {'Today', 'Yesterday', 'Tomorrow'}.contains(bucket) &&
        placed.year == header.year &&
        placed.month == header.month &&
        placed.day == header.day;
  }

  // Runs of consecutive cards sharing one date bucket.
  List<(String, List<OrderBundle>)> _dateRuns(
    List<OrderBundle> bundles,
    DateTime now,
  ) {
    final runs = <(String, List<OrderBundle>)>[];
    for (final bundle in bundles) {
      final bucket = dateBucketLabel(_bucketDate(bundle), now);
      if (runs.isNotEmpty && runs.last.$1 == bucket) {
        runs.last.$2.add(bundle);
      } else {
        runs.add((bucket, [bundle]));
      }
    }
    return runs;
  }

  Widget _card(String bucket, OrderBundle bundle, DateTime now) {
    final qrOrder = bundle.qrOrderAt(now);
    if (bundle.isBundle) {
      return BundleCard(
        key: ValueKey('bundle-card-${bundle.key}'),
        bundle: bundle,
        now: now,
        onInfo: () => _openInfo(bundle),
        onRate: () => _rate(bundle),
        showPlacedDate: !_headerNamesPlacedDay(bucket, bundle),
        onShowQr: qrOrder == null
            ? null
            // One item left to collect: the sheet names it like a single
            // order's.
            : () => showPickupQrSheet(
                context,
                qrOrder,
                shared:
                    bundle.orders.where((o) => o.showsPickupQrAt(now)).length >
                    1,
              ),
      );
    }
    final order = bundle.first;
    return OrderCard(
      key: ValueKey('order-card-${order.id}'),
      order: order,
      now: now,
      onInfo: () => _openInfo(bundle),
      onRate: () => _rate(bundle),
      showPlacedDate: !_headerNamesPlacedDay(bucket, bundle),
      onShowQr: qrOrder == null
          ? null
          : () => showPickupQrSheet(context, qrOrder),
    );
  }

  List<Widget> _orderCards(List<OrderBundle> bundles, DateTime now) {
    final widgets = <Widget>[];
    for (final (bucket, run) in _dateRuns(bundles, now)) {
      final groupKey = run.first.key;
      widgets.add(
        OrderDateHeader(key: ValueKey('order-date-$groupKey'), label: bucket),
      );
      // An Older or Later bucket shows its first cards, then a row for the
      // rest, like the stall's All Orders page.
      final collapsed =
          collapsibleDateBuckets.contains(bucket) &&
          !_expandedGroups.contains(groupKey) &&
          run.length > _collapsedShown;
      for (final bundle in collapsed ? run.take(_collapsedShown) : run) {
        widgets.add(
          ListChange(
            key: ValueKey('order-change-${bundle.key}'),
            arriving: _arriving.contains(bundle.key),
            leaving: _leaving.containsKey(bundle.key),
            onGone: () {
              if (mounted) setState(() => _leaving.remove(bundle.key));
            },
            // A bundle that drops to one item (a cancel in Upcoming) folds
            // across to the single card instead of jumping.
            child: FoldSwitcher(
              child: KeyedSubtree(
                key: ValueKey('order-shape-${bundle.isBundle}'),
                child: _card(bucket, bundle, now),
              ),
            ),
          ),
        );
      }
      if (collapsed) {
        widgets.add(
          OrderGroupSummary(
            key: ValueKey('order-group-$groupKey'),
            count: run.length - _collapsedShown,
            more: true,
            onTap: () => setState(() => _expandedGroups.add(groupKey)),
          ),
        );
      }
    }
    return widgets;
  }

  // Single-choice chips on one line that scroll sideways, fading at the
  // edge with more past it.
  Widget _tabChips() {
    return ChipRow(
      key: const ValueKey('order-tabs'),
      children: [
        for (final tab in OrderTab.values)
          ChoiceChip(
            label: Text(tab.label),
            selected: _tab == tab,
            onSelected: (_) => _showTab(tab),
          ),
      ],
    );
  }

  // The spinner, error or empty state, centred in the space left under the
  // heading; null once there are cards to show.
  Widget? _state(BuildContext context) {
    final theme = Theme.of(context);
    final orders = _orders;
    if (orders == null) {
      final error = _error;
      return error == null
          ? const CircularProgressIndicator()
          : LoadError(
              key: const ValueKey('orders-load-error'),
              title: "Couldn't load your orders",
              message: error,
              onRetry: _retry,
            );
    }
    if (orders.isNotEmpty) return null;
    final (title, caption) = OrdersPage.emptyText[_tab]!;
    return Column(
      key: const ValueKey('orders-empty'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.receipt_long_outlined,
          size: LargeText.icon(context, 56),
          color: theme.colorScheme.primary,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
        SizedBox(
          height: LargeText.isLarge(context) ? AppSpacing.sm : AppSpacing.md,
        ),
        FilledButton.tonal(
          key: const ValueKey('orders-browse-food'),
          style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
          onPressed: () => context.go(AppRoutes.customerHome),
          child: const Text('Browse Food', textAlign: TextAlign.center),
        ),
      ],
    );
  }

  // Scrolls an error or empty state fully into view above the nav bar when
  // large text pushes its button below it, once per state.
  void _reveal(String? state) {
    if (state == null) {
      _revealed = null;
      _revealRoom = 0;
      return;
    }
    if (state == _revealed) return;
    _revealed = state;
    _revealRoom = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final stateBox = _stateKey.currentContext?.findRenderObject();
      final chipsBox = _chipsKey.currentContext?.findRenderObject();
      final viewport = _scroll.position.context.storageContext
          .findRenderObject();
      if (stateBox is! RenderBox ||
          chipsBox is! RenderBox ||
          viewport is! RenderBox) {
        return;
      }
      final top = viewport.localToGlobal(Offset.zero).dy;
      final shown =
          top +
          viewport.size.height -
          MediaQuery.paddingOf(context).bottom -
          _fade;
      final bottom =
          stateBox.localToGlobal(Offset.zero).dy + stateBox.size.height;
      final hidden = bottom - shown;
      if (hidden <= 0) return;
      // Snaps to a section edge: the heading goes fully out of view, with
      // the chips at the top, or as far as the page scrolls.
      final position = _scroll.position;
      final chipsTop =
          position.pixels + chipsBox.localToGlobal(Offset.zero).dy - top;
      final target = hidden <= chipsTop ? chipsTop : hidden;
      final short = target - position.maxScrollExtent;
      if (short <= 0) {
        _scroll.jumpTo(target);
        return;
      }
      // Too little to scroll for a clean edge: room is added under the
      // state (behind the nav bar), then it snaps.
      setState(() => _revealRoom = short);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
        }
      });
    });
  }

  List<Widget> _cards(List<OrderBundle> orders) {
    final now = DateTime.now();
    return [
      ..._orderCards(_withLeaving(orders), now),
      if (_loadingMore)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_loadMoreError case final error?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: LoadError(
            key: const ValueKey('orders-load-more-error'),
            title: "Couldn't load more orders",
            message: error,
            onRetry: _loadMore,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    final theme = Theme.of(context);
    // The floating nav bar's height, given to the body by the tab shell.
    final navBar = MediaQuery.paddingOf(context).bottom;

    final state = _state(context);
    _reveal(
      state == null
          ? null
          : '${_tab.name}:${_orders == null ? _error : 'empty'}',
    );
    final refreshError = _refreshError;
    // At large text an error or empty state leaves out the line under the
    // heading, so its button fits above the nav bar.
    final shortHeader = state != null && LargeText.isLarge(context);
    final header = [
      Text(
        'My Orders',
        style: theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
      if (!shortHeader) ...[
        const SizedBox(height: AppSpacing.xs),
        Text(
          'View all your orders.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
      ],
    ];
    final belowChips = [
      FoldSwitcher(
        child: refreshError == null || state != null
            ? const SizedBox(
                key: ValueKey('orders-refresh-ok'),
                width: double.infinity,
              )
            : Padding(
                key: const ValueKey('orders-refresh-error'),
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: OrdersRefreshNotice(
                  message: refreshError,
                  onRetry: () => _load(),
                ),
              ),
      ),
    ];
    final sides = EdgeInsets.fromLTRB(
      AppSpacing.md,
      MediaQuery.paddingOf(context).top + AppSpacing.md,
      AppSpacing.md,
      0,
    );
    final bottom = navBar + _fade + AppSpacing.md;

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: sides,
                sliver: SliverList.list(children: header),
              ),
              // The chips run edge to edge, so they fade at the screen's
              // sides as they scroll.
              SliverPadding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                sliver: SliverToBoxAdapter(
                  child: KeyedSubtree(key: _chipsKey, child: _tabChips()),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                sliver: SliverList.list(children: belowChips),
              ),
              if (state != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      bottom + _revealRoom,
                    ),
                    child: Center(
                      child: KeyedSubtree(key: _stateKey, child: state),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    bottom,
                  ),
                  sliver: SliverList.list(children: _cards(_orders!)),
                ),
            ],
          ),
        ),
        // Hides what scrolls behind the nav bar, with a soft edge above it.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: navBar + _fade,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.page.withValues(alpha: 0),
                    AppColors.page,
                    AppColors.page,
                  ],
                  stops: [0, _fade / (navBar + _fade), 1],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// Shown above the cards when a refresh fails: the cards stay as they were.
class OrdersRefreshNotice extends StatelessWidget {
  const OrdersRefreshNotice({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offline = message == ServerMessages.unreachable;
    return InfoBox(
      tone: InfoTone.warning,
      textAction: true,
      textStyle: theme.textTheme.bodySmall,
      icon: offline ? Icons.wifi_off : Icons.sync_problem,
      action: Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: onRetry,
          child: const Text('Try Again', textAlign: TextAlign.center),
        ),
      ),
      child: Text(
        "Couldn't refresh your orders. $message "
        'Showing what was loaded before.',
        style: theme.textTheme.bodySmall?.copyWith(color: AppColors.onWarning),
      ),
    );
  }
}
