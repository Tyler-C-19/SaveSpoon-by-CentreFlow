import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../listings/domain/listing.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../../orders/presentation/widgets/order_card.dart';
import '../../../orders/presentation/widgets/order_status_chip.dart';
import '../../../reports/domain/report_options.dart';
import '../../../reports/presentation/widgets/report_sheet.dart';
import '../../data/vendor_order_repository.dart';
import '../../domain/order_group.dart';
import '../../domain/vendor_order.dart';
import '../widgets/collect_dialog.dart';
import '../widgets/today_summary.dart';
import '../widgets/vendor_cancel_dialog.dart';
import '../widgets/vendor_order_card.dart';

// One order, or everything a customer ordered together from this stall,
// with the stall's actions.
class VendorOrderDetailsPage extends StatefulWidget {
  const VendorOrderDetailsPage({super.key, required this.orderId});

  final String orderId;

  @override
  State<VendorOrderDetailsPage> createState() => _VendorOrderDetailsPageState();
}

class _VendorOrderDetailsPageState extends State<VendorOrderDetailsPage> {
  OrderGroup? _group;
  String? _error;
  String? _busy;
  // Which bar button is running: 'confirm' or 'cancel'.
  String? _action;
  // The running action has taken long enough to show a spinner. Quick ones
  // show none, so the button doesn't change just before the bar does.
  bool _slow = false;
  Timer? _slowTimer;
  static const Duration _spinnerAfter = Duration(milliseconds: 600);

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  VendorOrderRepository get _repository => VendorOrderRepository.of(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final group = await _repository.fetchGroup(widget.orderId);
      openedVendorOrders.addAll(group.orders.map((order) => order.id));
      if (!mounted) return;
      setState(() {
        _group = group;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_group == null) {
        setState(() => _error = e.message);
      } else {
        _say(e.message);
      }
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(
    String key,
    Future<String> Function() run, {
    String? action,
  }) async {
    setState(() {
      _busy = key;
      _action = action;
    });
    _slowTimer?.cancel();
    _slowTimer = Timer(_spinnerAfter, () {
      if (mounted) setState(() => _slow = true);
    });
    String message;
    try {
      message = await run();
    } on ApiException catch (e) {
      message = e.message;
    }
    // The page reloads before the buttons come back, so the order and its
    // buttons change together, once.
    if (mounted) await _load();
    _slowTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _busy = null;
      _action = null;
      _slow = false;
    });
    _say(message);
  }

  static String _confirmed(int count) => count == 0
      ? 'Nothing was waiting to be confirmed.'
      : count == 1
      ? 'Order confirmed.'
      : '$count orders confirmed.';

  Future<void> _confirmOne(VendorOrder order) => _run(
    order.id,
    action: 'confirm',
    () async => _confirmed((await _repository.confirm(order.id)).length),
  );

  Future<void> _confirmAll(OrderGroup group) {
    final target = group.confirmableAt(DateTime.now()).first;
    return _run(
      'all',
      action: 'confirm',
      () async => _confirmed(
        (await _repository.confirm(target.id, wholeGroup: true)).length,
      ),
    );
  }

  Future<void> _cancelOne(OrderGroup group, VendorOrder order) async {
    final choice = await showVendorCancelDialog(
      context,
      orders: [order],
      customerName: group.customerName,
      sameItemOthers: order.otherOpenForItem,
    );
    if (choice == null || !mounted) return;
    await _run(
      order.id,
      action: 'cancel',
      () async => cancelledMessage(
        await _repository.cancel(
          order.id,
          reason: choice.reason,
          alsoSameItem: choice.alsoSameItem,
        ),
      ),
    );
  }

  Future<void> _cancelAll(OrderGroup group) async {
    final open = group.cancellableAt(DateTime.now());
    final choice = await showVendorCancelDialog(
      context,
      orders: open,
      customerName: group.customerName,
      sameItemOthers: open.fold(
        0,
        (sum, order) => sum + order.otherOpenForItem,
      ),
    );
    if (choice == null || !mounted) return;
    await _run(
      'all',
      action: 'cancel',
      () async => cancelledMessage(
        await _repository.cancel(
          open.first.id,
          reason: choice.reason,
          wholeGroup: true,
          alsoSameItem: choice.alsoSameItem,
        ),
      ),
    );
  }

  int? _seenVersion;

  // A push about the stall's orders (a new order, a cancel, an arrival time)
  // reloads the page, so a customer's change shows while it is open.
  void _watchPushes() {
    final version = context.select<NotificationsController?, int>(
      (controller) => controller?.ordersVersion ?? 0,
    );
    final seen = _seenVersion;
    _seenVersion = version;
    if (seen != null && seen != version) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _busy == null) _load();
      });
    }
  }

  static String _collected(int count) => count == 0
      ? 'Nothing was left to collect.'
      : count == 1
      ? 'Order collected.'
      : '$count orders collected.';

  // Mark Collected: one item, or with [wholeGroup] every open item
  // of the checkout.
  Future<void> _collect(
    OrderGroup group,
    List<VendorOrder> orders, {
    bool wholeGroup = false,
  }) async {
    if (orders.isEmpty) return;
    final ok = await showCollectDialog(
      context,
      orders: orders,
      customerName: group.customerName,
    );
    if (!ok || !mounted) return;
    await _run(
      wholeGroup || !group.isGroup ? 'collect' : orders.first.id,
      () async => _collected(
        (await _repository.collect(
          orders.first.id,
          wholeGroup: wholeGroup,
        )).length,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    final group = _group;
    final error = _error;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Order Details'),
        actions: [
          if (group != null && group.orders.isNotEmpty)
            IconButton(
              key: const ValueKey('vendor-order-report'),
              tooltip: 'Report Customer',
              icon: const Icon(Icons.outlined_flag),
              onPressed: () => showReportSheet(
                context,
                types: const [ReportType.user],
                orderId: group.orders.first.id,
                subject: reportSubject(group.customerName, null),
              ),
            ),
        ],
      ),
      // The page scrolls on under the buttons, fading into them.
      extendBody: true,
      body: group == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: LoadError(message: error, onRetry: _retry),
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              // Built inside the body, so its bottom padding includes the
              // button bar the page scrolls under.
              child: Builder(builder: (context) => _details(context, group)),
            ),
      bottomNavigationBar: group == null ? null : _bottom(group),
    );
  }

  static const double _barFade = 24;

  // The button bar with a soft edge above it. When the last action goes,
  // such as when the customer cancels, the bar fades while it closes down.
  Widget _bottom(OrderGroup group) {
    final bar = _actionBar(group);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TodaySummaryCard.change;
    final page = Theme.of(context).scaffoldBackgroundColor;
    return GlideSize(
      duration: duration,
      alignment: Alignment.bottomCenter,
      child: AnimatedSwitcher(
        duration: duration,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.bottomCenter,
          children: [...previous, ?current],
        ),
        child: bar == null
            ? const SizedBox(
                key: ValueKey('vendor-details-no-actions'),
                width: double.infinity,
              )
            : Column(
                key: const ValueKey('vendor-details-bar'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IgnorePointer(
                    child: Container(
                      height: _barFade,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [page.withValues(alpha: 0), page],
                        ),
                      ),
                    ),
                  ),
                  ColoredBox(color: page, child: bar),
                ],
              ),
      ),
    );
  }

  // The order's main actions, pinned under the page like the pickup sheet's
  // collect button: Mark Collected (or Confirm & Collect) full width, then
  // Cancel in red outline at the same height, with Confirm beside it while
  // anything is pending. A checkout's buttons act on all its open items.
  Widget? _actionBar(OrderGroup group) {
    final now = DateTime.now();
    final confirmable = group.confirmableAt(now);
    final cancellable = group.cancellableAt(now);
    final collectable = group.collectable;
    if (confirmable.isEmpty && cancellable.isEmpty && collectable.isEmpty) {
      return null;
    }
    final ended = endedPickup(collectable, now);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final all = group.isGroup;
    final key = all ? 'all' : group.first.id;
    final running = _busy == key && _slow;
    const spinner = SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    // Labels shrink rather than wrap, so a pair keeps one height.
    Widget label(String text) =>
        FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
    final confirmLabel = all
        ? 'Confirm All (${confirmable.length})'
        : 'Confirm Order';
    final cancelLabel = all
        ? 'Cancel All (${cancellable.length})'
        : 'Cancel Order';
    void onConfirm() =>
        all ? _confirmAll(group) : _confirmOne(confirmable.first);
    final cancel = OutlinedButton(
      key: const ValueKey('vendor-details-cancel'),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.error,
        side: BorderSide(color: colors.error.withValues(alpha: 0.6)),
      ),
      onPressed: () =>
          all ? _cancelAll(group) : _cancelOne(group, cancellable.first),
      child: running && _action == 'cancel' ? spinner : label(cancelLabel),
    );
    final confirm = OutlinedButton(
      key: const ValueKey('vendor-details-confirm'),
      onPressed: onConfirm,
      child: running && _action == 'confirm' ? spinner : label(confirmLabel),
    );
    final main = collectLabel(collectable, all: all);
    // Under the main button: Cancel, with Confirm beside it while anything is
    // still pending.
    final Widget? secondary = cancellable.isNotEmpty && confirmable.isNotEmpty
        ? Row(
            children: [
              Expanded(child: cancel),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: confirm),
            ],
          )
        : cancellable.isNotEmpty
        ? cancel
        : confirmable.isNotEmpty
        ? confirm
        : null;
    final buttons = Column(
      // A new set of buttons, such as after Confirm, fades in as a whole.
      key: ValueKey(
        '$main|${confirmable.isEmpty ? '' : confirmLabel}|'
        '${cancellable.isEmpty ? '' : cancelLabel}',
      ),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const ValueKey('vendor-details-collect'),
          onPressed: () => all
              ? _collect(group, collectable, wholeGroup: true)
              : _collect(group, collectable),
          icon: _busy == 'collect' && _slow
              ? spinner
              : const Icon(Icons.check_circle_outline),
          label: Text(main),
        ),
        if (secondary != null) ...[
          const SizedBox(height: AppSpacing.sm),
          secondary,
        ],
      ],
    );
    // While an action runs, the buttons keep their look but take no taps,
    // so the bar doesn't flash grey and back.
    return IgnorePointer(
      ignoring: _busy != null,
      child: SafeArea(
        child: Padding(
          key: ValueKey(
            all
                ? 'vendor-details-all-actions'
                : 'vendor-details-single-actions',
          ),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FoldSwitcher(
                child: ended == null
                    ? const SizedBox(
                        key: ValueKey('vendor-details-not-ended'),
                        width: double.infinity,
                      )
                    : Padding(
                        key: const ValueKey('vendor-details-ended'),
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.info_outline,
                              size: 16,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                'Pickup ended at '
                                '${pickupEndLabel(context, ended)}. '
                                'You can still mark it collected.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              // Nothing slides or resizes: the old buttons fade out, then
              // the new ones fade in where they were.
              AnimatedSwitcher(
                duration: _changeDuration(context),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: CurvedAnimation(
                    parent: animation,
                    curve: const Interval(0.5, 1, curve: Curves.easeInOut),
                  ),
                  child: child,
                ),
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    for (final old in previous) IgnorePointer(child: old),
                    ?current,
                  ],
                ),
                child: buttons,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Slow enough to read as one calm change: half to fade out, half to fade in.
  static const Duration _barChange = Duration(milliseconds: 560);

  Duration _changeDuration(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : _barChange;

  Widget _details(BuildContext context, OrderGroup group) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final placed = group.placedAt;
    final arrive = group.arriveAround;
    final busy = _busy != null;
    final change = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TodaySummaryCard.change;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        _Section(
          title: 'Order Summary',
          // A checkout's overall status; a single order's sits beside its
          // item name instead, like the order cards.
          trailing: group.isGroup
              ? OrderStatusChip(stage: group.stageAt(now))
              : null,
          // Two columns, like the customer Order Details: Order Number |
          // Ordered, Pickup Time | Arrival Time, the customer on their own,
          // then Total | Payment.
          children: [
            _FieldPair(
              _Field(
                key: const ValueKey('vendor-details-ref'),
                icon: Icons.tag,
                label: 'Order Number',
                value: group.first.ref,
                strong: true,
              ),
              placed == null
                  ? null
                  : _Field(
                      key: const ValueKey('vendor-details-ordered'),
                      icon: Icons.event_outlined,
                      label: 'Ordered',
                      value: orderPlacedLabel(context, placed, now: now),
                    ),
            ),
            _FieldPair(
              group.sharesPickup
                  ? _Field(
                      key: const ValueKey('vendor-details-pickup'),
                      icon: Icons.schedule,
                      label: 'Pickup Time',
                      value: pickupRangeLabel(
                        context,
                        group.first.pickupStart,
                        group.first.pickupEnd,
                      ),
                    )
                  : null,
              // Closes up once nothing is left to collect, such as when the
              // customer cancels while the page is open.
              GlideSize(
                duration: change,
                alignment: Alignment.topLeft,
                child: group.orders.any((order) => order.isOpen)
                    ? _Field(
                        key: const ValueKey('vendor-details-arrival'),
                        icon: Icons.directions_walk,
                        label: 'Arrival Time',
                        value: arrive == null
                            ? 'No arrival time given'
                            : arrivalLabel(context, arrive),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ),
            _Field(
              key: const ValueKey('vendor-details-customer'),
              icon: Icons.person_outline,
              label: 'Customer',
              value: group.customerName,
            ),
            const Divider(height: AppSpacing.lg),
            _FieldPair(
              _Field(
                key: const ValueKey('vendor-details-total'),
                icon: Icons.receipt_long_outlined,
                label: group.isGroup ? 'Total for All Items' : 'Total Price',
                value: moneyLabel(group.totalPrice),
                highlight: true,
              ),
              _Field(
                key: const ValueKey('vendor-details-payment'),
                icon: Icons.payments_outlined,
                label: 'Payment Method',
                value: group.paymentMethodShortText,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          itemsHeading(group),
          key: const ValueKey('vendor-details-items-count'),
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final order in group.orders)
          _ItemTile(
            key: ValueKey('vendor-item-${order.id}'),
            order: order,
            now: now,
            showPickup: !group.sharesPickup,
            busy: _busy == order.id,
            enabled: !busy,
            showActions: group.isGroup,
            // A single order's price is the Total above.
            showPrice: group.isGroup,
            // Every item shows its pill beside its name, so
            // confirming or cancelling one never adds pills to the others.
            showStatus: true,
            onConfirm: () => _confirmOne(order),
            onCancel: () => _cancelOne(group, order),
            onCollect: () => _collect(group, [order]),
          ),
      ],
    );
  }
}

// "Item", "3 Items", or "3 Items · 1 cancelled" once some are cancelled.
String itemsHeading(OrderGroup group) {
  if (!group.isGroup) return 'Item';
  final total = '${group.orders.length} Items';
  final cancelled = group.orders
      .where((order) => order.status == 'cancelled')
      .length;
  return cancelled == 0 ? total : '$total · $cancelled cancelled';
}

// The height of an item's buttons line: one small button's 40 px tap area
// (Material's 48 less compact density's 8), so the buttons are never scaled
// down to fit it.
const double _actionLine = orderActionHeight + 4;

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    super.key,
    required this.order,
    required this.now,
    required this.showPickup,
    required this.busy,
    required this.enabled,
    required this.showActions,
    required this.onConfirm,
    required this.onCancel,
    required this.onCollect,
    this.showPrice = true,
    this.showStatus = true,
  });

  final VendorOrder order;
  final DateTime now;
  final bool showPickup;
  final bool busy;
  final bool enabled;
  // A checkout's items each get their own buttons.
  final bool showActions;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  // A checkout's confirmed item (or one past its pickup end) gets Collect
  // where Confirm was.
  final VoidCallback onCollect;
  final bool showPrice;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canConfirm = showActions && order.canConfirmAt(now);
    final canCancel = showActions && order.canCancelAt(now);
    final canCollect = showActions && !canConfirm && order.canCollect;
    final cancelled = order.status == 'cancelled';

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      // Measured outside IntrinsicHeight, which can't hold a LayoutBuilder.
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // At least square and as tall as the text, like the cards.
                  FoodThumbnail.fill(
                    category: order.category,
                    imageUrl: order.imageThumbUrl,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showStatus)
                          OrderTitleRow(
                            key: ValueKey('vendor-item-title-${order.id}'),
                            stage: order.stageAt(now),
                            animateChange: true,
                            chipMaxWidth: orderChipMaxWidth(box.maxWidth),
                            title: Text(
                              order.itemName,
                              style: theme.textTheme.titleMedium,
                            ),
                          )
                        else
                          Text(
                            order.itemName,
                            style: theme.textTheme.titleMedium,
                          ),
                        const SizedBox(height: AppSpacing.xs),
                        OrderLine(
                          icon: Icons.shopping_bag_outlined,
                          text: showPrice
                              ? 'Quantity: ${order.quantity} · ${moneyLabel(order.totalPrice)}'
                              : 'Quantity: ${order.quantity}',
                        ),
                        if (showPickup && !cancelled)
                          OrderLine(
                            icon: Icons.schedule,
                            text: pickupRangeLabel(
                              context,
                              order.pickupStart,
                              order.pickupEnd,
                            ),
                          ),
                        if (cancelled && !showActions)
                          OrderLine(
                            key: ValueKey('vendor-item-reason-${order.id}'),
                            icon: Icons.info_outline,
                            text: cancelledItemLabel(order),
                          ),
                        // A checkout's items end with one line for their
                        // buttons, or the reason once cancelled, pushed down
                        // level with the bottom of the photo and
                        // always one button's height, so items never shift
                        // when another one changes. The buttons' line has a
                        // fixed height: IntrinsicHeight measures shrink-to-fit
                        // buttons as if they wrapped onto two lines.
                        if (showActions) ...[
                          const Spacer(),
                          const SizedBox(height: AppSpacing.xs),
                          if (cancelled)
                            ConstrainedBox(
                              key: ValueKey('vendor-item-actions-${order.id}'),
                              constraints: const BoxConstraints(
                                minHeight: _actionLine,
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: OrderLine(
                                  key: ValueKey(
                                    'vendor-item-reason-${order.id}',
                                  ),
                                  icon: Icons.info_outline,
                                  text: cancelledItemLabel(order),
                                ),
                              ),
                            )
                          else
                            // Buttons at the right end, kept on one line
                            // (shrunk slightly if very narrow).
                            SizedBox(
                              key: ValueKey('vendor-item-actions-${order.id}'),
                              height: _actionLine,
                              width: double.infinity,
                              child: Align(
                                alignment: Alignment.bottomRight,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.bottomRight,
                                  child: OrderActionButtons(
                                    busy: busy,
                                    enabled: enabled,
                                    onCancel: canCancel ? onCancel : null,
                                    onConfirm: canConfirm
                                        ? onConfirm
                                        : canCollect
                                        ? onCollect
                                        : null,
                                    confirmLabel: canConfirm
                                        ? 'Confirm'
                                        : 'Collect',
                                    cancelKey: ValueKey(
                                      'vendor-item-cancel-${order.id}',
                                    ),
                                    confirmKey: ValueKey(
                                      canConfirm
                                          ? 'vendor-item-confirm-${order.id}'
                                          : 'vendor-item-collect-${order.id}',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.trailing});

  final String title;
  final List<Widget> children;
  final Widget? trailing;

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
          // The status pill sits at the right edge, level with the title.
          Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Align(
                    key: const ValueKey('vendor-details-status'),
                    alignment: Alignment.centerRight,
                    child: trailing!,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          ...children,
        ],
      ),
    );
  }
}

// Two fields side by side, each half the width, top-aligned so a value that
// wraps to two lines (a long payment status, "No arrival time given") only
// makes its own row taller. A missing field leaves its half empty, so the
// columns stay lined up; with both missing nothing shows.
class _FieldPair extends StatelessWidget {
  const _FieldPair(this.first, this.second);

  final Widget? first;
  final Widget? second;

  @override
  Widget build(BuildContext context) {
    final shown = [?first, ?second];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: shown.first),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: shown.length > 1 ? shown.last : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.highlight = false,
    this.strong = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool highlight;
  // Bold, for the order number read out at the counter.
  final bool strong;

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
                // A new value, such as a changed arrival time, fades across.
                AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : TodaySummaryCard.change,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topLeft,
                    children: [...previous, ?current],
                  ),
                  child: Text(
                    value,
                    key: ValueKey(value),
                    style: highlight
                        ? theme.textTheme.titleMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          )
                        : strong
                        ? theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onSurface,
                          )
                        : theme.textTheme.bodyMedium?.copyWith(
                            color: AppColors.textMuted,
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
