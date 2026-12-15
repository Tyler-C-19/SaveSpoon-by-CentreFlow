import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../data/order_repository.dart';
import '../../domain/order.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../widgets/arrival_time_sheet.dart';
import '../widgets/cancel_order_dialog.dart';
import '../widgets/order_card.dart' show OrderNote, cancelUntilLabel;
import 'order_cancelled_page.dart';
import '../../../payments/presentation/pages/payment_processing_page.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../payments/presentation/widgets/card_brand_mark.dart';

class OrderConfirmationPage extends StatefulWidget {
  const OrderConfirmationPage({
    super.key,
    required this.orders,
    required this.onDone,
  });

  static const Duration animationTime = Duration(milliseconds: 1100);

  final List<Order> orders;
  final void Function(BuildContext context) onDone;

  @override
  State<OrderConfirmationPage> createState() => _OrderConfirmationPageState();
}

class _OrderConfirmationPageState extends State<OrderConfirmationPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: OrderConfirmationPage.animationTime,
  );

  // Opened from the processing screen: its circle is already there.
  bool _circleShown = false;

  late final Animation<double> _circle = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.4, curve: Curves.elasticOut),
  );
  late final Animation<double> _tick = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.35, 0.65, curve: Curves.easeOut),
  );
  late final Animation<double> _content = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.6, 1, curve: Curves.easeOut),
  );

  bool _cancelling = false;
  // The orders as placed, updated as arrival times are saved.
  late List<Order> _orders = widget.orders;
  String? _savingArrivalFor;

  // One arrival prompt per stall: the vendor sees a checkout's orders from
  // their stall as one card, and one save covers all of them.
  List<(String, List<Order>)> _byStall() {
    final stalls = <String, List<Order>>{};
    for (final order in _orders) {
      stalls.putIfAbsent(order.stallName, () => []).add(order);
    }
    return [for (final entry in stalls.entries) (entry.key, entry.value)];
  }

  Future<void> _setArrival(String stall, List<Order> orders) async {
    final now = DateTime.now();
    final order = orders.firstWhere(
      (item) => item.canSetArrivalAt(now),
      orElse: () => orders.first,
    );
    final choice = await showArrivalTimeSheet(context, order);
    if (choice == null || !mounted) return;
    setState(() => _savingArrivalFor = stall);
    try {
      final result = await context.read<OrderRepository>().setArrival(
        order.id,
        choice.time,
      );
      if (!mounted) return;
      setState(() {
        _savingArrivalFor = null;
        _orders = [
          for (final item in _orders)
            item.stallName == stall
                ? item.withArrival(result.arriveAround, result.savesLeft)
                : item,
        ];
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _savingArrivalFor = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_scheduleReminders);
    // After a card payment the tick waits for the processing screen to go,
    // so it plays in view.
    if (ProcessingOverlay.showing.value == 0) {
      _controller.forward();
    } else {
      // The processing screen ends on this same green circle, so the circle
      // is already in place and only the tick draws in.
      _circleShown = true;
      ProcessingOverlay.whenGone().then((_) {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void didUpdateWidget(OrderConfirmationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orders != widget.orders) _orders = widget.orders;
  }

  // Schedules the new order's pickup reminders once the tick has finished.
  void _scheduleReminders(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    _controller.removeStatusListener(_scheduleReminders);
    context.read<NotificationsController?>()?.syncReminders();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Fades in with the details; nothing can be tapped until the tick is done.
  Widget _afterAnimation(Widget child) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) =>
        IgnorePointer(ignoring: !_controller.isCompleted, child: child),
    child: FadeTransition(opacity: _content, child: child),
  );

  Future<void> _cancel() async {
    final orders = _orders;
    final choice = orders.length == 1
        ? await showCancelOrderDialog(context, orders.single)
        : await showCancelCheckoutDialog(context, orders);
    if (choice == null || !mounted) return;

    setState(() => _cancelling = true);
    try {
      final result = await context.read<OrderRepository>().cancelOrder(
        orders.first.id,
        reason: choice.reason,
        wholeCheckout: choice.wholeCheckout,
      );
      if (!mounted) return;
      setState(() => _cancelling = false);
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final orders = _orders;
    final total = orders.fold<double>(0, (sum, item) => sum + item.totalPrice);
    final several = orders.length > 1;
    final now = DateTime.now();
    // The earliest deadline, so the note is right for every order.
    final deadlines = [
      for (final order in orders)
        if (order.canCancelAt(now)) order.cancelUntil!,
    ]..sort();
    final cancelUntil = deadlines.isEmpty ? null : deadlines.first;
    final stalls = _byStall();
    final arrivalStalls = [
      for (final (stall, stallOrders) in stalls)
        if (stallOrders.where((order) => order.canSetArrivalAt(now))
            case final open when open.isNotEmpty)
          ArrivalStall(
            name: stall,
            arriveAround: open.first.arriveAround,
            canChange: open.first.arrivalSavesLeft > 0,
            busy: _savingArrivalFor == stall,
            onSet: _savingArrivalFor != null
                ? null
                : () => _setArrival(stall, stallOrders),
          ),
    ];

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          orders.length == 1 ? 'Order Placed!' : 'Orders Placed!',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Please collect within the pickup time and show your pickup QR in '
          'My Orders.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
        // Placed is not yet confirmed: the vendor confirms each order. A
        // quieter second line under the one above.
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            stalls.length > 1
                ? "Waiting for the vendors to confirm. We'll let you know "
                      'when they do.'
                : "Waiting for the vendor to confirm. We'll let you know "
                      'when they do.',
            key: const ValueKey('order-placed-waiting'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ),
        // Asked near the top, before the items, so a long order can't hide
        // it at the bottom, as one box for the whole checkout with a line
        // per stall.
        if (arrivalStalls.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          ArrivalPromptCard(
            key: const ValueKey('order-placed-arrival'),
            stalls: arrivalStalls,
            named: stalls.length > 1,
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        for (final order in orders) OrderSummaryCard(order: order),
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Text('Total', style: theme.textTheme.titleMedium),
              ),
              Text(
                moneyLabel(total),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        Padding(
          key: const ValueKey('order-placed-payment'),
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Row(
            children: [
              Icon(Icons.payments_outlined, size: 18, color: colors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Payment Method',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: PaymentMethodText(
                    method: orders.first.paymentMethod,
                    status: orders.first.paymentStatus,
                    cardBrand: orders.first.cardBrand,
                    cardLast4: orders.first.cardLast4,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (cancelUntil != null) ...[
          const SizedBox(height: AppSpacing.lg),
          OrderNote(
            'You can cancel ${several ? 'these orders' : 'this order'} '
            'until ${cancelUntilLabel(context, cancelUntil, now)}.',
            key: const ValueKey('order-placed-cancel-note'),
          ),
        ],
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Fades above the buttons while there is more.
            Expanded(
              child: ScrollEdgeFade(
                maskKey: const ValueKey('order-placed-fade'),
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    const SizedBox(height: AppSpacing.lg),
                    Center(
                      child: ScaleTransition(
                        scale: _circleShown
                            ? kAlwaysCompleteAnimation
                            : _circle,
                        child: SizedBox.square(
                          dimension: 80,
                          child: AnimatedBuilder(
                            animation: _tick,
                            builder: (context, _) => CustomPaint(
                              key: const ValueKey('order-placed-tick'),
                              painter: _TickPainter(
                                progress: _tick.value,
                                circleColor: colors.primary,
                                tickColor: colors.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _afterAnimation(
                      SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.05),
                          end: Offset.zero,
                        ).animate(_content),
                        child: details,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _afterAnimation(
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppButton(
                      label: 'Back to Home',
                      onPressed: _cancelling
                          ? null
                          : () => widget.onDone(context),
                    ),
                    if (cancelUntil != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton(
                        key: const ValueKey('order-placed-cancel'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.error,
                          side: BorderSide(color: colors.error),
                        ),
                        onPressed: _cancelling ? null : _cancel,
                        child: Text(several ? 'Cancel Orders' : 'Cancel Order'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// One stall's arrival time on Order Placed.
class ArrivalStall {
  const ArrivalStall({
    required this.name,
    required this.arriveAround,
    required this.canChange,
    required this.onSet,
    this.busy = false,
  });

  final String name;
  final DateTime? arriveAround;
  final bool canChange;
  final bool busy;
  final VoidCallback? onSet;
}

// Asks when the customer will arrive, with a note that the food may not be
// ready if they don't say. One box for the whole checkout: with one stall it
// reads as a single prompt; with several,
// each stall has its own line that says its time once set, and its own Set
// Time or Change button. One save covers that stall's orders.
class ArrivalPromptCard extends StatelessWidget {
  const ArrivalPromptCard({
    super.key,
    required this.stalls,
    this.named = false,
  });

  final List<ArrivalStall> stalls;
  // Stalls are named when the checkout has more than one.
  final bool named;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final single = !named && stalls.length == 1;
    final unset = stalls.where((stall) => stall.arriveAround == null).length;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.directions_walk, size: 22, color: colors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'When will you arrive?',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                if (single)
                  _SingleStall(stall: stalls.single, muted: muted)
                else ...[
                  if (unset > 0)
                    Text(
                      unset == 1 && stalls.length > 1
                          ? 'Without a time, that vendor may not have your '
                                'food ready when you arrive.'
                          : 'Without a time, the vendors may not have your '
                                'food ready when you arrive.',
                      key: const ValueKey('order-placed-arrival-text'),
                      style: muted,
                    ),
                  for (final stall in stalls)
                    _StallLine(
                      key: ValueKey('order-placed-arrival-${stall.name}'),
                      stall: stall,
                      muted: muted,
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

class _SingleStall extends StatelessWidget {
  const _SingleStall({required this.stall, required this.muted});

  final ArrivalStall stall;
  final TextStyle? muted;

  @override
  Widget build(BuildContext context) {
    final time = stall.arriveAround;
    return Column(
      key: ValueKey('order-placed-arrival-${stall.name}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          time == null
              ? 'Without a time, the vendor may not have your food '
                    'ready when you arrive.'
              : "You'll arrive around ${arrivalTimeLabel(context, time)}.",
          key: const ValueKey('order-placed-arrival-text'),
          style: muted,
        ),
        if (stall.canChange)
          Align(
            alignment: Alignment.centerLeft,
            child: _SetButton(
              stall: stall,
              label: time == null ? 'Set Arrival Time' : 'Change Arrival Time',
            ),
          ),
      ],
    );
  }
}

// One stall in a checkout with several: its name, its time once set ("Not
// set yet" before), and Set Time or Change.
class _StallLine extends StatelessWidget {
  const _StallLine({super.key, required this.stall, required this.muted});

  final ArrivalStall stall;
  final TextStyle? muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = stall.arriveAround;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stall.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  time == null
                      ? 'Not set yet'
                      : 'Around ${arrivalTimeLabel(context, time)}',
                  key: const ValueKey('order-placed-arrival-time'),
                  style: time == null
                      ? muted
                      : theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                ),
              ],
            ),
          ),
          if (stall.canChange) ...[
            const SizedBox(width: AppSpacing.xs),
            _SetButton(
              stall: stall,
              label: time == null ? 'Set Time' : 'Change',
            ),
          ],
        ],
      ),
    );
  }
}

class _SetButton extends StatelessWidget {
  const _SetButton({required this.stall, required this.label});

  final ArrivalStall stall;
  final String label;

  @override
  Widget build(BuildContext context) => TextButton(
    key: const ValueKey('order-placed-arrival-set'),
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
    ),
    onPressed: stall.busy ? null : stall.onSet,
    child: stall.busy
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label),
  );
}

class _TickPainter extends CustomPainter {
  const _TickPainter({
    required this.progress,
    required this.circleColor,
    required this.tickColor,
  });

  final double progress;
  final Color circleColor;
  final Color tickColor;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    canvas.drawCircle(centre, size.width / 2, Paint()..color = circleColor);
    if (progress <= 0) return;

    final tick = Path()
      ..moveTo(size.width * 0.28, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.67)
      ..lineTo(size.width * 0.73, size.height * 0.37);
    final drawn = Path();
    var remaining = progress;
    for (final metric in tick.computeMetrics()) {
      final length = metric.length * remaining.clamp(0, 1);
      drawn.addPath(metric.extractPath(0, length), Offset.zero);
      remaining = 0;
    }
    canvas.drawPath(
      drawn,
      Paint()
        ..color = tickColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.09
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.circleColor != circleColor ||
      oldDelegate.tickColor != tickColor;
}

class OrderSummaryCard extends StatelessWidget {
  const OrderSummaryCard({super.key, required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final address = order.pickupAddress;
    final name = Text(
      '${order.quantity} x ${order.itemName}',
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleMedium,
    );
    final priceStyle = theme.textTheme.titleMedium?.copyWith(
      color: colors.primary,
      fontWeight: FontWeight.w800,
    );
    final price = moneyLabel(order.totalPrice);

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      // The photo is at least square and as tall as the text beside it.
      // The price sits beside the name, or under it when that would leave
      // the name less than half the text width.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textWidth =
              constraints.maxWidth - FoodThumbnail.fillSize - AppSpacing.sm;
          final priceWidth = (TextPainter(
            text: TextSpan(text: price, style: priceStyle),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout()).width;
          final sideBySide =
              textWidth - priceWidth - AppSpacing.sm >= textWidth / 2;
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FoodThumbnail.fill(
                  key: const ValueKey('order-photo'),
                  category: order.category,
                  imageUrl: order.imageThumbUrl,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sideBySide)
                        Row(
                          key: const ValueKey('order-price-beside'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: name),
                            const SizedBox(width: AppSpacing.sm),
                            Text(price, style: priceStyle),
                          ],
                        )
                      else ...[
                        name,
                        Text(
                          price,
                          key: const ValueKey('order-price-below'),
                          style: priceStyle,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xs),
                      _Line(
                        icon: Icons.storefront_outlined,
                        text: order.stallName,
                      ),
                      if (address != null)
                        _Line(icon: Icons.location_on_outlined, text: address),
                      _Line(
                        icon: Icons.schedule,
                        text: pickupRangeLabel(
                          context,
                          order.pickupStart,
                          order.pickupEnd,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.textMuted),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}
