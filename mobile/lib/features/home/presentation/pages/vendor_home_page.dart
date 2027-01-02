import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../listings/data/listing_repository.dart';
import '../../../profile/data/profile_repository.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../../sales/domain/sales_summary.dart';
import '../../../sales/presentation/pages/sales_history_page.dart';
import '../../../sales/presentation/widgets/sales_widgets.dart';
import '../../../seller_profile/presentation/widgets/stall_rating.dart';
import '../../../vendor_orders/presentation/pages/scan_pickup_page.dart';
import '../../../vendor_orders/presentation/widgets/today_summary.dart'
    show SizeFadeSwitcher;
import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';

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
  // The stall's name from the last figures this app run (one repository per
  // run) and whose account it is, so the welcome keeps it when the figures
  // can't load.
  static final Expando<(String?, String)> _knownStallNames = Expando();

  SalesSummary? _today;
  SalesSummary? _month;
  String? _error;
  String? _stallName;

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
      if (results[0].stallName.isNotEmpty) {
        _knownStallNames[repository] = (
          context.read<AuthProvider>().user?.id,
          results[0].stallName,
        );
      }
      setState(() {
        _today = results[0];
        _month = results[1];
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      // A background refresh that fails keeps the figures already shown.
      if (_today == null) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : ServerMessages.unreadable,
        );
        _loadStallName();
      }
    }
  }

  // Without figures the stall's name comes from what this app run already
  // knows, or else from the account's profile.
  Future<void> _loadStallName() async {
    final known = _knownStallNames[context.read<ListingRepository>()];
    if (known != null && known.$1 == context.read<AuthProvider>().user?.id) {
      setState(() => _stallName = known.$2);
      return;
    }
    final profiles = context.read<ProfileRepository?>();
    if (profiles == null || _stallName != null) return;
    try {
      final name = (await profiles.fetch()).vendor?.businessName;
      if (mounted && name != null && name.isNotEmpty) {
        setState(() => _stallName = name);
      }
    } catch (_) {
      // The welcome stays without the stall line.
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
                        stallName: today?.stallName ?? _stallName ?? '',
                        rating: today,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      const SalesSectionTitle(text: 'Quick Actions'),
                      const SizedBox(height: AppSpacing.sm),
                      // Scan QR is the third action.
                      _QuickActions(
                        actions: [
                          _QuickAction(
                            key: const ValueKey('todays-orders'),
                            icon: Icons.receipt_long_outlined,
                            label: "Today's Orders",
                            onTap: _openOrders,
                          ),
                          _QuickAction(
                            key: const ValueKey('sales-history'),
                            icon: Icons.history,
                            label: 'Sales History',
                            onTap: () => _openHistory(SalesPeriod.today),
                          ),
                          _QuickAction(
                            key: const ValueKey('home-scan-qr'),
                            icon: Icons.qr_code_scanner,
                            label: 'Scan QR',
                            onTap: _scan,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      if (_error != null && today == null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.lg),
                          child: LoadError(
                            title: "Couldn't load your sales",
                            message: _error!,
                            onRetry: _load,
                          ),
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

// "Welcome back, <first name>", wrapping at large text, with the stall name
// and rating under it once the figures have loaded.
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
    final rating = this.rating;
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
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        // Without a stall name or figures there is no stall line, so no
        // empty gap shows. The rating comes only with the figures.
        SizeFadeSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : SizeFadeSwitcher.standard,
          child: rating == null && stallName.isEmpty
              ? const SizedBox(key: ValueKey('stall-lines-none'))
              : Column(
                  key: ValueKey(
                    rating == null ? 'stall-name-only' : 'stall-lines',
                  ),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (stallName.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      IconNote(
                        icon: Icons.storefront_outlined,
                        text: stallName,
                        textKey: const ValueKey('stall-name'),
                        maxLines: 2,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    if (rating != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      StallRatingLine(
                        key: const ValueKey('vendor-home-rating'),
                        average: rating.ratingAverage,
                        count: rating.ratingCount,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Manage your surplus food easily!',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }
}

// Three tiles on one line, each with its icon over its label; at large text,
// or when a word of a label won't fit a tile, one full-width row per action:
// icon, label and an arrow.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.actions});

  final List<_QuickAction> actions;

  static TextStyle? labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w700);

  // Whether every word of every label fits a tile [width] wide.
  static bool labelsFit(
    BuildContext context,
    double width,
    List<String> labels,
  ) {
    final room = width - _QuickAction.sidePadding * 2;
    final style = labelStyle(context);
    return labels.every(
      (label) => label
          .split(' ')
          .every((word) => textWidthOf(context, word, style) <= room),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gaps = AppSpacing.sm * (actions.length - 1);
        final tile = (constraints.maxWidth - gaps) / actions.length;
        final labelled =
            !LargeText.isLarge(context) &&
            labelsFit(context, tile, [
              for (final action in actions) action.label,
            ]);
        if (!labelled) {
          return Column(
            key: const ValueKey('quick-actions-rows'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, action) in actions.indexed) ...[
                if (index > 0) const SizedBox(height: AppSpacing.sm),
                action.withLayout(false),
              ],
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            key: const ValueKey('quick-actions-labelled'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, action) in actions.indexed) ...[
                if (index > 0) const SizedBox(width: AppSpacing.sm),
                Expanded(child: action.withLayout(labelled)),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.asTile = true,
  });

  static const double sidePadding = AppSpacing.sm;

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool asTile;

  _QuickAction withLayout(bool show) => _QuickAction(
    key: key,
    icon: icon,
    label: label,
    onTap: onTap,
    asTile: show,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconWidget = Icon(
      icon,
      size: LargeText.icon(context, 28),
      color: theme.colorScheme.primary,
    );
    final tile = Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: asTile ? sidePadding : AppSpacing.md,
              vertical: AppSpacing.md,
            ),
            child: asTile
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      iconWidget,
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: _QuickActions.labelStyle(context),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      iconWidget,
                      SizedBox(width: LargeText.gap(context, AppSpacing.md)),
                      Expanded(
                        child: Text(
                          label,
                          style: _QuickActions.labelStyle(context),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
    return tile;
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
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final figures = [
      ('sales', summary.sales, salesMoneyLabel, 'Sales'),
      ('items-sold', summary.itemsSold.toDouble(), countLabel, 'Items Sold'),
      (
        'sold-share',
        (share ?? 0).toDouble(),
        (double value) => share == null ? '-' : '${value.round()}%',
        'Of Stock Sold',
      ),
    ];
    Widget amount(String key, double value, String Function(double) format) =>
        RollingFigure(
          value,
          format: format,
          spoken: key == 'sales' ? salesSpoken : null,
          textKey: ValueKey('month-$key'),
          style: style,
        );
    // Three across; at large text or when narrow, one line each with the
    // label beside its figure, so nothing is shrunk.
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) >= 1.3 ||
        MediaQuery.sizeOf(context).width < 340;
    final body = stacked
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (key, value, format, label) in figures)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(label, style: muted),
                      amount(key, value, format),
                    ],
                  ),
                ),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (key, value, format, label) in figures)
                Expanded(
                  child: Column(
                    children: [
                      amount(key, value, format),
                      Text(label, textAlign: TextAlign.center, style: muted),
                    ],
                  ),
                ),
            ],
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
          body,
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
