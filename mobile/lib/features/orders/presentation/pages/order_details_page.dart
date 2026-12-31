import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/money_format.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../reports/domain/report_options.dart';
import '../../../reports/presentation/widgets/report_sheet.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../data/order_repository.dart';
import '../../domain/order.dart';
import '../../../payments/domain/payment.dart';
import '../widgets/arrival_time_sheet.dart';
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
import '../../../payments/presentation/widgets/card_brand_mark.dart';
import '../../../../core/utils/large_text.dart';

class OrderDetailsPage extends StatefulWidget {
  const OrderDetailsPage({super.key, required this.orderId, this.initial});

  final String orderId;
  final Order? initial;

  @override
  State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> with AutoRefresh {
  late Order? _order = widget.initial;
  String? _error;
  // The list's copy has no cancel time, so the button waits for this page's own load.
  bool _loaded = false;
  bool _cancelling = false;
  bool _savingArrival = false;
  bool _loading = false;
  // The last orders push seen, so a new one reloads the page at once.
  int? _seenVersion;
  // The order was still to collect when this page showed it, so a collect
  // now plays the Collected tick. Opened already collected, there is no
  // tick: the Collected pill says it.
  late bool _wasOpen = _isOpen(widget.initial);
  bool _collectedLive = false;

  static bool _isOpen(Order? order) =>
      order != null &&
      order.status != 'completed' &&
      order.status != 'cancelled';

  final ScrollController _scroll = ScrollController();
  // Where the QR sits, to tell whether it's on screen.
  final GlobalKey _qrKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final order = await context.read<OrderRepository>().fetchOrder(
        widget.orderId,
      );
      if (!mounted) return;
      final now = DateTime.now();
      final closed =
          (_order?.showsPickupQrAt(now) ?? false) &&
          !order.showsPickupQrAt(now);
      // With the QR scrolled out of view, glide up to it first and only
      // then fold it, so the glide isn't pulled about by the page getting
      // shorter.
      if (closed && !_qrInView()) {
        await _showTop();
        if (!mounted) return;
      }
      setState(() {
        if (_wasOpen && order.status == 'completed') _collectedLive = true;
        _wasOpen = _isOpen(order);
        _order = order;
        _error = null;
        _loaded = true;
      });
      if (closed) _showTop();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_order == null) setState(() => _error = e.message);
    } finally {
      _loading = false;
    }
  }

  // Follows changes made elsewhere (a vendor confirms or cancels, the order
  // is collected), so the pickup QR goes away when the order closes.
  @override
  Future<void> autoRefresh() async {
    if (!_cancelling && !_savingArrival && !_loading) await _load();
  }

  // The order closed while open: glide back to the top while the QR folds,
  // so the change (and the Order Cancelled box) is in view and the page
  // doesn't jump when it gets shorter.
  bool _qrInView() {
    final qr = _qrKey.currentContext;
    final box = qr?.findRenderObject();
    final viewport = qr == null
        ? null
        : Scrollable.maybeOf(qr)?.context.findRenderObject();
    if (box is! RenderBox || viewport is! RenderBox || !box.attached) {
      return false;
    }
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    return bottom > viewport.localToGlobal(Offset.zero).dy;
  }

  Future<void> _showTop() async {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
      return;
    }
    await _scroll.animateTo(
      0,
      duration: FoldSwitcher.duration,
      curve: Curves.easeInOut,
    );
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

  Future<void> _cancel(Order order) async {
    final choice = await showCancelOrderDialog(context, order);
    if (choice == null || !mounted) return;

    setState(() => _cancelling = true);
    try {
      final result = await context.read<OrderRepository>().cancelOrder(
        order.id,
        reason: choice.reason,
        wholeCheckout: choice.wholeCheckout,
      );
      if (!mounted) return;
      setState(() => _cancelling = false);
      _load();
      await Navigator.of(context).push(
        orderCancelledRoute(
          OrderCancelledPage(
            cancelled: result.cancelled,
            skipped: result.skipped,
            onDone: (context) => context.go(AppRoutes.customerOrders),
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      showFailureSnackBar(
        context,
        // At large text the reason gets the room.
        what: LargeText.isLarge(context)
            ? "Couldn't cancel."
            : "Couldn't cancel this order.",
        reason: e.message,
        onRetry: () => _cancel(order),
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
      setState(() {
        _order = _order?.withArrival(result.arriveAround, result.savesLeft);
        _savingArrival = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.arriveAround == null
                ? 'Arrival time cleared.'
                : 'Arrival time saved.',
          ),
        ),
      );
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
    final order = _order;
    final error = _error;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Order Details'),
        actions: [
          // Unsafe or spoiled food is often only found after collection.
          if (order != null)
            IconButton(
              key: const ValueKey('order-report'),
              tooltip: 'Report a Problem',
              icon: const Icon(Icons.outlined_flag),
              onPressed: () => _report(order),
            ),
        ],
      ),
      body: order != null
          ? _Details(
              order: order,
              scroll: _scroll,
              qrKey: _qrKey,
              onReport: () => _report(order),
              collectedLive: _collectedLive,
              arrival: _loaded && order.canSetArrivalAt(DateTime.now())
                  ? ArrivalField(
                      order: order,
                      busy: _savingArrival,
                      onChange: () => _setArrival(order),
                    )
                  : null,
              cancel: _loaded && _CancelSection.showsFor(order, DateTime.now())
                  ? _CancelSection(
                      order: order,
                      busy: _cancelling,
                      onCancel: () => _cancel(order),
                    )
                  : null,
              rating:
                  order.status == 'completed' &&
                      showsStallRating(
                        rating: order.rating,
                        rateUntil: order.rateUntil,
                        now: DateTime.now(),
                      )
                  ? StallRatingBox(
                      key: ValueKey('stall-rating-${order.id}'),
                      orderId: order.id,
                      stallName: order.stallName,
                      rating: order.rating,
                      rateUntil: order.rateUntil,
                      onRated: (result) => setState(
                        () => _order = _order?.withRating(result.rating),
                      ),
                    )
                  : null,
            )
          : Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: LoadError(
                        title: "Couldn't load this order",
                        message: error,
                        onRetry: _retry,
                      ),
                    ),
            ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({
    required this.order,
    required this.scroll,
    required this.qrKey,
    required this.onReport,
    this.collectedLive = false,
    this.cancel,
    this.arrival,
    this.rating,
  });

  final ScrollController scroll;
  final GlobalKey qrKey;
  final VoidCallback onReport;
  final bool collectedLive;

  final Order order;
  final Widget? cancel;
  final Widget? arrival;
  final Widget? rating;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final style = OrderStageStyle.of(context, order.stageAt(now));
    final unitPrice = order.unitPrice;
    final placed = order.createdAt;
    // Card orders show their payment status as its own field.
    final paidByCard = order.paymentMethod == PaymentMethod.card.value;
    final cancelled = order.status == 'cancelled';
    final address = order.pickupAddress;
    final cancelSection = cancel;
    final arrivalField = arrival;
    final ratingBox = rating;
    final stallReason = order.stallReasonLabel;
    final stage = order.stageAt(now);
    final pickupEnded = stage == OrderStage.pickupEnded;

    return ScrollEdgeFade(
      maskKey: const ValueKey('order-details-fade'),
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Center(
            child: Semantics(
              image: true,
              label: 'Photo of ${order.itemName}',
              child: ExcludeSemantics(
                child: FoodThumbnail(
                  category: order.category,
                  imageUrl: order.imageThumbUrl,
                  size: detailPhotoSize(context),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          // The status sits beside the name, or centred under it when the
          // name fills the line, like the order cards.
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              NameWithMore(
                name: order.itemName,
                textKey: const ValueKey('order-details-name'),
                textAlign: TextAlign.center,
                maxLines: 3,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              // The status cross-fades when it changes while the page is open.
              AnimatedSwitcher(
                duration: FoldSwitcher.duration,
                child: KeyedSubtree(
                  key: ValueKey('order-status-${style.label}'),
                  child: Container(
                    key: const ValueKey('order-status-banner'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: style.background,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      border: style.border == null
                          ? null
                          : Border.all(color: style.border!),
                    ),
                    child: Text(
                      style.label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: style.foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          OrderStallRow(
            stallName: order.stallName,
            listingId: order.listingId,
            itemName: order.itemName,
          ),
          if (order.isOpen && pickupOnLaterDay(order.pickupStart, now))
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: PickupDayNote(
                start: order.pickupStart,
                end: order.pickupEnd,
              ),
            ),
          // The QR fades and folds away when the order closes while open.
          FoldSwitcher(
            key: qrKey,
            child: order.showsPickupQrAt(now)
                ? Padding(
                    key: ValueKey('pickup-qr-shown-${order.pickupCode}'),
                    padding: const EdgeInsets.only(
                      bottom: OrderStallRow.gapBelow,
                    ),
                    child: PickupQrCard(
                      code: order.pickupCode!,
                      stallName: order.stallName,
                      items: order.qrItems,
                    ),
                  )
                : order.status == 'completed' && collectedLive
                // Where the QR was, a green tick, so collected doesn't look
                // like cancelled.
                ? Padding(
                    key: const ValueKey('pickup-qr-collected'),
                    padding: const EdgeInsets.only(
                      bottom: OrderStallRow.gapBelow,
                    ),
                    child: const CollectedTick(),
                  )
                : const SizedBox(
                    key: ValueKey('pickup-qr-none'),
                    width: double.infinity,
                  ),
          ),
          // Folds in once the order is collected, while it can be rated.
          FoldSwitcher(
            child: ratingBox == null
                ? const SizedBox(
                    key: ValueKey('stall-rating-none'),
                    width: double.infinity,
                  )
                : Padding(
                    key: const ValueKey('stall-rating-shown'),
                    padding: const EdgeInsets.only(
                      bottom: OrderStallRow.gapBelow,
                    ),
                    child: ratingBox,
                  ),
          ),
          const SizedBox(height: OrderStallRow.gapAfter),
          // A cancelled order has nothing left to collect, so its own box says
          // who cancelled and why in place of the pickup details. It fades in
          // if the order is cancelled while this page is open.
          FoldSwitcher(
            child: cancelled
                ? OrderCancelledBox(
                    order: order,
                    stallReason: stallReason,
                    now: now,
                  )
                : KeyedSubtree(
                    key: const ValueKey('pickup-details'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (pickupEnded) ...[
                          PickupEndedBox(order: order, onReport: onReport),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        OrderSectionCard(
                          title: 'Pickup Details',
                          children: [
                            if (address != null)
                              OrderField(
                                icon: Icons.location_on_outlined,
                                label: 'Address',
                                value: address,
                              ),
                            OrderField(
                              icon: Icons.schedule,
                              label: 'Pickup Time',
                              value: keepTimes(
                                pickupRangeLabel(
                                  context,
                                  order.pickupStart,
                                  order.pickupEnd,
                                ),
                              ),
                            ),
                            ?arrivalField,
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
              // Two columns: quantity (at most 999) beside the price
              // per item, and the total beside how it was paid.
              // The card's status beside Ordered.
              OrderFieldPair(
                OrderField(
                  icon: Icons.shopping_bag_outlined,
                  label: 'Quantity',
                  value: '${order.quantity}',
                ),
                unitPrice == null
                    ? null
                    : OrderField(
                        icon: Icons.sell_outlined,
                        label: 'Price Per Item',
                        value: formatMoney(unitPrice),
                      ),
              ),
              // A card payment's status has its own field, so
              // Payment below is only the card.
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
                          value: order.paymentLabelText,
                        )
                      : null,
                ),
              const Divider(height: AppSpacing.lg),
              OrderFieldPair(
                OrderField(
                  icon: Icons.receipt_long_outlined,
                  label: 'Total Price',
                  value: formatMoney(order.totalPrice),
                  highlight: true,
                ),
                OrderField(
                  key: const ValueKey('details-payment'),
                  icon: Icons.payments_outlined,
                  label: 'Payment',
                  value: order.paymentLineText,
                  // Just the card. Two lines, so a long brand
                  // name wraps above its digits instead of being cut off.
                  valueWidget: PaymentMethodText(
                    method: order.paymentMethod,
                    status: order.paymentStatus,
                    cardBrand: order.cardBrand,
                    cardLast4: order.cardLast4,
                    maxLines: 2,
                    showStatus: false,
                    logoHeight: paymentLogoHeight(context),
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: AppColors.textMuted),
                  ),
                ),
              ),
            ],
          ),
          // Folds in once the page's own load says whether it can be
          // cancelled.
          FoldSwitcher(
            child: cancelSection == null
                ? const SizedBox(
                    key: ValueKey('cancel-section-none'),
                    width: double.infinity,
                  )
                : Padding(
                    key: const ValueKey('cancel-section'),
                    padding: const EdgeInsets.only(top: AppSpacing.lg),
                    child: cancelSection,
                  ),
          ),
        ],
      ),
    );
  }
}

// "Order Cancelled", who cancelled it, why and when, in one red box. A card
// payment that failed says "Payment Failed" and what happened.
class OrderCancelledBox extends StatelessWidget {
  const OrderCancelledBox({
    super.key,
    required this.order,
    required this.stallReason,
    required this.now,
    this.smooth = false,
  });

  final Order order;
  final String? stallReason;
  final DateTime now;
  // When the box changes to another order (a bundle's items), the old words
  // fold away as the new ones fold in, so the box's height glides.
  final bool smooth;

  String? get _reason {
    if (order.cancelledBySaveSpoon) return order.cancelNote;
    if (order.cancelledByStall) return stallReason;
    for (final reason in CancelReason.values) {
      if (reason.value == order.cancelReason) return reason.label;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final failed = order.paymentFailed;
    final reason = _reason;
    final at = order.cancelledAt;
    final text = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onErrorContainer,
    );

    final content = Column(
      key: ValueKey('order-cancelled-content-${order.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The date sits on the right of the title.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                failed ? 'Payment Failed' : 'Order Cancelled',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.onErrorContainer,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (at != null) ...[
              const SizedBox(width: AppSpacing.sm),
              // Ends at the box's right edge. A loose Flexible
              // alone would leave it at the start of its half of
              // the row.
              Flexible(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      keepTimes(orderPlacedLabel(context, at, now: now)),
                      key: const ValueKey('order-cancelled-on'),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (failed) ...[
          Text(
            order.paymentFailureText,
            key: const ValueKey('order-payment-failure'),
            style: text?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(paymentFailedNote, style: text),
        ] else ...[
          Text(
            keepLastWords(
              order.cancelledBySaveSpoon
                  ? order.cancelReason == 'no_longer_available'
                        ? 'Cancelled by SaveSpoon'
                        : 'Cancelled by SaveSpoon: The listing was removed'
                  : order.cancelledByStall
                  ? 'Cancelled by the stall'
                  : 'You cancelled this order',
            ),
            key: const ValueKey('order-cancelled-by'),
            style: text,
          ),
          if (reason != null)
            Text(
              keepLastWords('Reason: $reason'),
              key: const ValueKey('order-cancelled-reason'),
              style: text,
            ),
          if (refundText(order) case final refund?) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              keepLastWords(refund),
              key: const ValueKey('order-refund'),
              style: text?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ],
    );

    return InfoBox(
      key: const ValueKey('order-cancelled-box'),
      tone: InfoTone.danger,
      icon: failed ? Icons.credit_card_off_outlined : Icons.cancel_outlined,
      // The old words fade within the box: clipped to its gliding height
      // the whole time, never past its edge.
      child: smooth ? ClipRect(child: FoldSwitcher(child: content)) : content,
    );
  }
}

class _CancelSection extends StatelessWidget {
  const _CancelSection({
    required this.order,
    required this.busy,
    required this.onCancel,
  });

  final Order order;
  final bool busy;
  final VoidCallback onCancel;

  // Only open orders whose pickup hasn't ended get this section.
  static bool showsFor(Order order, DateTime now) =>
      order.canCancelAt(now) || order.cancelClosedReason(now) != null;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final until = order.cancelUntil;
    final closed = order.cancelClosedReason(now);

    if (closed != null || until == null || !order.canCancelAt(now)) {
      return OrderNote(closed ?? '', key: const ValueKey('cancel-note'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OrderNote(
          keepTimes(
            'You can cancel this order until ${cancelUntilLabel(context, until, now)}.',
          ),
          key: const ValueKey('cancel-note'),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Full width on the customer side; the vendor side uses the small
        // right-hand button.
        OutlinedButton(
          key: const ValueKey('cancel-order-button'),
          style: AppButtonStyles.danger(context),
          onPressed: busy ? null : onCancel,
          child: busy
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Text('Cancel Order'),
        ),
      ],
    );
  }
}

// What happened to a cancelled card order's money and when it shows: "RM
// 5.00 refunded to Visa •••• 4242. It can take 5-10 working days..." or "RM
// 5.00 will be refunded to Visa •••• 4242. Refunds usually take...". Null
// for other orders.
String? refundText(Order order) {
  if (order.paymentMethod != PaymentMethod.card.value) return null;
  final amount = formatMoney(order.totalPrice);
  final card = keepCardDigits(cardLabel(order.cardBrand, order.cardLast4));
  return switch (order.paymentStatus) {
    'refunded' =>
      '$amount refunded to $card.'
          '\nIt can take 5-10 working days to show on your statement.',
    'refund_pending' =>
      '$amount will be refunded to $card.'
          '\nRefunds usually take 5-10 working days to show.',
    _ => null,
  };
}

// The card logo inside a line of text grows with the text, up to twice its
// size, so it stays level with the words.
double paymentLogoHeight(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2).scale(18);

// Shown in place of the QR once the pickup time has passed without the
// order being collected: what happened and what the customer can do.
class PickupEndedBox extends StatelessWidget {
  const PickupEndedBox({super.key, required this.order, this.onReport});

  final Order order;
  // Opens the same report sheet as the flag at the top.
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final report = onReport;
    return InfoBox(
      key: const ValueKey('pickup-ended-box'),
      icon: Icons.event_busy_outlined,
      textAction: true,
      action: report == null
          ? null
          : Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('pickup-ended-report'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: report,
                icon: LargeText.buttonLead(
                  context,
                  const Icon(Icons.outlined_flag),
                ),
                label: const Text(
                  'Report a Problem',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pickup Ended',
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            "The pickup time ended before this order was marked "
            'collected.',
            style: text,
          ),
          Text(
            order.paidByCard
                ? 'If you collected it or something went wrong, let us know.'
                : 'Nothing was charged, as it was Pay at Pickup. If '
                      'something went wrong, let us know.',
            style: text,
          ),
        ],
      ),
    );
  }
}

// The largest a detail page's photo gets: never more than 40% of the
// screen's height.
double detailPhotoSize(BuildContext context) {
  final cap = MediaQuery.sizeOf(context).height * 0.4;
  return cap < 160 ? cap : 160;
}
