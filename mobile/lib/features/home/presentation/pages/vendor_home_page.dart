import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../listings/data/listing_repository.dart';
import '../../../listings/presentation/widgets/icon_scale.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../../sales/domain/sales_summary.dart';
import '../../../sales/presentation/pages/sales_history_page.dart';
import '../../../sales/presentation/widgets/sales_widgets.dart';
import '../../../seller_profile/presentation/widgets/profile_banner.dart';
import '../../../seller_profile/presentation/widgets/stall_rating.dart';
import '../../../vendor_orders/presentation/pages/scan_pickup_page.dart';

void _openOrders(BuildContext context) => context.go(AppRoutes.vendorOrders);

Future<void> _openSalesHistory(BuildContext context, SalesPeriod period) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => SalesHistoryPage(initialPeriod: period),
      ),
    );

Future<void> _openListing(BuildContext context, String id) =>
    context.push<void>(AppRoutes.vendorListingFor(id));

// Scan QR: the same scanner as the Orders tab, full screen, then
// the scanned order's details.
Future<void> _scanPickup(BuildContext context) async {
  final orderId = await Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<String>(builder: (_) => const ScanPickupPage()));
  if (orderId != null && context.mounted) {
    await context.push<void>(AppRoutes.vendorOrderFor(orderId));
  }
}

// Vendor Home. How the stall is doing today and over 30 days, its best
// sellers, and shortcuts. Today's orders and "RM to collect" stay in the
// Orders tab, which Today's Orders opens.
class VendorHomePage extends StatefulWidget {
  const VendorHomePage({
    super.key,
    this.onOpenOrders = _openOrders,
    this.onOpenSalesHistory = _openSalesHistory,
    this.onOpenListing = _openListing,
    this.onScanPickup = _scanPickup,
  });

  final void Function(BuildContext context) onOpenOrders;
  final Future<void> Function(BuildContext context, SalesPeriod period)
  onOpenSalesHistory;
  final Future<void> Function(BuildContext context, String id) onOpenListing;
  final Future<void> Function(BuildContext context) onScanPickup;

  @override
  State<VendorHomePage> createState() => _VendorHomePageState();
}

class _VendorHomePageState extends State<VendorHomePage> with AutoRefresh {
  SalesSummary? _today;
  SalesSummary? _month;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> autoRefresh() => _load(silent: true);

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _error = null);
    final repository = context.read<ListingRepository>();
    try {
      final results = await Future.wait([
        repository.fetchSales(SalesPeriod.today),
        repository.fetchSales(SalesPeriod.month),
      ]);
      if (!mounted) return;
      setState(() {
        _today = results[0];
        _month = results[1];
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      // A background refresh that fails keeps the figures already shown.
      if (_today == null) setState(() => _error = e.message);
    }
  }

  // Today's Orders fades this page out, switches to the Orders tab under the
  // cover, then fades the cover away, so the switch isn't abrupt. The cover
  // runs in the root overlay, because this page's own animations stop once
  // its tab is hidden, and it leaves the nav bar showing.
  void _openOrders() {
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.onOpenOrders(context);
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (box == null || !box.hasSize || overlay == null) {
      widget.onOpenOrders(context);
      return;
    }
    final navBar = MediaQuery.paddingOf(context).bottom;
    final size = box.size;
    final rect =
        box.localToGlobal(Offset.zero) &
        Size(size.width, (size.height - navBar).clamp(0, size.height));
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned.fromRect(
        rect: rect,
        child: TabFadeThrough(
          color: Theme.of(context).colorScheme.surface,
          onCovered: () {
            if (mounted) widget.onOpenOrders(context);
          },
          onDone: entry.remove,
        ),
      ),
    );
    overlay.insert(entry);
  }

  Future<void> _openHistory(SalesPeriod period) async {
    await widget.onOpenSalesHistory(context, period);
    if (mounted) await _load(silent: true);
  }

  // Today's figures change once an order is collected.
  Future<void> _scan() async {
    await widget.onScanPickup(context);
    if (mounted) await _load(silent: true);
  }

  Future<void> _openBestSeller(BestSeller item) async {
    await widget.onOpenListing(context, item.listingId!);
    if (mounted) await _load(silent: true);
  }

  int? _seenVersion;

  // A push about the stall's orders (a new order or a cancel) reloads the
  // figures, which then count to their new values.
  void _watchPushes() {
    final version = context.select<NotificationsController?, int>(
      (controller) => controller?.ordersVersion ?? 0,
    );
    final seen = _seenVersion;
    _seenVersion = version;
    if (seen != null && seen != version) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(silent: true);
      });
    }
  }

  // The fade above the nav bar, the same as the Orders tab's.
  static const double _fade = 32;

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    final auth = context.watch<AuthProvider>();
    final navBar = MediaQuery.paddingOf(context).bottom;
    final today = _today;
    final month = _month;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          const ProfileBanner(),
          Expanded(
            child: Stack(
              children: [
                RefreshIndicator(
                  onRefresh: () => _load(silent: true),
                  child: ListView(
                    key: const ValueKey('vendor-home'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      navBar + _fade + AppSpacing.md,
                    ),
                    children: [
                      _Welcome(
                        name: firstNameOf(auth.user?.name ?? ''),
                        stallName: today?.stallName ?? '',
                        rating: today,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      const SalesSectionTitle(text: 'Quick Actions'),
                      const SizedBox(height: AppSpacing.sm),
                      // Scan QR is the third action.
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _QuickAction(
                                key: const ValueKey('todays-orders'),
                                icon: Icons.receipt_long_outlined,
                                label: "Today's Orders",
                                onTap: _openOrders,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: _QuickAction(
                                key: const ValueKey('sales-history'),
                                icon: Icons.history,
                                label: 'Sales History',
                                onTap: () => _openHistory(SalesPeriod.today),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: _QuickAction(
                                key: const ValueKey('home-scan-qr'),
                                icon: Icons.qr_code_scanner,
                                label: 'Scan QR',
                                onTap: _scan,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      if (_error != null && today == null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.lg),
                          child: LoadError(message: _error!, onRetry: _load),
                        )
                      else if (today == null || month == null)
                        const Padding(
                          padding: EdgeInsets.all(AppSpacing.xl),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else ...[
                        const SalesSectionTitle(
                          text: 'Today',
                          caption: 'Includes orders not yet collected.',
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        SalesFigureGrid(figures: periodFigures(today)),
                        const SizedBox(height: AppSpacing.lg),
                        _MonthSummary(summary: month),
                        const SizedBox(height: AppSpacing.lg),
                        BestSellersCard(
                          items: month.bestSellers,
                          onOpen: _openBestSeller,
                          emptyText:
                              'Nothing sold in the last 30 days yet. Your best '
                              'sellers show here once customers order.',
                          // All of the last 30 days, in Sales History.
                          onViewAll: () => _openHistory(SalesPeriod.month),
                        ),
                      ],
                    ],
                  ),
                ),
                // Hides what scrolls behind the nav bar with a soft edge above
                // it, like the Orders tab.
                Positioned(
                  key: const ValueKey('vendor-home-nav-fade'),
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
            ),
          ),
        ],
      ),
    );
  }
}

// "Welcome back, <first name>" on one line, with the stall name under it.
class _Welcome extends StatelessWidget {
  const _Welcome({
    required this.name,
    required this.stallName,
    required this.rating,
  });

  final String name;
  final String stallName;
  // The stall's rating comes with the figures.
  final SalesSummary? rating;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Welcome back, '),
              TextSpan(
                text: name,
                style: TextStyle(color: theme.colorScheme.primary),
              ),
            ],
          ),
          key: const ValueKey('welcome'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        AnimatedOpacity(
          opacity: stallName.isEmpty ? 0 : 1,
          duration: const Duration(milliseconds: 200),
          child: Row(
            children: [
              Icon(
                Icons.storefront_outlined,
                size: 16 * iconScale(context),
                color: AppColors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  stallName.isEmpty ? ' ' : stallName,
                  key: const ValueKey('stall-name'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        AnimatedOpacity(
          opacity: rating == null ? 0 : 1,
          duration: const Duration(milliseconds: 200),
          child: StallRatingLine(
            key: const ValueKey('vendor-home-rating'),
            average: rating?.ratingAverage,
            count: rating?.ratingCount ?? 0,
            style: theme.textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Manage your surplus food easily!',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.md,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 28 * iconScale(context),
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge?.copyWith(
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

// The last 30 days in one card: sales, items sold and how much of the stock
// offered sold.
class _MonthSummary extends StatelessWidget {
  const _MonthSummary({required this.summary});

  final SalesSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final share = summary.soldShare;
    final style = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w800,
      color: theme.colorScheme.primary,
    );
    Widget figure(
      String key,
      double amount,
      String Function(double) format,
      String label,
    ) => Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: RollingFigure(
              amount,
              format: format,
              textKey: ValueKey('month-$key'),
              style: style,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('month-summary'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Last 30 Days',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              figure('sales', summary.sales, salesMoneyLabel, 'Sales'),
              figure(
                'items-sold',
                summary.itemsSold.toDouble(),
                countLabel,
                'Items Sold',
              ),
              figure(
                'sold-share',
                (share ?? 0).toDouble(),
                (value) => share == null ? '-' : '${value.round()}%',
                'Of Stock Sold',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// A surface-coloured cover that fades in, calls [onCovered] (the page under
// it changes), then fades out and calls [onDone].
class TabFadeThrough extends StatefulWidget {
  const TabFadeThrough({
    super.key,
    required this.color,
    required this.onCovered,
    required this.onDone,
  });

  static const Duration fadeIn = Duration(milliseconds: 140);
  static const Duration fadeOut = Duration(milliseconds: 220);

  final Color color;
  final VoidCallback onCovered;
  final VoidCallback onDone;

  @override
  State<TabFadeThrough> createState() => _TabFadeThroughState();
}

class _TabFadeThroughState extends State<TabFadeThrough>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TabFadeThrough.fadeIn,
    reverseDuration: TabFadeThrough.fadeOut,
  );

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    await _controller.forward();
    if (!mounted) return;
    widget.onCovered();
    // Let the new tab build under the cover before showing it.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _controller.reverse();
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(
    child: FadeTransition(
      opacity: CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      child: ColoredBox(color: widget.color),
    ),
  );
}
