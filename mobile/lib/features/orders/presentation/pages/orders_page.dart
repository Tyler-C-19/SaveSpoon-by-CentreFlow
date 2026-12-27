import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/auto_refresh.dart';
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
  String? _loadMoreError;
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
        _loadMoreError = null;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      if (_orders == null) {
        setState(() => _error = e.message);
      } else if (!silent) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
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

  // A labelled, sideways-scrolling row of single-choice chips, matching
  // the Vendor Listings sort row's style.
  Widget _tabChips() {
    return SingleChildScrollView(
      key: const ValueKey('order-tabs'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              'View:',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: AppColors.textMuted),
            ),
          ),
          for (final tab in OrderTab.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                label: Text(tab.label),
                selected: _tab == tab,
                onSelected: (_) => _showTab(tab),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context) {
    final theme = Theme.of(context);
    final orders = _orders;
    if (orders == null) {
      final error = _error;
      return [
        const SizedBox(height: 96),
        Center(
          child: error == null
              ? const CircularProgressIndicator()
              : LoadError(message: error, onRetry: _retry),
        ),
      ];
    }
    if (orders.isEmpty) {
      final (title, caption) = OrdersPage.emptyText[_tab]!;
      return [
        const SizedBox(height: 96),
        Icon(
          Icons.receipt_long_outlined,
          size: 56,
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
      ];
    }

    final now = DateTime.now();
    return [
      ..._orderCards(_withLeaving(orders), now),
      if (_loadingMore)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_loadMoreError != null)
        Column(
          children: [
            Text(
              _loadMoreError!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            TextButton(onPressed: _loadMore, child: const Text('Try Again')),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    final theme = Theme.of(context);
    // The floating nav bar's height, given to the body by the tab shell.
    final navBar = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.md,
              MediaQuery.paddingOf(context).top + AppSpacing.md,
              AppSpacing.md,
              navBar + _fade + AppSpacing.md,
            ),
            children: [
              Text(
                'My Orders',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'View all your orders.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _tabChips(),
              const SizedBox(height: AppSpacing.md),
              ..._body(context),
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
