import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../orders/presentation/widgets/collected_tick.dart';
import '../../data/vendor_order_repository.dart';
import '../../domain/order_group.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../listings/domain/listing.dart';
import '../../domain/vendor_order.dart';
import 'collect_dialog.dart';

// How the scanner's pickup sheet closed.
enum PickupSheetResult { collected, notYet, viewOrder }

// After a good scan, so the scanner is more than a way into Order
// Details: who it is, what to hand over, what to take for it, and Mark
// Collected right here over the frozen camera. Collecting plays a green tick
// and closes the sheet so the next customer can be scanned. Dragging it
// down is Not Yet.
Future<PickupSheetResult> showPickupSheet(
  BuildContext context, {
  required OrderGroup group,
  required VendorOrderRepository repository,
  DateTime? now,
}) async {
  // Closed during the tick (drag or Back) still counts as collected.
  var collected = false;
  final result = await showModalBottomSheet<PickupSheetResult>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => PickupSheet(
      group: group,
      repository: repository,
      now: now,
      onCollected: () => collected = true,
    ),
  );
  return result ??
      (collected ? PickupSheetResult.collected : PickupSheetResult.notYet);
}

class PickupSheet extends StatefulWidget {
  const PickupSheet({
    super.key,
    required this.group,
    required this.repository,
    this.now,
    this.onCollected,
  });

  // How long the tick shows before the sheet closes by itself.
  static const Duration doneFor = Duration(milliseconds: 1400);

  final OrderGroup group;
  final VendorOrderRepository repository;
  final DateTime? now;
  final VoidCallback? onCollected;

  @override
  State<PickupSheet> createState() => _PickupSheetState();
}

class _PickupSheetState extends State<PickupSheet> {
  bool _busy = false;
  bool _done = false;
  String? _error;
  Timer? _close;

  @override
  void dispose() {
    _close?.cancel();
    super.dispose();
  }

  Future<void> _collect() async {
    final group = widget.group;
    final orders = group.collectable;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.collect(
        orders.first.id,
        wholeGroup: group.isGroup,
      );
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
      return;
    }
    widget.onCollected?.call();
    if (!mounted) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = false;
      _done = true;
    });
    _close = Timer(PickupSheet.doneFor, () {
      if (mounted) Navigator.of(context).pop(PickupSheetResult.collected);
    });
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        // At most 85% of the screen: a long checkout scrolls its items, and
        // the payment box and buttons always show.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              IgnorePointer(
                ignoring: _done,
                child: AnimatedOpacity(
                  opacity: _done ? 0 : 1,
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  child: _details(context),
                ),
              ),
              if (_done)
                const CollectedTick(
                  key: ValueKey('pickup-sheet-done'),
                  title: 'Collected',
                  message: 'Ready for the next customer.',
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _details(BuildContext context) {
    final theme = Theme.of(context);
    final group = widget.group;
    final orders = group.collectable;
    final ended = endedPickup(orders, widget.now ?? DateTime.now());
    final error = _error;
    final items = orders.fold<int>(0, (sum, order) => sum + order.quantity);
    final total = orders.fold<double>(
      0,
      (sum, order) => sum + order.totalPrice,
    );
    return Column(
      key: const ValueKey('pickup-sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          group.customerName,
          key: const ValueKey('pickup-sheet-name'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '${items == 1 ? '1 item' : '$items items'} · ${moneyLabel(total)}',
          key: const ValueKey('pickup-sheet-summary'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // The items to hand over, in a box that scrolls (with faded edges)
        // when the checkout is long.
        Flexible(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              // Scrolls only when the items don't fit: one item, or a
              // short list, doesn't move or stretch.
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(overscroll: false),
                child: ScrollEdgeFade(
                  child: ListView.separated(
                    key: const ValueKey('pickup-sheet-items'),
                    shrinkWrap: true,
                    physics: const _ScrollWhenNeeded(),
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    itemCount: orders.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      indent: AppSpacing.md,
                      endIndent: AppSpacing.md,
                      color: theme.colorScheme.outlineVariant,
                    ),
                    itemBuilder: (context, i) => _ItemRow(order: orders[i]),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        CollectPaymentBox(orders: orders),
        if (collectConfirms(orders)) ...[
          const SizedBox(height: AppSpacing.sm),
          CollectNote(
            key: const ValueKey('pickup-sheet-confirms'),
            icon: Icons.check_circle_outline,
            text: orders.length == 1
                ? 'This also confirms the order.'
                : 'This also confirms the orders.',
          ),
        ],
        if (ended != null) ...[
          const SizedBox(height: AppSpacing.sm),
          CollectNote(
            key: const ValueKey('pickup-sheet-ended'),
            icon: Icons.info_outline,
            text:
                'Pickup ended at ${pickupEndLabel(context, ended)}. '
                'You can still mark it collected.',
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            key: const ValueKey('pickup-sheet-error'),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.lowStockPale,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Text(
              error,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.lowStock,
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton.icon(
          key: const ValueKey('pickup-sheet-collect'),
          onPressed: _busy ? null : _collect,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check_circle_outline),
          label: Text(collectLabel(orders, all: group.isGroup)),
        ),
        const SizedBox(height: AppSpacing.xs),
        // Side by side, or stacked when there's no room (large text).
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.center,
          children: [
            TextButton(
              key: const ValueKey('pickup-sheet-view'),
              onPressed: _busy
                  ? null
                  : () =>
                        Navigator.of(context).pop(PickupSheetResult.viewOrder),
              child: const Text('View Order Details'),
            ),
            TextButton(
              key: const ValueKey('pickup-sheet-not-yet'),
              style: TextButton.styleFrom(foregroundColor: AppColors.textMuted),
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).pop(PickupSheetResult.notYet),
              child: const Text('Not Yet'),
            ),
          ],
        ),
      ],
    );
  }
}

// One line of the sheet's list: the item, and how many at the right.
class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.order});

  final VendorOrder order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              order.itemName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            '× ${order.quantity}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

// Clamping, and drags are ignored while everything fits.
class _ScrollWhenNeeded extends ClampingScrollPhysics {
  const _ScrollWhenNeeded({super.parent});

  @override
  _ScrollWhenNeeded applyTo(ScrollPhysics? ancestor) =>
      _ScrollWhenNeeded(parent: buildParent(ancestor));

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      position.maxScrollExtent > position.minScrollExtent;
}
