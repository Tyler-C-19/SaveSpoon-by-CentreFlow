import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/presentation/widgets/food_thumbnail.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../orders/presentation/widgets/order_card.dart';
import '../../domain/order_group.dart';
import '../../domain/vendor_order.dart';
import 'today_summary.dart';

// A bundle card names at most this many items, then "… N more".
const int _itemLines = 2;

String arrivalLabel(BuildContext context, DateTime time) =>
    'Arriving around ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time))}';

// Who cancelled: "Cancelled by you", "Cancelled by SaveSpoon" or "Cancelled by
// customer".
String cancelledByLabel(VendorOrder order) => order.cancelledBySaveSpoon
    ? 'Cancelled by SaveSpoon'
    : order.cancelledByStall
    ? 'Cancelled by you'
    : 'Cancelled by customer';

// "Cancelled by customer: Changed their mind", "Cancelled by you: Sold out",
// or just who cancelled when no reason was given.
String cancelledLabel(VendorOrder order) {
  final reason = order.reasonText();
  final who = cancelledByLabel(order);
  return reason == null ? who : '$who: $reason';
}

// A cancelled item paid by card says its refund too, so a bundle where only one
// item was cancelled shows that item was refunded: "Cancelled: Sold out ·
// Refunded".
String cancelledItemLabel(VendorOrder order) => switch (order.paymentStatus) {
  'refunded' || 'refund_pending' when order.paymentMethod == 'card' =>
    '${cancelledLabel(order)} · ${order.paymentLabelText}',
  _ => cancelledLabel(order),
};

// One line for a card whose orders were all cancelled: the shared reason;
// for different reasons, who cancelled them all ("Cancelled by customer"),
// or "Cancelled" when the stall cancelled some and the customer others.
String cancelledGroupLabel(OrderGroup group) {
  final labels = {for (final order in group.orders) cancelledLabel(order)};
  if (labels.length == 1) return labels.first;
  final who = {for (final order in group.orders) cancelledByLabel(order)};
  return who.length == 1 ? who.first : 'Cancelled';
}

// What decides a card's layout: which items it lists, and whether it is a
// bundle. When this changes (a cancel can turn a two-item bundle in Upcoming
// into a single order), the card fades from the old layout to the new one
// while its height glides, instead of jumping. A status
// or button change alone keeps the layout and changes in place.
String vendorCardShape(OrderGroup group) => [
  group.isGroup,
  group.orders.every((o) => o.status == 'cancelled'),
  for (final order in group.orders) order.id,
].join('|');

// "Mee Goreng", or "Mee Goreng & 1 more" for a checkout's orders. The count
// stays the whole checkout, since the card still lists cancelled items, but
// the name is the first item still to collect, so a cancelled item never
// leads the title. When every item is cancelled, the first one leads.
String orderGroupTitle(OrderGroup group) {
  final (name, more) = _titleParts(group);
  return '$name$more';
}

(String, String) _titleParts(OrderGroup group) {
  final lead = group.orders.firstWhere(
    (order) => order.status != 'cancelled',
    orElse: () => group.first,
  );
  final more = group.orders.length - 1;
  return (lead.itemName, more > 0 ? ' & $more more' : '');
}

// The card title within [orderTitleMaxLines] lines. A name too long for that
// is shortened with "…" before " & N more", so the count always shows.
class OrderGroupTitle extends StatelessWidget {
  const OrderGroupTitle({super.key, required this.group, this.style});

  final OrderGroup group;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final (name, more) = _titleParts(group);
    if (more.isEmpty) {
      return Text(
        name,
        key: const ValueKey('vendor-order-title'),
        maxLines: orderTitleMaxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return _BundleTitle(
      key: const ValueKey('vendor-order-title'),
      group: group,
      style: style,
    );
  }
}

class _BundleTitle extends LeafRenderObjectWidget {
  const _BundleTitle({super.key, required this.group, this.style});

  final OrderGroup group;
  final TextStyle? style;

  TextStyle _style(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(style);

  @override
  RenderObject createRenderObject(BuildContext context) {
    final (name, more) = _titleParts(group);
    return RenderGroupTitle(
      name,
      more,
      _style(context),
      MediaQuery.textScalerOf(context),
      Directionality.of(context),
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderGroupTitle renderObject) {
    final (name, more) = _titleParts(group);
    renderObject
      ..name = name
      ..more = more
      ..style = _style(context)
      ..textScaler = MediaQuery.textScalerOf(context)
      ..textDirection = Directionality.of(context);
  }
}

class RenderGroupTitle extends RenderBox {
  RenderGroupTitle(
    this._name,
    this._more,
    this._style,
    this._textScaler,
    this._textDirection,
  );

  final TextPainter _painter = TextPainter(
    maxLines: orderTitleMaxLines,
    ellipsis: '…',
  );

  String _name;
  set name(String value) => _set(_name != value, () => _name = value);
  String _more;
  set more(String value) => _set(_more != value, () => _more = value);
  TextStyle _style;
  set style(TextStyle value) => _set(_style != value, () => _style = value);
  TextScaler _textScaler;
  set textScaler(TextScaler value) =>
      _set(_textScaler != value, () => _textScaler = value);
  TextDirection _textDirection;
  set textDirection(TextDirection value) =>
      _set(_textDirection != value, () => _textDirection = value);

  void _set(bool changed, VoidCallback apply) {
    if (!changed) return;
    apply();
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  // The text shown at [width]: the whole title when it fits, otherwise the
  // longest start of the name that fits with "…" and the count after it.
  String textFor(double width) {
    bool fits(String text) {
      _layout(text, width);
      return !_painter.didExceedMaxLines;
    }

    final whole = '$_name$_more';
    if (_more.isEmpty || fits(whole)) return whole;
    var low = 0;
    var high = _name.length;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (fits('${_name.substring(0, mid).trimRight()}…$_more')) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return '${_name.substring(0, low).trimRight()}…$_more';
  }

  void _layout(String text, double width) {
    _painter
      ..text = TextSpan(text: text, style: _style)
      ..textScaler = _textScaler
      ..textDirection = _textDirection
      ..layout(maxWidth: width);
  }

  Size _measure(double width) {
    _layout(textFor(width), width);
    return _painter.size;
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) {
    _layout('$_name$_more', double.infinity);
    return _painter.maxIntrinsicWidth;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _measure(width).height;

  @override
  double computeMaxIntrinsicHeight(double width) => _measure(width).height;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_measure(constraints.maxWidth));

  // What the title reads after layout, for tests and accessibility.
  String text = '';

  @override
  void performLayout() {
    text = textFor(constraints.maxWidth);
    _layout(text, constraints.maxWidth);
    size = constraints.constrain(_painter.size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _layout(text, constraints.maxWidth);
    _painter.paint(context.canvas, offset);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..label = '$_name$_more'
      ..textDirection = _textDirection;
  }

  @override
  void dispose() {
    _painter.dispose();
    super.dispose();
  }
}

// "#A1B2C3 · Aisyah": the reference first and bold, so it is easy to read
// out at the counter. A checkout's orders share one pickup code, so
// the card shows one reference.
class OrderRefLine extends StatelessWidget {
  const OrderRefLine({super.key, required this.group});

  final OrderGroup group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: group.first.ref,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
                letterSpacing: 0.5,
              ),
            ),
            TextSpan(text: ' · ${group.customerName}'),
          ],
        ),
        key: const ValueKey('vendor-order-ref'),
        style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
      ),
    );
  }
}

// Content that opens and fades in when [value] arrives, fades across when it
// changes, and fades while closing up when it goes. Its height animates
// through Align, which IntrinsicHeight can measure.
class _Opening<T extends Object> extends StatefulWidget {
  const _Opening({
    required this.value,
    required this.animate,
    required this.builder,
  });

  final T? value;
  final bool animate;
  // [leaving] while it closes: what it shows is no longer current.
  final Widget Function(T value, bool leaving) builder;

  @override
  State<_Opening<T>> createState() => _OpeningState<T>();
}

class _OpeningState<T extends Object> extends State<_Opening<T>>
    with SingleTickerProviderStateMixin {
  late T? _shown = widget.value;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TodaySummaryCard.change,
    value: widget.value == null ? 0 : 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );

  bool get _moves => widget.animate && !MediaQuery.disableAnimationsOf(context);

  @override
  void didUpdateWidget(_Opening<T> old) {
    super.didUpdateWidget(old);
    final value = widget.value;
    if (value != null) {
      _shown = value;
      _moves ? _controller.forward() : _controller.value = 1;
    } else if (_moves) {
      _controller.reverse().whenComplete(() {
        if (mounted && widget.value == null) setState(() => _shown = null);
      });
    } else {
      _controller.value = 0;
      _shown = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) return const SizedBox(width: double.infinity);
    return SizeTransition(
      sizeFactor: _curve,
      alignment: Alignment.topLeft,
      child: FadeTransition(
        opacity: _curve,
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : TodaySummaryCard.change,
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.passthrough,
            alignment: Alignment.topLeft,
            children: [...previous, ?current],
          ),
          child: SizedBox(
            key: ValueKey(shown),
            width: double.infinity,
            child: widget.builder(shown, widget.value == null),
          ),
        ),
      ),
    );
  }
}

// The tag on a new order's photo.
class NewOrderTag extends StatelessWidget {
  const NewOrderTag({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const ValueKey('vendor-order-new'),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [
          BoxShadow(color: AppColors.cardShadow, blurRadius: 4),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(
          'New',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: colors.onPrimary, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

// How long a new order keeps its "New" tag, unless the stall opens it first.
const Duration newOrderTag = Duration(minutes: 10);

// Orders the stall has opened on this phone since the app started. Opening
// an order takes its "New" tag away.
final Set<String> openedVendorOrders = {};

// When [group]'s "New" tag goes, or null when it has none: an order still to
// collect, placed less than [newOrderTag] ago and not opened yet.
DateTime? newTagUntil(OrderGroup group, DateTime now) {
  final placed = group.placedAt;
  if (placed == null) return null;
  if (group.orders.any((order) => openedVendorOrders.contains(order.id))) {
    return null;
  }
  if (!group.orders.any(
    (order) => order.status == 'pending' || order.status == 'confirmed',
  )) {
    return null;
  }
  final until = placed.add(newOrderTag);
  return until.isAfter(now) ? until : null;
}

// The small order buttons' minimum height. Compact density takes 8 off,
// so they are drawn 28 px tall inside a 40 px tap area.
const double orderActionHeight = 36;

// The small Cancel and Confirm buttons used on order cards and item boxes:
// a matched pair on the right, the same height and shape, red outline for
// Cancel and light green for Confirm.
class OrderActionButtons extends StatelessWidget {
  const OrderActionButtons({
    super.key,
    this.onCancel,
    this.onConfirm,
    this.cancelLabel = 'Cancel',
    this.confirmLabel = 'Confirm',
    this.cancelKey = const ValueKey('vendor-order-cancel'),
    this.confirmKey = const ValueKey('vendor-order-confirm'),
    this.busy = false,
    this.enabled = true,
    this.equalWidth = false,
  });

  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final String cancelLabel;
  final String confirmLabel;
  final Key cancelKey;
  final Key confirmKey;
  final bool busy;
  final bool enabled;
  // Both buttons take the wider one's width, on one line at the right (for
  // Cancel All / Confirm All, whose labels differ in length).
  final bool equalWidth;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final active = enabled && !busy;
    final label = Theme.of(context).textTheme.labelMedium
        ?.copyWith(fontWeight: FontWeight.w700);
    final cancel = onCancel == null
        ? null
        : OutlinedButton(
            key: cancelKey,
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.error,
              side: BorderSide(color: colors.error.withValues(alpha: 0.6)),
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, orderActionHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + AppSpacing.xs,
              ),
              textStyle: label,
            ),
            onPressed: active ? onCancel : null,
            child: Text(cancelLabel, maxLines: 1),
          );
    final confirm = onConfirm == null
        ? null
        : FilledButton.tonal(
            key: confirmKey,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, orderActionHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + AppSpacing.xs,
              ),
              textStyle: label,
            ),
            onPressed: active ? onConfirm : null,
            child: busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(confirmLabel, maxLines: 1),
          );

    if (equalWidth && cancel != null && confirm != null) {
      return Align(
        alignment: Alignment.centerRight,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: IntrinsicWidth(
            child: Row(
              children: [
                Expanded(child: cancel),
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: confirm),
              ],
            ),
          ),
        ),
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [?cancel, ?confirm],
    );
  }
}

// One order, or the orders a customer placed together, as a card in the
// stall's Orders tab. Laid out like the customer's My Orders card.
class VendorOrderCard extends StatelessWidget {
  const VendorOrderCard({
    super.key,
    required this.group,
    required this.now,
    required this.onOpen,
    this.onConfirm,
    this.onCancel,
    this.busy = false,
    this.showPlacedDate = false,
    this.animate = true,
  });

  final OrderGroup group;
  final DateTime now;
  final VoidCallback onOpen;
  // Shown while something in the card can still be confirmed or cancelled.
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;
  final bool busy;
  final bool showPlacedDate;
  // Off for changes the vendor didn't watch happen (see the Orders tab), so
  // a new layout shows at once.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final first = group.first;
    final placed = group.placedAt;
    final arrive = group.arriveAround;
    final allCancelled = group.orders.every((o) => o.status == 'cancelled');
    final isNew = newTagUntil(group, now) != null;
    final confirmable = group.confirmableAt(now).length;
    final canConfirm = onConfirm != null && confirmable > 0;
    final canCancel = onCancel != null && group.cancellableAt(now).isNotEmpty;
    final placedText = placed == null
        ? null
        : showPlacedDate
        ? orderPlacedLabel(context, placed, now: now)
        : orderPlacedTimeLabel(context, placed);

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: _Reshape(
            shape: vendorCardShape(group),
            animate: animate,
            child: Padding(
              key: ValueKey('vendor-card-shape:${vendorCardShape(group)}'),
              padding: const EdgeInsets.all(AppSpacing.sm),
              // Measured outside IntrinsicHeight, which can't hold a
              // LayoutBuilder.
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The photo is at least square and as tall as the text.
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // A new order's photo carries a "New" tag in its
                          // corner, which fades away.
                          Stack(
                            children: [
                              FoodThumbnail.fill(
                                category: first.category,
                                imageUrl: first.imageThumbUrl,
                              ),
                              Positioned(
                                top: 4,
                                left: 4,
                                child: AnimatedSwitcher(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : TodaySummaryCard.change,
                                  child: isNew
                                      ? const NewOrderTag()
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                OrderTitleRow(
                                  stage: group.stageAt(now),
                                  chipMaxWidth: orderChipMaxWidth(box.maxWidth),
                                  title: OrderGroupTitle(
                                    group: group,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ),
                                OrderRefLine(group: group),
                                if (group.isGroup) ...[
                                  for (final order in group.orders.take(
                                    _itemLines,
                                  ))
                                    OrderLine(
                                      key: ValueKey(
                                        'vendor-order-item-${order.id}',
                                      ),
                                      icon: Icons.shopping_bag_outlined,
                                      maxLines: 1,
                                      text:
                                          '${order.quantity} x ${order.itemName}'
                                          '${order.status == 'cancelled' && !allCancelled ? ' · ${cancelledItemLabel(order)}' : ''}',
                                    ),
                                  if (group.orders.length > _itemLines)
                                    OrderLine(
                                      key: const ValueKey('vendor-order-more'),
                                      icon: Icons.more_horiz,
                                      text:
                                          '… ${group.orders.length - _itemLines} more',
                                    ),
                                ] else
                                  OrderLine(
                                    icon: Icons.shopping_bag_outlined,
                                    text: 'Quantity: ${first.quantity}',
                                  ),
                                // Once cancelled, the pickup time no longer matters,
                                // so the reason takes its place.
                                if (allCancelled)
                                  OrderLine(
                                    key: const ValueKey('vendor-order-reason'),
                                    icon: Icons.cancel_outlined,
                                    text: cancelledGroupLabel(group),
                                  )
                                else
                                  OrderLine(
                                    icon: Icons.schedule,
                                    text: group.sharesPickup
                                        ? pickupRangeLabel(
                                            context,
                                            first.pickupStart,
                                            first.pickupEnd,
                                          )
                                        : 'Pickup times differ',
                                  ),
                                // Opens and fades in, fades across or
                                // closes and fades out when the customer
                                // sets, changes or clears it.
                                _Opening<String>(
                                  value:
                                      arrive != null &&
                                          group.orders.any(
                                            (o) => o.isActiveAt(now),
                                          )
                                      ? arrivalLabel(context, arrive)
                                      : null,
                                  animate: animate,
                                  builder: (text, _) => OrderLine(
                                    key: const ValueKey('vendor-order-arrival'),
                                    icon: Icons.directions_walk,
                                    text: text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Divider(height: 1, color: colors.outlineVariant),
                    const SizedBox(height: AppSpacing.sm),
                    OrderTotalRow(
                      key: const ValueKey('vendor-order-placed'),
                      placedText: placedText,
                      total: group.totalPrice,
                      paymentText: group.paymentMethodText,
                    ),
                    // Small actions on the right, so the card stays a card.
                    // Closes up when nothing is left to confirm or cancel.
                    _Opening<(bool, bool, int)>(
                      value: canConfirm || canCancel
                          ? (canConfirm, canCancel, confirmable)
                          : null,
                      animate: animate,
                      builder: (shown, leaving) => Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: OrderActionButtons(
                          busy: busy,
                          enabled: !leaving,
                          onCancel: shown.$2 ? (onCancel ?? () {}) : null,
                          onConfirm: shown.$1 ? (onConfirm ?? () {}) : null,
                          cancelLabel: group.isGroup ? 'Cancel All' : 'Cancel',
                          confirmLabel: group.isGroup
                              ? 'Confirm All (${shown.$3})'
                              : 'Confirm',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Fades a card from its old layout to its new one while its height glides
// (500 ms, like the summary's rolls). A layout change the vendor didn't watch
// rebuilds this part afresh in its new layout instead, since an
// AnimatedSwitcher and AnimatedSize keep the speed they started with and
// can't be told to skip one change.
class _Reshape extends StatefulWidget {
  const _Reshape({
    required this.shape,
    required this.animate,
    required this.child,
  });

  final String shape;
  final bool animate;
  final Widget child;

  @override
  State<_Reshape> createState() => _ReshapeState();
}

class _ReshapeState extends State<_Reshape>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: TodaySummaryCard.change,
    value: 1,
  );
  int _fresh = 0;
  int _glides = 0;

  @override
  void didUpdateWidget(_Reshape oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shape == widget.shape) return;
    if (!widget.animate || MediaQuery.disableAnimationsOf(context)) {
      _fresh++;
      return;
    }
    _glides++;
    _glide.forward(from: 0);
  }

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TodaySummaryCard.change;
    return _GlideHeight(
      key: ValueKey(_fresh),
      progress: _glide,
      glides: _glides,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: TodaySummaryCard.fade,
        switchOutCurve: const Interval(0.3, 1, curve: Curves.easeIn),
        // The old layout takes no room while it fades, so the height glides
        // straight from the old one to the new one.
        layoutBuilder: (current, previous) => Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            for (final old in previous)
              Positioned(top: 0, left: 0, right: 0, child: old),
            ?current,
          ],
        ),
        child: widget.child,
      ),
    );
  }
}

// Follows its child's height at once, except when [glides] goes up: then it
// glides from the height it had to the child's over [progress], clipping
// what doesn't fit yet. Lines inside the card that open or close themselves
// are followed frame by frame, so two height animations never chase.
class _GlideHeight extends SingleChildRenderObjectWidget {
  const _GlideHeight({
    super.key,
    required this.progress,
    required this.glides,
    super.child,
  });

  final Animation<double> progress;
  final int glides;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlideHeight(progress, glides);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGlideHeight renderObject,
  ) {
    renderObject
      ..progress = progress
      ..glides = glides;
  }
}

class _RenderGlideHeight extends RenderProxyBox {
  _RenderGlideHeight(this._progress, this._glides);

  Animation<double> _progress;
  set progress(Animation<double> value) {
    if (value == _progress) return;
    if (attached) _progress.removeListener(markNeedsLayout);
    _progress = value;
    if (attached) _progress.addListener(markNeedsLayout);
  }

  int _glides;
  set glides(int value) {
    if (value == _glides) return;
    _glides = value;
    _from = hasSize ? size.height : null;
    markNeedsLayout();
  }

  double? _from;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _progress.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints, parentUsesSize: true);
    final target = child.size;
    final from = _from;
    if (from == null || _progress.isCompleted) {
      _from = null;
      size = target;
      return;
    }
    final t = Curves.easeInOutCubic.transform(_progress.value);
    size = constraints.constrain(
      Size(target.width, from + (target.height - from) * t),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child!.size.height <= size.height) {
      super.paint(context, offset);
      return;
    }
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      super.paint,
      oldLayer: layer as ClipRectLayer?,
    );
  }
}
