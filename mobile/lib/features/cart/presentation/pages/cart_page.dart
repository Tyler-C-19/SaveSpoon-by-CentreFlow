import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../orders/domain/order.dart';
import '../../../orders/domain/request_id.dart';
import '../../../../core/widgets/dialog_buttons.dart';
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

const String _placeFailed = "Couldn't place your order.";
const String _serverProblem = 'The server had a problem.';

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

  final ScrollController _items = ScrollController();

  @override
  void dispose() {
    _items.dispose();
    super.dispose();
  }

  // Why the order failed, shown over the items at large text, where a strip
  // would cover them.
  ({String text, VoidCallback? retry})? _failure;

  void _orderFailed(String what, String reason, {VoidCallback? onRetry}) {
    if (!_methodScrolls(context)) {
      showFailureSnackBar(
        context,
        what: what,
        reason: reason,
        onRetry: onRetry,
        above: _barHeight,
      );
      return;
    }
    setState(
      () => _failure = (text: failureText(what, reason), retry: onRetry),
    );
    if (!_items.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _items.jumpTo(0);
    } else {
      _items.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _failureNote(({String text, VoidCallback? retry}) failure) => Padding(
    key: const ValueKey('cart-order-failed'),
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: Semantics(
      liveRegion: true,
      child: InfoBox.text(
        failure.text,
        icon: Icons.error_outline_rounded,
        tone: InfoTone.danger,
        action: failure.retry == null
            ? null
            : Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('cart-order-retry'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _busy ? null : failure.retry,
                  child: const Text('Try Again', textAlign: TextAlign.center),
                ),
              ),
      ),
    ),
  );

  // Failure strips float above the pinned checkout bar, never over it.
  double get _barHeight => _barKey.currentContext?.size?.height ?? 0;

  // Messages float just above the bottom bar, so they never cover Place Order.
  void _showMessage(
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) {
    // At very large text the bar can be too tall to float the message above;
    // then it shows over the bar instead.
    final measured = _barKey.currentContext?.size?.height ?? 0;
    final bigText = MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.5;
    final bar = !bigText && measured <= MediaQuery.sizeOf(context).height * 0.3
        ? measured
        : 0.0;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: duration,
          behavior: bar > 0
              ? SnackBarBehavior.floating
              : SnackBarBehavior.fixed,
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
    setState(() {
      _busy = true;
      _failure = null;
    });
    _requestId = null;
    try {
      await action(context.read<CartProvider>());
    } on ApiException catch (e) {
      if (mounted) {
        showFailureSnackBar(
          context,
          what: "Couldn't update your cart.",
          reason: e.message,
          above: _barHeight,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        titlePadding: dialogTitlePadding(context),
        contentPadding: dialogContentPadding(context),
        title: const Text('Clear Your Cart?'),
        content: const Text('This removes every item from your cart.'),
        actionsOverflowAlignment: OverflowBarAlignment.center,
        actions: [
          DialogButtons(
            stacked: true,
            mainFirst: [
              FilledButton(
                key: const ValueKey('clear-cart-confirm'),
                style: AppButtonStyles.dangerFilled(context),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Clear Cart', textAlign: TextAlign.center),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Keep Items', textAlign: TextAlign.center),
              ),
            ],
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
          titlePadding: dialogTitlePadding(context),
          contentPadding: dialogContentPadding(context),
          title: const Text('Remove This Item?'),
          content: Text('${item.itemName} will be removed from your cart.'),
          actionsOverflowAlignment: OverflowBarAlignment.center,
          actions: [
            DialogButtons(
              mainFirst: [
                FilledButton(
                  key: const ValueKey('remove-item-confirm'),
                  style: AppButtonStyles.dangerFilled(context),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Remove', textAlign: TextAlign.center),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Keep Item', textAlign: TextAlign.center),
                ),
              ],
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
      _failure = null;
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
        // cart hasn't changed, and Pay at Pickup still works.
        _requestId = null;
        _orderFailed("Couldn't start the card payment.", e.message);
      } else if (status == null || status >= 500) {
        _orderFailed(
          _placeFailed,
          status == null ? e.message : _serverProblem,
          // The cart may have changed since.
          onRetry: () {
            if (provider.cart case final cart?) _placeOrder(cart);
          },
        );
      } else {
        _requestId = null;
        _orderFailed(_placeFailed, e.message);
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

  // At large text on a short screen the whole bar would hide most items, so
  // the payment method comes after them; the total and Place Order stay
  // pinned.
  static bool _methodScrolls(BuildContext context) =>
      LargeText.isLarge(context) && MediaQuery.sizeOf(context).height < 900;

  void _chooseMethod(PaymentMethod method) => setState(() => _chosen = method);

  Widget _bar(Cart cart) => CheckoutBar(
    key: _barKey,
    total: cart.total,
    method: _method(cart),
    card: _cardChoice(cart),
    showMethod: !_methodScrolls(context),
    onMethodChanged: _chooseMethod,
    placing: _placing,
    onPlaceOrder: _busy || cart.availableItems.isEmpty
        ? null
        : () => _placeOrder(cart),
  );

  // "My Cart" with Clear Cart beside it, shortened to Clear at large text when
  // the two don't fit on one line.
  Widget _headingRow(Text title) => LayoutBuilder(
    builder: (context, box) {
      double width(String text, TextStyle? style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final result = painter.width;
        painter.dispose();
        return result;
      }

      final short =
          LargeText.isLarge(context) &&
          width(title.data!, title.style) +
                  width('Clear Cart', DialogButtons.labelStyle(context)) +
                  AppSpacing.lg >
              box.maxWidth;
      return Row(
        children: [
          Expanded(child: title),
          TextButton(
            key: const ValueKey('cart-clear'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _busy ? null : _confirmClear,
            child: Text(
              short ? 'Clear' : 'Clear Cart',
              semanticsLabel: 'Clear Cart',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    },
  );

  Widget _caption(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      "Items aren't held until you place your order.",
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Text _title(BuildContext context) => Text(
    'My Cart',
    style: Theme.of(context).textTheme.headlineSmall
        ?.copyWith(fontWeight: FontWeight.w800),
  );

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
                if (cart.items.isNotEmpty) _bar(cart),
              ],
            )
          : error != null
          ? _errorView(error, provider)
          : _loadingView(),
    );
  }

  // The heading and its line show while the cart loads, where they will be
  // once it has, so nothing pops in or moves.
  Widget _loadingView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          0,
        ),
        child: _loadingHeading(),
      ),
      const Expanded(child: Center(child: CircularProgressIndicator())),
    ],
  );

  Widget _loadingHeading() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: _title(context),
        ),
      ),
      _caption(context),
    ],
  );

  // The heading and its line stay, with the error centred in the room above the tab bar.
  Widget _errorView(String error, CartProvider provider) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            0,
          ),
          sliver: SliverToBoxAdapter(child: _loadingHeading()),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Center(
              child: LoadError(
                key: const ValueKey('cart-load-error'),
                title: "Couldn't load your cart",
                message: error,
                onRetry: provider.refresh,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(Cart cart) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final title = _title(context);

    if (cart.items.isEmpty) {
      // Centred in the room above the tab bar; kept compact at large text so
      // Browse Food stays in view.
      final large = LargeText.isLarge(context);
      final gap = large ? AppSpacing.sm : AppSpacing.md;
      return CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    "Food you're about to order shows here.",
                    key: const ValueKey('cart-caption'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.all(gap),
              child: Column(
                key: const ValueKey('cart-empty'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.shopping_cart_outlined,
                    size: large ? 40 : 56,
                    color: colors.primary,
                  ),
                  SizedBox(height: gap),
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
                  SizedBox(height: gap),
                  FilledButton.tonal(
                    key: const ValueKey('cart-browse-food'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(160, 48),
                    ),
                    onPressed: () => context.go(AppRoutes.customerHome),
                    child: const Text(
                      'Browse Food',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return ListView(
      controller: _items,
      // Extra room at the end so the last item clears the fade.
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md + 24,
      ),
      children: [
        _headingRow(title),
        _caption(context),
        const SizedBox(height: AppSpacing.md),
        if (_methodScrolls(context))
          if (_failure case final failure?) _failureNote(failure),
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
              child: const Text(
                'Remove Unavailable Items',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        // The total and Place Order sit in the bottom bar.
        if (_methodScrolls(context)) ...[
          if (_cardChoice(cart) case final choice?)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: CheckoutMethod(
                method: _method(cart),
                card: choice,
                onChanged: _placing ? null : _chooseMethod,
              ),
            ),
        ],
      ],
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: InfoBox(
        tone: InfoTone.warning,
        icon: Icons.warning_amber_rounded,
        textStyle: Theme.of(context).textTheme.bodySmall,
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppColors.onWarning),
        ),
      ),
    );
  }
}
