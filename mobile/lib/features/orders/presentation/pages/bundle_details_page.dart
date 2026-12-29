import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/money_format.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../../payments/domain/payment.dart';
import '../../../payments/presentation/widgets/card_brand_mark.dart';
import '../../../reports/domain/report_options.dart';
import '../../../reports/presentation/widgets/report_sheet.dart';
import '../../data/order_repository.dart';
import '../../domain/order.dart';
import '../../domain/order_bundle.dart';
import '../widgets/arrival_time_sheet.dart';
import '../widgets/bundle_card.dart';
import '../widgets/cancel_order_dialog.dart';
import '../widgets/collected_tick.dart';
import '../widgets/fold_switcher.dart';
import '../widgets/order_card.dart';
import '../widgets/order_fields.dart';
import '../widgets/order_status_chip.dart';
import '../widgets/order_text.dart';
import '../widgets/pickup_qr.dart';
import '../widgets/stall_rating_box.dart';
import 'order_cancelled_page.dart';
import 'order_details_page.dart';

// One checkout's items from one stall, laid out like a single order's
// details: the photos swipe from item to item, and the heading, status and
// cancel follow the item showing. The stall, the one pickup QR, the pickup
// details and the Order Summary cover the whole bundle.
class BundleDetailsPage extends StatefulWidget {
  const BundleDetailsPage({super.key, required this.orderId, this.initial});

  // Any order in the bundle; the page opens on it.
  final String orderId;
  final OrderBundle? initial;

  @override
  State<BundleDetailsPage> createState() => _BundleDetailsPageState();
}

class _BundleDetailsPageState extends State<BundleDetailsPage>
    with AutoRefresh {
  late OrderBundle? _bundle = widget.initial;
  String? _error;
  // The list's copy has no cancel times, so cancelling waits for this load.
  bool _loaded = false;
  bool _cancelling = false;
  bool _savingArrival = false;
  bool _loading = false;
  int? _seenVersion;
  // Still to collect when shown, so a collect now plays the Collected tick.
  late bool _wasOpen = _anyOpen(widget.initial);
  bool _collectedLive = false;
  // The item showing, kept by its ID so a reload doesn't move the photos.
  late String _shownId = widget.orderId;
  late final PageController _photos = PageController(
    initialPage: _indexOf(widget.initial, widget.orderId),
  );

  static bool _anyOpen(OrderBundle? bundle) =>
      bundle != null && bundle.orders.any((order) => order.isOpen);

  static int _indexOf(OrderBundle? bundle, String id) {
    final index = bundle?.orders.indexWhere((order) => order.id == id) ?? -1;
    return index < 0 ? 0 : index;
  }

  @override
  void initState() {
    super.initState();
    _photos.addListener(_followPhotos);
    _load();
  }

  // The item showing is whichever photo is in view, so the heading and the
  // rest never disagree with the photo, also when a tap's swipe is caught
  // by a finger halfway.
  void _followPhotos() {
    final bundle = _bundle;
    final page = _photos.hasClients ? _photos.page : null;
    if (bundle == null || page == null) return;
    final index = page.round().clamp(0, bundle.orders.length - 1);
    final id = bundle.orders[index].id;
    if (id != _shownId) setState(() => _shownId = id);
  }

  @override
  void dispose() {
    _photos.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final bundle = await context.read<OrderRepository>().fetchBundle(
        widget.orderId,
      );
      if (!mounted) return;
      final first = _bundle == null;
      setState(() {
        final collected =
            !_anyOpen(bundle) &&
            bundle.orders.any((order) => order.status == 'completed');
        if (_wasOpen && collected) _collectedLive = true;
        _wasOpen = _anyOpen(bundle);
        _bundle = bundle;
        _error = null;
        _loaded = true;
      });
      // Opened from a link: the photos start on the linked item.
      if (first) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _photos.hasClients) {
            _photos.jumpToPage(_indexOf(bundle, _shownId));
          }
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_bundle == null) setState(() => _error = e.message);
    } finally {
      _loading = false;
    }
  }

  @override
  Future<void> autoRefresh() async {
    // A timed refresh never stacks on a load still waiting for its answer.
    if (!_cancelling && !_savingArrival && !_loading) await _load();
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

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  Future<void> _cancel(List<Order> orders) async {
    final all = orders.length > 1;
    final choice = all
        ? await showCancelCheckoutDialog(context, orders)
        : await showCancelOrderDialog(context, orders.single);
    if (choice == null || !mounted) return;

    setState(() => _cancelling = true);
    try {
      final result = await context.read<OrderRepository>().cancelOrder(
        orders.first.id,
        reason: choice.reason,
        wholeBundle: all && choice.wholeCheckout,
      );
      if (!mounted) return;
      setState(() => _cancelling = false);
      final gone = {
        for (final order in [...result.cancelled, ...result.skipped]) order.id,
      };
      final stillToCollect = [
        for (final order in _bundle?.orders ?? const <Order>[])
          if (order.isOpen && !gone.contains(order.id)) order,
      ];
      _load();
      await Navigator.of(context).push(
        orderCancelledRoute(
          OrderCancelledPage(
            cancelled: result.cancelled,
            skipped: result.skipped,
            stillToCollect: stillToCollect,
            onDone: (context) => context.go(AppRoutes.customerOrders),
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      showFailureSnackBar(
        context,
        what: "Couldn't cancel.",
        reason: e.message,
        onRetry: () => _cancel(orders),
      );
      _load();
    }
  }

  void _report(Order order) => showReportSheet(
    context,
    types: const [ReportType.listing, ReportType.vendor],
    orderId: order.id,
    subject: reportSubject(order.itemName, order.stallName),
  );

  // One arrival time covers the whole bundle on the server.
  Future<void> _setArrival(Order order) async {
    final choice = await showArrivalTimeSheet(context, order);
    if (choice == null || !mounted) return;
    setState(() => _savingArrival = true);
    try {
      final result = await context.read<OrderRepository>().setArrival(
        order.id,
        choice.time,
      );
      if (!mounted) return;
      setState(() => _savingArrival = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.arriveAround == null
                ? 'Arrival time cleared.'
                : 'Arrival time saved.',
          ),
        ),
      );
      _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _savingArrival = false);
      showFailureSnackBar(
        context,
        what: "Couldn't save your arrival time.",
        reason: e.message,
        onRetry: () => _setArrival(order),
      );
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    final bundle = _bundle;
    final error = _error;
    final shown = bundle?.orders[_indexOf(bundle, _shownId)];
    return Scaffold(
      appBar: AppBar(
        // The same title as while the order is found and as a single order's.
        title: const Text('Order Details'),
        actions: [
          if (shown != null)
            IconButton(
              key: const ValueKey('order-report'),
              tooltip: 'Report a Problem',
              icon: const Icon(Icons.outlined_flag),
              onPressed: () => _report(shown),
            ),
        ],
      ),
      body: bundle != null && shown != null
          ? _BundleBody(
              bundle: bundle,
              shown: shown,
              photos: _photos,
              loaded: _loaded,
              cancelling: _cancelling,
              savingArrival: _savingArrival,
              collectedLive: _collectedLive,
              onPick: (order) {
                final page = _indexOf(bundle, order.id);
                // The photos are kept alive, but if they somehow aren't
                // attached the item still changes with them next time.
                if (!_photos.hasClients) {
                  setState(() => _shownId = order.id);
                  return;
                }
                if (MediaQuery.disableAnimationsOf(context)) {
                  _photos.jumpToPage(page);
                } else {
                  _photos.animateToPage(
                    page,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                }
              },
              onCancel: _cancel,
              onSetArrival: _setArrival,
              onRated: _load,
              onReport: _report,
            )
          : Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: LoadError(
                        key: const ValueKey('bundle-load-error'),
                        title: "Couldn't load this order",
                        message: error,
                        onRetry: _retry,
                      ),
                    ),
            ),
    );
  }
}

class _BundleBody extends StatelessWidget {
  const _BundleBody({
    required this.bundle,
    required this.shown,
    required this.photos,
    required this.loaded,
    required this.cancelling,
    required this.savingArrival,
    required this.collectedLive,
    required this.onPick,
    required this.onCancel,
    required this.onSetArrival,
    required this.onRated,
    required this.onReport,
  });

  final OrderBundle bundle;
  final Order shown;
  final PageController photos;
  // Swipes the photos to an item tapped in the Order Summary.
  final ValueChanged<Order> onPick;
  final bool loaded;
  final bool cancelling;
  final bool savingArrival;
  final bool collectedLive;
  final void Function(List<Order>) onCancel;
  final void Function(Order) onSetArrival;
  final VoidCallback onRated;
  final void Function(Order) onReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final lead = bundle.lead;
    final rateOrder = bundle.rateOrder;
    final qrOrder = bundle.qrOrderAt(now);
    final payment = bundle.paymentOrder;
    final placed = bundle.placedAt;
    final paidByCard = payment.paymentMethod == PaymentMethod.card.value;
    final others = bundle.orders.length - 1;
    final address = lead.pickupAddress;
    final cancellable = loaded ? bundle.cancellableAt(now) : const <Order>[];
    final shownStage = shown.stageAt(now);
    final shownCancelled = shown.status == 'cancelled';
    final shownEnded = shownStage == OrderStage.pickupEnded;
    final qrItems = [
      for (final order in bundle.orders)
        if (order.showsPickupQrAt(now))
          QrItem(itemName: order.itemName, quantity: order.quantity),
    ];

    return ScrollEdgeFade(
      maskKey: const ValueKey('bundle-details-fade'),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          _Photos(bundle: bundle, shown: shown, controller: photos),
          const SizedBox(height: AppSpacing.md),
          // The shown item's name and status, folding from one to the next as
          // it swipes, so a name on two lines grows and shrinks smoothly.
          FoldSwitcher(
            child: Wrap(
              key: ValueKey('bundle-item-${shown.id}-$shownStage'),
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                // "+ 1 more" always shows: the name is shortened instead.
                NameWithMore(
                  name: shown.itemName,
                  more: others > 0 ? ' +\u00a0$others\u00a0more' : '',
                  moreStyle: TextStyle(color: AppColors.textMuted),
                  textKey: const ValueKey('order-details-name'),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                OrderStatusChip(
                  key: const ValueKey('order-status-banner'),
                  stage: shownStage,
                ),
              ],
            ),
          ),
          OrderStallRow(
            key: const ValueKey('bundle-stall-name'),
            stallName: bundle.stallName,
            listingId: shown.listingId,
            itemName: shown.itemName,
          ),
          FoldSwitcher(
            child: shown.isOpen && pickupOnLaterDay(shown.pickupStart, now)
                ? Padding(
                    key: ValueKey('bundle-pickup-day-${shown.pickupStart}'),
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: PickupDayNote(
                      start: shown.pickupStart,
                      end: shown.pickupEnd,
                    ),
                  )
                : const SizedBox(
                    key: ValueKey('bundle-pickup-today'),
                    width: double.infinity,
                  ),
          ),
          // One QR for every item still to collect.
          FoldSwitcher(
            child: qrOrder != null
                ? Padding(
                    key: ValueKey('pickup-qr-shown-${qrOrder.pickupCode}'),
                    padding: const EdgeInsets.only(
                      bottom: OrderStallRow.gapBelow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // One item left: the QR says which, like a single
                        // order's pickup QR; several are listed in the card.
                        FoldSwitcher(
                          child: qrItems.length == 1
                              ? Padding(
                                  key: const ValueKey('bundle-qr-single'),
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.sm,
                                  ),
                                  child: Text(
                                    'This QR is for ${qrItems.single.itemName} · '
                                    'Quantity:\u00a0${qrItems.single.quantity}',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                )
                              : const SizedBox(
                                  key: ValueKey('bundle-qr-several'),
                                  width: double.infinity,
                                ),
                        ),
                        PickupQrCard(
                          code: qrOrder.pickupCode!,
                          stallName: bundle.stallName,
                          items: qrItems,
                        ),
                      ],
                    ),
                  )
                : collectedLive
                ? const Padding(
                    key: ValueKey('pickup-qr-collected'),
                    padding: EdgeInsets.only(bottom: OrderStallRow.gapBelow),
                    child: CollectedTick(),
                  )
                : const SizedBox(
                    key: ValueKey('pickup-qr-none'),
                    width: double.infinity,
                  ),
          ),
          // One rating for the visit, once an item is collected.
          FoldSwitcher(
            child:
                rateOrder != null &&
                    showsStallRating(
                      rating: bundle.rating,
                      rateUntil: bundle.rateUntil,
                      now: now,
                    )
                ? Padding(
                    key: const ValueKey('stall-rating-shown'),
                    padding: const EdgeInsets.only(
                      bottom: OrderStallRow.gapBelow,
                    ),
                    child: StallRatingBox(
                      key: const ValueKey('bundle-stall-rating'),
                      orderId: rateOrder.id,
                      stallName: bundle.stallName,
                      rating: bundle.rating,
                      rateUntil: bundle.rateUntil,
                      onRated: (_) => onRated(),
                    ),
                  )
                : const SizedBox(
                    key: ValueKey('stall-rating-none'),
                    width: double.infinity,
                  ),
          ),
          const SizedBox(height: OrderStallRow.gapAfter),
          // A cancelled item says who cancelled it and why where its pickup
          // details would be, as on a single order. Only one box shows: it
          // changes at once and its height glides, so the page below slides.
          FoldSwitcher(
            child: shownCancelled
                ? KeyedSubtree(
                    key: const ValueKey('bundle-cancelled'),
                    child: OrderCancelledBox(
                      order: shown,
                      stallReason: shown.stallReasonLabel,
                      now: now,
                      smooth: true,
                    ),
                  )
                : KeyedSubtree(
                    key: const ValueKey('pickup-details'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FoldSwitcher(
                          child: shownEnded
                              ? Padding(
                                  key: const ValueKey('bundle-ended'),
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.md,
                                  ),
                                  child: PickupEndedBox(
                                    order: shown,
                                    onReport: () => onReport(shown),
                                  ),
                                )
                              : const SizedBox(
                                  key: ValueKey('bundle-not-ended'),
                                  width: double.infinity,
                                ),
                        ),
                        OrderSectionCard(
                          title: 'Pickup Details',
                          children: [
                            if (address != null)
                              OrderField(
                                icon: Icons.location_on_outlined,
                                label: 'Address',
                                value: address,
                              ),
                            // Items with their own pickup times: the field changes
                            // with the item showing, its words cross-fading while
                            // its height glides.
                            _SmoothSwap(
                              swapKey: bundle.sharesPickup
                                  ? 'shared'
                                  : shown.id,
                              child: OrderField(
                                key: const ValueKey('bundle-pickup-time'),
                                icon: Icons.schedule,
                                label: bundle.sharesPickup
                                    ? 'Pickup Time'
                                    : 'Pickup Time (${shown.itemName})',
                                value: keepTimes(
                                  pickupRangeLabel(
                                    context,
                                    shown.pickupStart,
                                    shown.pickupEnd,
                                  ),
                                ),
                              ),
                            ),
                            if (loaded && lead.canSetArrivalAt(now))
                              ArrivalField(
                                order: lead,
                                busy: savingArrival,
                                onChange: () => onSetArrival(lead),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: AppSpacing.md),
          OrderSectionCard(
            title: 'Order Summary',
            children: [
              _SummaryList(
                controller: photos,
                shownIndex: bundle.orders.indexOf(shown),
                rows: [
                  for (final order in bundle.orders)
                    _SummaryItem(
                      key: ValueKey('bundle-summary-${order.id}'),
                      order: order,
                      now: now,
                      onTap: () => onPick(order),
                      busy: cancelling,
                      onCancel: cancellable.contains(order)
                          ? () => onCancel([order])
                          : null,
                    ),
                ],
              ),
              const Divider(height: AppSpacing.lg),
              if (placed != null || paidByCard)
                OrderFieldPair(
                  placed == null
                      ? null
                      : OrderField(
                          icon: Icons.event_outlined,
                          label: 'Ordered',
                          value: keepTimes(
                            orderPlacedLabel(context, placed, now: now),
                          ),
                        ),
                  paidByCard
                      ? OrderField(
                          key: const ValueKey('details-payment-status'),
                          icon: Icons.verified_outlined,
                          label: 'Payment Status',
                          value: payment.paymentLabelText,
                        )
                      : null,
                ),
              const Divider(height: AppSpacing.lg),
              OrderFieldPair(
                OrderField(
                  key: const ValueKey('bundle-total'),
                  icon: Icons.receipt_long_outlined,
                  label: 'Total (${bundleItemCount(bundle, inTotal: true)})',
                  value: formatMoney(bundle.totalPrice),
                  highlight: true,
                ),
                OrderField(
                  key: const ValueKey('details-payment'),
                  icon: Icons.payments_outlined,
                  label: 'Payment',
                  value: payment.paymentLineText,
                  valueWidget: PaymentMethodText(
                    method: payment.paymentMethod,
                    status: payment.paymentStatus,
                    cardBrand: payment.cardBrand,
                    cardLast4: payment.cardLast4,
                    maxLines: 2,
                    showStatus: false,
                    logoHeight: paymentLogoHeight(context),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          FoldSwitcher(
            child: loaded && (cancellable.isNotEmpty || shown.isOpen)
                ? Padding(
                    key: ValueKey(
                      'bundle-cancel-${shown.id}-${cancellable.length}',
                    ),
                    padding: const EdgeInsets.only(top: AppSpacing.lg),
                    child: _CancelSection(
                      shown: shown,
                      cancellable: cancellable,
                      now: now,
                      busy: cancelling,
                      onCancel: onCancel,
                    ),
                  )
                : const SizedBox(
                    key: ValueKey('bundle-cancel-none'),
                    width: double.infinity,
                  ),
          ),
        ],
      ),
    );
  }
}

// The Order Summary's item lines over a highlight that marks the item
// showing above. The highlight follows the photos as they swipe, sliding up
// and down between lines of any height.
class _SummaryList extends StatefulWidget {
  const _SummaryList({
    required this.controller,
    required this.shownIndex,
    required this.rows,
  });

  final PageController controller;
  final int shownIndex;
  final List<Widget> rows;

  @override
  State<_SummaryList> createState() => _SummaryListState();
}

class _SummaryListState extends State<_SummaryList> {
  final GlobalKey _column = GlobalKey();
  late List<GlobalKey> _rowKeys = _keysFor(widget.rows.length);
  // Each line's top and height, measured after layout.
  List<(double, double)> _rows = const [];

  static List<GlobalKey> _keysFor(int count) => [
    for (var i = 0; i < count; i++) GlobalKey(),
  ];

  @override
  void didUpdateWidget(_SummaryList old) {
    super.didUpdateWidget(old);
    if (widget.rows.length != _rowKeys.length) {
      _rowKeys = _keysFor(widget.rows.length);
    }
  }

  void _measure() {
    final column = _column.currentContext?.findRenderObject();
    if (column is! RenderBox || !column.hasSize) return;
    final rows = <(double, double)>[];
    for (final key in _rowKeys) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final top = box.localToGlobal(Offset.zero, ancestor: column).dy;
      rows.add((top, box.size.height));
    }
    final changed =
        rows.length != _rows.length ||
        [for (var i = 0; i < rows.length; i++) rows[i] != _rows[i]]
            .any((different) => different);
    if (changed && mounted) setState(() => _rows = rows);
  }

  // Where the highlight sits for a page position between two lines.
  (double, double)? _highlightAt(double page) {
    if (_rows.isEmpty) return null;
    final last = _rows.length - 1;
    final clamped = page.clamp(0, last).toDouble();
    final low = clamped.floor();
    final high = clamped.ceil();
    final t = clamped - low;
    final (lowTop, lowHeight) = _rows[low];
    final (highTop, highHeight) = _rows[high];
    return (
      lowTop + (highTop - lowTop) * t,
      lowHeight + (highHeight - lowHeight) * t,
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final controller = widget.controller;
    return Stack(
      children: [
        AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final page =
                controller.hasClients &&
                    controller.position.hasContentDimensions
                ? controller.page ?? widget.shownIndex.toDouble()
                : widget.shownIndex.toDouble();
            final spot = _highlightAt(page);
            if (spot == null) return const SizedBox.shrink();
            final (top, height) = spot;
            return Positioned(
              key: const ValueKey('bundle-summary-highlight'),
              top: top,
              height: height,
              left: 0,
              right: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.primaryPale,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
            );
          },
        ),
        Column(
          key: _column,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < widget.rows.length; i++)
              KeyedSubtree(key: _rowKeys[i], child: widget.rows[i]),
          ],
        ),
      ],
    );
  }
}

// One line of the Order Summary: "2 x Teh Tarik", its price, and its status
// (with its refund when paid by card), with its own Cancel while it can be
// cancelled. Tapping it swipes the photos to it.
class _SummaryItem extends StatelessWidget {
  const _SummaryItem({
    super.key,
    required this.order,
    required this.now,
    required this.onTap,
    required this.busy,
    this.onCancel,
  });

  final Order order;
  final DateTime now;
  final VoidCallback onTap;
  final bool busy;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stage = OrderStageStyle.of(context, order.stageAt(now)).label;
    final card = order.paymentMethod == PaymentMethod.card.value;
    final unitPrice = order.unitPrice;
    final detail = [
      if (unitPrice != null) '${formatMoney(unitPrice)} each',
      stage,
      if (card && order.status == 'cancelled') order.paymentLabelText,
    ].join(' · ');
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Padding(
          // Cancel's tap area already leaves room under the words.
          padding: onCancel == null
              ? const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs + 2,
                )
              : const EdgeInsets.fromLTRB(
                  AppSpacing.sm,
                  AppSpacing.sm + 2,
                  AppSpacing.sm,
                  0,
                ),
          // The name with its price on the first line; the status under it
          // with the Cancel at the right, lined up with the price, however
          // many lines a long name takes.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      '${order.quantity} x ${order.itemName}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    formatMoney(order.totalPrice),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      detail,
                      key: const ValueKey('bundle-summary-detail'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  if (onCancel case final cancel?) ...[
                    const SizedBox(width: AppSpacing.sm),
                    TextButton(
                      key: ValueKey('bundle-cancel-${order.id}'),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                        overlayColor: Colors.transparent,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.only(left: AppSpacing.sm),
                        minimumSize: const Size(0, 32),
                      ),
                      onPressed: busy ? null : cancel,
                      child: const Text('Cancel', textAlign: TextAlign.center),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Changes [child] when [swapKey] changes: the old words fold away as the
// new ones fold in, clipped, so the field's height glides.
class _SmoothSwap extends StatelessWidget {
  const _SmoothSwap({required this.swapKey, required this.child});

  final String swapKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: FoldSwitcher(
      child: KeyedSubtree(key: ValueKey(swapKey), child: child),
    ),
  );
}

// The items' photos, one per page, with dots under them. A cancelled item's
// photo is greyed like a sold out listing's.
// Kept alive while scrolled out of view, so a line tapped in the Order
// Summary further down still swipes it, and it never comes back on an old
// photo.
class _Photos extends StatefulWidget {
  const _Photos({
    required this.bundle,
    required this.shown,
    required this.controller,
  });

  final OrderBundle bundle;
  final Order shown;
  final PageController controller;

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final size = detailPhotoSize(context);
    final bundle = widget.bundle;
    final shown = widget.shown;
    final controller = widget.controller;
    final colors = Theme.of(context).colorScheme;
    final orders = bundle.orders;
    final index = orders.indexOf(shown);
    return Column(
      children: [
        SizedBox(
          height: size,
          child: PageView.builder(
            key: const ValueKey('bundle-photos'),
            controller: controller,
            itemCount: orders.length,
            itemBuilder: (context, page) => Center(
              child: Semantics(
                image: true,
                label: 'Photo of ${orders[page].itemName}',
                child: ExcludeSemantics(
                  child: FoodThumbnail(
                    key: ValueKey('bundle-photo-${orders[page].id}'),
                    category: orders[page].category,
                    imageUrl: orders[page].imageThumbUrl,
                    available: orders[page].status != 'cancelled',
                    size: size,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // The dots follow the photos as they swipe: the long green one
        // stretches across from one dot to the next.
        Semantics(
          label: 'Item ${index + 1} of ${orders.length}',
          child: AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              final page =
                  controller.hasClients &&
                      controller.position.hasContentDimensions
                  ? controller.page ?? index.toDouble()
                  : index.toDouble();
              return Row(
                key: const ValueKey('bundle-page-dots'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var dot = 0; dot < orders.length; dot++)
                    Builder(
                      builder: (context) {
                        final near = (1 - (page - dot).abs()).clamp(0.0, 1.0);
                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: 7 + 11 * near,
                          height: 7,
                          decoration: BoxDecoration(
                            color: Color.lerp(
                              colors.outlineVariant,
                              colors.primary,
                              near,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// Until when items can be cancelled (each has its own Cancel in the Order
// Summary), and Cancel All while two or more can still be cancelled. A
// started pickup says so instead.
class _CancelSection extends StatelessWidget {
  const _CancelSection({
    required this.shown,
    required this.cancellable,
    required this.now,
    required this.busy,
    required this.onCancel,
  });

  final Order shown;
  final List<Order> cancellable;
  final DateTime now;
  final bool busy;
  final void Function(List<Order>) onCancel;

  @override
  Widget build(BuildContext context) {
    final untils = [for (final order in cancellable) ?order.cancelUntil]
      ..sort();
    final until = untils.isEmpty ? null : untils.first;
    final closed = shown.cancelClosedReason(now);
    final style = AppButtonStyles.danger(context);
    Widget label(String text) => busy
        ? const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          )
        : Text(text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (until != null)
          OrderNote(
            keepTimes(
              cancellable.length == 1
                  ? 'You can cancel ${cancellable.single.itemName} until ${cancelUntilLabel(context, until, now)}.'
                  : 'You can cancel items until ${cancelUntilLabel(context, until, now)}.',
            ),
            key: const ValueKey('cancel-note'),
          )
        else if (closed != null)
          OrderNote(closed, key: const ValueKey('cancel-note')),
        if (cancellable.length > 1) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            key: const ValueKey('bundle-cancel-all'),
            style: style,
            onPressed: busy ? null : () => onCancel(cancellable),
            child: label('Cancel All ${cancellable.length} Items'),
          ),
        ],
      ],
    );
  }
}
