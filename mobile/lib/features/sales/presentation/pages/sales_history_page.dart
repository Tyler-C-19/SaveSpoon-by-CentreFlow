import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/load_error.dart';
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
    } on ApiException catch (e) {
      if (!mounted || period != _period) return;
      if (_loaded[period] == null) {
        setState(() => _error = e.message);
      } else if (!silent) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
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

  Widget _periodChips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final period in SalesPeriod.values)
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: ChoiceChip(
              key: ValueKey('period-${period.query}'),
              label: Text(period.label),
              selected: period == _period,
              onSelected: (_) => _choose(period),
            ),
          ),
      ],
    ),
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
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: AppColors.textMuted),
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

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    final summary = _error == null ? _shown : _loaded[_period];
    final navBar = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      appBar: AppBar(title: const Text('Sales History')),
      body: RefreshIndicator(
        onRefresh: () => _load(silent: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            navBar + AppSpacing.md,
          ),
          children: [
            const SalesSectionTitle(
              text: 'Total Sales',
              caption: 'Counts orders that were not cancelled.',
            ),
            const SizedBox(height: AppSpacing.sm),
            _periodChips(),
            const SizedBox(height: AppSpacing.md),
            if (_error != null && summary == null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.lg),
                child: LoadError(message: _error!, onRetry: _load),
              )
            else if (summary == null)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              ..._figures(summary),
          ],
        ),
      ),
    );
  }
}
