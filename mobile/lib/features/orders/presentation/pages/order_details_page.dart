import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../listings/domain/listing.dart';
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
import '../widgets/order_status_chip.dart';
import '../widgets/pickup_qr.dart';
import 'order_cancelled_page.dart';
import '../../../payments/presentation/widgets/card_brand_mark.dart';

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
    }
  }

  // Follows changes made elsewhere (a vendor confirms or cancels, the order
  // is collected), so the pickup QR goes away when the order closes.
  @override
  Future<void> autoRefresh() async {
    if (!_cancelling && !_savingArrival) await _load();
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      _load();
    }
  }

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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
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
              onPressed: () => showReportSheet(
                context,
                types: const [ReportType.listing, ReportType.vendor],
                orderId: order.id,
                subject: reportSubject(order.itemName, order.stallName),
              ),
            ),
        ],
      ),
      body: order != null
          ? _Details(
              order: order,
              scroll: _scroll,
              qrKey: _qrKey,
              collectedLive: _collectedLive,
              arrival: _loaded && order.canSetArrivalAt(DateTime.now())
                  ? _ArrivalField(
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
            )
          : Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: LoadError(message: error, onRetry: _retry),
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
    this.collectedLive = false,
    this.cancel,
    this.arrival,
  });

  final ScrollController scroll;
  final GlobalKey qrKey;
  final bool collectedLive;

  final Order order;
  final Widget? cancel;
  final Widget? arrival;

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
    final stallReason = order.stallReasonLabel;

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Center(
          child: FoodThumbnail(
            category: order.category,
            imageUrl: order.imageThumbUrl,
            size: 160,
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
            Text(
              order.itemName,
              key: const ValueKey('order-details-name'),
              textAlign: TextAlign.center,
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
        const SizedBox(height: AppSpacing.xs),
        Text(
          order.stallName,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
        // The QR fades and folds away when the order closes while open.
        FoldSwitcher(
          key: qrKey,
          child: order.showsPickupQrAt(now)
              ? Padding(
                  key: ValueKey('pickup-qr-shown-${order.pickupCode}'),
                  padding: const EdgeInsets.only(top: AppSpacing.md),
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
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: const CollectedTick(),
                )
              : const SizedBox(
                  key: ValueKey('pickup-qr-none'),
                  width: double.infinity,
                ),
        ),
        const SizedBox(height: AppSpacing.lg),
        // A cancelled order has nothing left to collect, so its own box says
        // who cancelled and why in place of the pickup details. It fades in
        // if the order is cancelled while this page is open.
        FoldSwitcher(
          child: cancelled
              ? _CancelledBox(order: order, stallReason: stallReason, now: now)
              : KeyedSubtree(
                  key: const ValueKey('pickup-details'),
                  child: _SectionCard(
                    title: 'Pickup Details',
                    children: [
                      if (address != null)
                        _Field(
                          icon: Icons.location_on_outlined,
                          label: 'Address',
                          value: address,
                        ),
                      _Field(
                        icon: Icons.schedule,
                        label: 'Pickup Time',
                        value: pickupRangeLabel(
                          context,
                          order.pickupStart,
                          order.pickupEnd,
                        ),
                      ),
                      ?arrivalField,
                    ],
                  ),
                ),
        ),
        const SizedBox(height: AppSpacing.md),
        _SectionCard(
          title: 'Order Summary',
          children: [
            // Two columns: quantity (at most 999) beside the price
            // per item, and the total beside how it was paid.
            // The card's status beside Ordered.
            _FieldPair(
              _Field(
                icon: Icons.shopping_bag_outlined,
                label: 'Quantity',
                value: '${order.quantity}',
              ),
              unitPrice == null
                  ? null
                  : _Field(
                      icon: Icons.sell_outlined,
                      label: 'Price Per Item',
                      value: compactMoneyLabel(unitPrice),
                    ),
            ),
            // A card payment's status has its own field, so
            // Payment below is only the card.
            if (placed != null || paidByCard)
              _FieldPair(
                placed == null
                    ? null
                    : _Field(
                        icon: Icons.event_outlined,
                        label: 'Ordered',
                        value: orderPlacedLabel(context, placed, now: now),
                      ),
                paidByCard
                    ? _Field(
                        key: const ValueKey('details-payment-status'),
                        icon: Icons.verified_outlined,
                        label: 'Payment Status',
                        value: order.paymentLabelText,
                      )
                    : null,
              ),
            const Divider(height: AppSpacing.lg),
            _FieldPair(
              _Field(
                icon: Icons.receipt_long_outlined,
                label: 'Total Price',
                value: moneyLabel(order.totalPrice),
                highlight: true,
              ),
              _Field(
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
                  logoHeight: 18,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: AppColors.textMuted),
                ),
              ),
            ),
          ],
        ),
        // Fades in once the page's own load says whether it can be cancelled.
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: cancelSection == null
              ? const SizedBox.shrink()
              : Padding(
                  key: const ValueKey('cancel-section'),
                  padding: const EdgeInsets.only(top: AppSpacing.lg),
                  child: cancelSection,
                ),
        ),
      ],
    );
  }
}

// "Order Cancelled", who cancelled it, why and when, in one red box. A card
// payment that failed says "Payment Failed" and what happened.
class _CancelledBox extends StatelessWidget {
  const _CancelledBox({
    required this.order,
    required this.stallReason,
    required this.now,
  });

  final Order order;
  final String? stallReason;
  final DateTime now;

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

    return Container(
      key: const ValueKey('order-cancelled-box'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            failed ? Icons.credit_card_off_outlined : Icons.cancel_outlined,
            size: 22,
            color: colors.error,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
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
                              orderPlacedLabel(context, at, now: now),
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
                    order.cancelledBySaveSpoon
                        ? 'Cancelled by SaveSpoon: The listing was removed'
                        : order.cancelledByStall
                        ? 'Cancelled by the vendor'
                        : 'You cancelled this order',
                    key: const ValueKey('order-cancelled-by'),
                    style: text,
                  ),
                  if (reason != null)
                    Text(
                      'Reason: $reason',
                      key: const ValueKey('order-cancelled-reason'),
                      style: text,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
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
    final colors = Theme.of(context).colorScheme;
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
          'You can cancel this order until '
          '${cancelUntilLabel(context, until, now)}.',
          key: const ValueKey('cancel-note'),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Full width on the customer side; the vendor side uses the small
        // right-hand button.
        OutlinedButton(
          key: const ValueKey('cancel-order-button'),
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.error,
            side: BorderSide(color: colors.error),
          ),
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

// The customer's optional arrival time, inside the pickup window.
class _ArrivalField extends StatelessWidget {
  const _ArrivalField({
    required this.order,
    required this.busy,
    required this.onChange,
  });

  final Order order;
  final bool busy;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final time = order.arriveAround;
    final canChange = order.arrivalSavesLeft > 0;

    return Padding(
      key: const ValueKey('arrival-field'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.directions_walk, size: 20, color: colors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Arrival Time', style: theme.textTheme.labelLarge),
                Text(
                  time == null
                      ? 'Not set. Let the vendor know when to expect you.'
                      : "I'll arrive around ${arrivalTimeLabel(context, time)}",
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                if (!canChange)
                  Padding(
                    key: const ValueKey('arrival-locked'),
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lock_outline,
                          size: 14,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            "Can't be changed again",
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (canChange)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('arrival-change'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: busy ? null : onChange,
                      child: Text(
                        time == null
                            ? 'Set Arrival Time'
                            : 'Change Arrival Time',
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

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: AppSpacing.sm),
          ...children,
        ],
      ),
    );
  }
}

// "RM 4.50", or "RM 1.2k" / "RM 3M" from a thousand up, so the price fits
// its half of the Order Summary (unlikely, but handled).
String compactMoneyLabel(double value) {
  if (value < 1000) return moneyLabel(value);
  final (amount, unit) = value >= 1000000
      ? (value / 1000000, 'M')
      : (value / 1000, 'k');
  var digits = amount.toStringAsFixed(amount >= 100 ? 0 : 1);
  if (digits.endsWith('.0')) digits = digits.substring(0, digits.length - 2);
  return 'RM $digits$unit';
}

// Two fields side by side, each half the width; the second may be absent.
class _FieldPair extends StatelessWidget {
  const _FieldPair(this.first, this.second);

  final Widget? first;
  final Widget? second;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: first ?? const SizedBox.shrink()),
      const SizedBox(width: AppSpacing.sm),
      Expanded(child: second ?? const SizedBox.shrink()),
    ],
  );
}

class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.highlight = false,
    this.valueWidget,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool highlight;
  // Drawn in place of [value], e.g. the payment line with the card's logo.
  final Widget? valueWidget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelLarge),
                valueWidget ??
                    Text(
                      value,
                      style: highlight
                          ? theme.textTheme.titleMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                            )
                          : theme.textTheme.bodyMedium?.copyWith(
                              color: AppColors.textMuted,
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
