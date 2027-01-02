import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/chip_row.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../listings/data/listing_repository.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../domain/sales_summary.dart';
import '../widgets/sales_widgets.dart';

Future<void> _openListing(BuildContext context, String id) =>
    context.push<void>(AppRoutes.vendorListingFor(id));

// The stall's sales for Today, the last 7 days or the last 30 days, with its
// most popular items in that period.
class SalesHistoryPage extends StatefulWidget {
  const SalesHistoryPage({
    super.key,
    this.initialPeriod = SalesPeriod.today,
    this.onOpenListing = _openListing,
  });

  // Home's Best Sellers View All opens it on 30 Days.
  final SalesPeriod initialPeriod;
  final Future<void> Function(BuildContext context, String id) onOpenListing;

  @override
  State<SalesHistoryPage> createState() => _SalesHistoryPageState();
}

class _SalesHistoryPageState extends State<SalesHistoryPage> with AutoRefresh {
  late SalesPeriod _period = widget.initialPeriod;
  final Map<SalesPeriod, SalesSummary> _loaded = {};
  // While a period loads for the first time, the last figures stay on screen
  // and then count to the new ones.
  SalesSummary? _shown;
  // Moving to a longer period rolls the text up, to a shorter one down.
  bool _longer = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> autoRefresh() => _load(silent: true);

  Future<void> _load({bool silent = false}) async {
    final period = _period;
    if (!silent) setState(() => _error = null);
    try {
      final summary = await context.read<ListingRepository>().fetchSales(
        period,
      );
      if (!mounted) return;
      setState(() {
        _loaded[period] = summary;
        if (period == _period) {
          _shown = summary;
          _error = null;
        }
      });
    } catch (e) {
      if (!mounted || period != _period) return;
      // An ended session signs out and this page closes (see build), as
      // every other page goes to Log In; Try Again couldn't fix it.
      if (e is ApiException &&
          e.statusCode == 401 &&
          context.read<AuthProvider?>() != null) {
        return;
      }
      final message = e is ApiException ? e.message : ServerMessages.unreadable;
      if (_loaded[period] == null) {
        setState(() => _error = message);
      } else if (!silent) {
        showFailureSnackBar(
          context,
          what: "Couldn't load your sales.",
          reason: message,
          onRetry: _load,
        );
      }
    }
  }

  void _choose(SalesPeriod period) {
    if (period == _period) return;
    setState(() {
      _longer = period.index > _period.index;
      _period = period;
      _shown = _loaded[period] ?? _shown;
      _error = null;
    });
    // A period seen before shows at once and refreshes quietly.
    _load(silent: _loaded[period] != null);
  }

  Future<void> _openBestSeller(BestSeller item) async {
    await widget.onOpenListing(context, item.listingId!);
    if (mounted) await _load(silent: true);
  }

  // One line that scrolls sideways.
  Widget _periodChips() => ChipRow(
    key: const ValueKey('period-chips'),
    padding: EdgeInsets.zero,
    children: [
      for (final period in SalesPeriod.values)
        ChoiceChip(
          key: ValueKey('period-${period.query}'),
          label: Text(period.label),
          selected: period == _period,
          onSelected: (_) => _choose(period),
        ),
    ],
  );

  List<Widget> _figures(SalesSummary summary) {
    final share = summary.soldShare;
    final period = summary.period;
    return [
      SalesFigureGrid(figures: periodFigures(summary)),
      const SizedBox(height: AppSpacing.sm),
      RollingLabel(
        share == null
            ? 'Nothing was on sale in this period.'
            : '$share% of the ${summary.stockOffered} items you offered sold.',
        rising: _longer,
        textKey: const ValueKey('sold-share-line'),
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: AppSpacing.lg),
      BestSellersCard(
        items: summary.bestSellers,
        title: 'Most Popular',
        caption: period == SalesPeriod.today
            ? 'Today'
            : 'Last ${period == SalesPeriod.week ? 7 : 30} days',
        captionRising: _longer,
        limit: 5,
        onOpen: _openBestSeller,
        emptyText: 'Nothing sold in this period yet.',
      ),
    ];
  }

  int? _seenVersion;

  // A push about the stall's orders (a new order or a cancel) reloads the
  // period shown, so its figures roll to the new values.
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

  bool? _signedIn;

  // This page sits over the tabs on the root navigator, so when the session
  // ends it closes itself and Log In (or Account Suspended) shows.
  void _watchSession() {
    final signedIn = context.select<AuthProvider?, bool?>(
      (auth) => auth == null ? null : auth.user != null,
    );
    final was = _signedIn;
    _signedIn = signedIn;
    if (was == true && signedIn == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    _watchSession();
    final summary = _error == null ? _shown : _loaded[_period];
    final navBar = MediaQuery.paddingOf(context).bottom;
    const sides = EdgeInsets.symmetric(horizontal: AppSpacing.md);
    return Scaffold(
      appBar: AppBar(title: const Text('Sales History')),
      body: ScrollEdgeFade(
        child: RefreshIndicator(
          onRefresh: () => _load(silent: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                sliver: SliverList.list(
                  children: [
                    const SalesSectionTitle(
                      text: 'Total Sales',
                      caption: 'Counts orders that were not cancelled.',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _periodChips(),
                  ],
                ),
              ),
              // A failure or the first load centres in the room below the
              // chips.
              if (_error != null && summary == null)
                SliverPadding(
                  padding: sides,
                  sliver: SliverStateArea(
                    padding: EdgeInsets.zero,
                    child: LoadError(
                      title: "Couldn't load your sales",
                      message: _error!,
                      onRetry: _load,
                    ),
                  ),
                )
              else if (summary == null)
                const SliverPadding(
                  padding: sides,
                  sliver: SliverStateArea(
                    padding: EdgeInsets.zero,
                    child: CircularProgressIndicator(),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    navBar + AppSpacing.md,
                  ),
                  sliver: SliverList.list(children: _figures(summary)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
