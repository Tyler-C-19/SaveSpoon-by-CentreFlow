import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../orders/domain/order.dart';
import '../../../orders/domain/request_id.dart';
import '../../../orders/presentation/widgets/confirm_order_dialog.dart';
import '../../../payments/data/card_payments.dart';
import '../../../payments/domain/payment.dart';
import '../../../payments/presentation/card_checkout.dart';
import '../../../payments/presentation/pages/payment_processing_page.dart';
import '../../../payments/presentation/widgets/payment_method_picker.dart';
import '../../domain/cart.dart';
import '../providers/cart_provider.dart';
import '../widgets/cart_item_tile.dart';
import '../widgets/cart_stall_heading.dart';
import '../widgets/checkout_bar.dart';

const String _placeFailed = "We couldn't place your order. Please try again.";

class CartPage extends StatefulWidget {
  const CartPage({super.key, required this.onOrdered});

  final void Function(BuildContext context, List<Order> orders) onOrdered;

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  bool _busy = false;
  bool _placing = false;
  String? _requestId;
  // Picked in the bottom bar; until then, the method used last.
  PaymentMethod? _chosen;

  CardChoice? _cardChoice(Cart cart) => context.read<CardPayments?>() == null
      ? null
      : CardChoice(available: cart.cardAvailable, note: cart.cardNote);

  // Card only while every stall takes it; otherwise Pay at Pickup.
  PaymentMethod _method(Cart cart) {
    final wanted = _chosen ?? context.read<CardPayments?>()?.startMethod;
    return wanted == PaymentMethod.card && cart.cardAvailable
        ? PaymentMethod.card
        : PaymentMethod.payAtPickup;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<CartProvider>().refresh();
    });
  }

  final GlobalKey _barKey = GlobalKey();

  // Messages float just above the bottom bar, so they never cover Place Order.
  void _showMessage(
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) {
    final bar = _barKey.currentContext?.size?.height ?? 0;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: duration,
          behavior: bar > 0 ? SnackBarBehavior.floating : null,
          margin: bar > 0
              ? EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  bar + AppSpacing.sm,
                )
              : null,
        ),
      );
  }

  Future<void> _change(Future<void> Function(CartProvider cart) action) async {
    setState(() => _busy = true);
    _requestId = null;
    try {
      await action(context.read<CartProvider>());
    } on ApiException catch (e) {
      if (mounted) _showMessage(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear your cart?'),
        content: const Text('This removes every item from your cart.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep items'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _change((cart) => cart.clearItems());
    }
  }

  Future<void> _removeItem(CartItem item) async {
    if (item.available) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Remove this item?'),
          content: Text('${item.itemName} will be removed from your cart.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep item'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _change((cart) => cart.remove(item.listingId));
  }

  Future<void> _placeOrder(Cart cart) async {
    final available = cart.availableItems;
    final cardPayments = context.read<CardPayments?>();
    final barMethod = _method(cart);
    final method = await showConfirmOrderDialog(
      context,
      lines: [
        for (final item in available)
          OrderLine(
            itemName: item.itemName,
            stallName: item.stallName,
            pickupAddress: item.pickupAddress,
            quantity: item.quantity,
            lineTotal: item.lineTotal,
            pickup: pickupRangeLabel(
              context,
              item.pickupStart!,
              item.pickupEnd!,
            ),
          ),
      ],
      total: cart.total,
      // Chosen in the bottom bar; the dialog only shows it.
      card: _cardChoice(cart),
      fixedMethod: cardPayments == null ? null : barMethod,
    );
    if (method == null || !mounted) return;

    setState(() {
      _busy = true;
      _placing = true;
    });
    final provider = context.read<CartProvider>();
    final requestId = _requestId ??= newRequestId();
    // Card: the processing screen opens at once, before the orders are made
    // and the sheet opens, so nothing looks frozen.
    final processing = method == PaymentMethod.card && cardPayments != null
        ? ProcessingOverlay.show(context)
        : null;
    var tryAgain = false;
    try {
      final placed = await provider.checkout(
        requestId: requestId,
        expectedTotal: cart.total,
        paymentMethod: method,
      );
      _requestId = null;
      await cardPayments?.remember(method);
      final payment = placed.payment;
      if (payment == null || cardPayments == null) {
        await processing?.close();
        await provider.refresh();
        if (mounted) widget.onOrdered(context, placed.orders);
        return;
      }
      // The cart stays as it is until the payment goes through.
      if (!mounted) {
        await processing?.close();
        return;
      }
      final paid = await payByCard(
        context,
        cardPayments,
        payment,
        processing: processing,
        fromCart: true,
        onPaid: (orders) => widget.onOrdered(context, orders),
      );
      tryAgain = paid.tryAgain;
      await provider.refresh();
      if (!mounted) return;
      if (paid.outcome == CardPaymentOutcome.stillConfirming) {
        // Payment Failed has already said why for the other outcomes.
        _showMessage(
          paid.message ?? paymentStillConfirming,
          duration: const Duration(seconds: 8),
        );
      }
    } on ApiException catch (e) {
      await processing?.close();
      if (!mounted) return;
      final status = e.statusCode;
      if (e.code == 'CARD_FAILED') {
        // Stripe couldn't start the payment: say so; the
        // cart is as it was, and Pay at Pickup still works.
        _requestId = null;
        _showMessage(e.message);
      } else if (status == null || status >= 500) {
        _showMessage(_placeFailed);
      } else {
        _requestId = null;
        _showMessage(e.message);
        await provider.refresh();
      }
    } finally {
      // Never left over a page, whatever went wrong.
      processing?.close();
      if (mounted) {
        setState(() {
          _busy = false;
          _placing = false;
        });
      }
    }
    // Try Again on Payment Failed opens the order dialog again.
    final again = context.mounted ? provider.cart : null;
    if (tryAgain && again != null && again.availableItems.isNotEmpty) {
      await _placeOrder(again);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CartProvider>();
    final cart = provider.cart;
    final error = provider.error;

    return SafeArea(
      child: cart != null
          ? Column(
              children: [
                Expanded(
                  // Items fade out just above the floating bar instead of
                  // being cut off.
                  child: ShaderMask(
                    key: const ValueKey('cart-list-fade'),
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white,
                        Colors.white,
                        cart.items.isEmpty ? Colors.white : Colors.transparent,
                      ],
                      stops: [0, (1 - 24 / bounds.height).clamp(0.0, 1.0), 1],
                    ).createShader(bounds),
                    child: RefreshIndicator(
                      onRefresh: provider.refresh,
                      child: _content(cart),
                    ),
                  ),
                ),
                if (cart.items.isNotEmpty)
                  CheckoutBar(
                    key: _barKey,
                    total: cart.total,
                    method: _method(cart),
                    card: _cardChoice(cart),
                    onMethodChanged: (method) =>
                        setState(() => _chosen = method),
                    placing: _placing,
                    onPlaceOrder: _busy || cart.availableItems.isEmpty
                        ? null
                        : () => _placeOrder(cart),
                  ),
              ],
            )
          : error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error, textAlign: TextAlign.center),
                    const SizedBox(height: AppSpacing.sm),
                    TextButton(
                      onPressed: provider.refresh,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }

  Widget _content(Cart cart) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final title = Text(
      'My Cart',
      style: theme.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
      ),
    );

    if (cart.items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          title,
          const SizedBox(height: 96),
          Icon(Icons.shopping_cart_outlined, size: 56, color: colors.primary),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Your cart is empty',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'Add food from Home to order it here.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    return ListView(
      // Extra room at the end so the last item clears the fade.
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md + 24,
      ),
      children: [
        Row(
          children: [
            Expanded(child: title),
            TextButton(
              onPressed: _busy ? null : _confirmClear,
              child: const Text('Clear Cart'),
            ),
          ],
        ),
        Text(
          "Items aren't held until you place your order.",
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (final warning in cart.warnings) _Warning(text: warning),
        for (final group in cart.itemsByStall.entries) ...[
          CartStallHeading(stallName: group.key, items: group.value),
          for (final item in group.value)
            CartItemTile(
              item: item,
              maxQuantity: cart.maxQuantityOf(item),
              onQuantityChanged: _busy
                  ? null
                  : (value) => _change(
                      (cart) => cart.setQuantity(item.listingId, value),
                    ),
              onRemove: _busy ? null : () => _removeItem(item),
            ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (cart.hasUnavailable)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _change((cart) => cart.removeUnavailable()),
              child: const Text('Remove unavailable items'),
            ),
          ),
        // The total and Place Order sit in the bottom bar.
      ],
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.warningPale,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: AppColors.onWarning,
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.onWarning),
            ),
          ),
        ],
      ),
    );
  }
}
