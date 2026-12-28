import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/utils/external_links.dart';
import '../../../../core/widgets/quantity_stepper.dart';
import '../../../orders/data/order_repository.dart';
import '../../../orders/domain/order.dart';
import '../../../orders/domain/request_id.dart';
import '../../../orders/presentation/widgets/confirm_order_dialog.dart';
import '../../../orders/presentation/widgets/list_change.dart';
import '../../../payments/data/card_payments.dart';
import '../../../payments/domain/payment.dart';
import '../../../payments/presentation/card_checkout.dart';
import '../../../payments/presentation/pages/payment_processing_page.dart';
import '../../../payments/presentation/widgets/payment_method_picker.dart';
import '../../../seller_profile/presentation/widgets/pickup_info_row.dart';
import '../../../seller_profile/domain/vendor_info.dart';
import '../../../seller_profile/presentation/widgets/vendor_details_card.dart';
import '../../../seller_profile/presentation/widgets/vendor_pane.dart';
import '../../../reports/domain/report_options.dart';
import '../../../reports/presentation/widgets/report_menu_button.dart';
import '../../data/listing_repository.dart';
import '../providers/listing_changes.dart';
import '../../domain/listing.dart';
import '../widgets/category_picker.dart';
import '../widgets/favourite_button.dart';
import '../widgets/listing_card.dart';
import '../widgets/listing_image.dart';
import 'photo_view_page.dart';
import '../../../../core/widgets/page_messages.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';

const String placeOrderFailed = "Couldn't place your order.";
const String addToCartFailed = "Couldn't add this to your cart.";
const String serverProblem = 'The server had a problem.';

// "RM 12.50" never breaks between the currency and the amount.
String _joined(String money) => money.replaceAll(' ', '\u00A0');

const Set<String> _leavingCodes = {'SOLD_OUT', 'PICKUP_ENDED', 'LISTING_GONE'};

class FoodDetailsPage extends StatefulWidget {
  const FoodDetailsPage({
    super.key,
    required this.listingId,
    required this.onAddToCart,
    required this.onOrdered,
  });

  final String listingId;
  final Future<String> Function(BuildContext context, String id, int quantity)
  onAddToCart;
  final void Function(BuildContext context, List<Order> orders) onOrdered;

  @override
  State<FoodDetailsPage> createState() => _FoodDetailsPageState();
}

class _FoodDetailsPageState extends State<FoodDetailsPage> with AutoRefresh {
  Listing? _listing;
  String? _error;
  int _quantity = 1;
  bool _ordering = false;
  bool _adding = false;
  String? _requestId;
  VendorInfo? _vendorInfo;
  // Why the food can't be ordered, shown in place of the page.
  String? _gone;
  ListingChanges? _changes;

  @override
  void initState() {
    super.initState();
    _changes = context.read<ListingChanges?>()?..addListener(_recheck);
    _load();
  }

  @override
  void dispose() {
    _changes?.removeListener(_recheck);
    super.dispose();
  }

  void _recheck() {
    if (_gone == null) _load(quiet: true);
  }

  // Also checks again when the app comes back to the front, in case a change
  // arrived while it was away.
  @override
  Future<void> autoRefresh() async => _recheck();

  // The page says why the food is unavailable in place of it: as it opens,
  // or when the food goes while it's open. A failed order returns to the
  // previous screen instead.
  void _leave(String message, {bool inPlace = false}) {
    if (!mounted) return;
    if (_listing == null || inPlace) {
      setState(() => _gone = message);
    } else {
      Navigator.of(context).pop(message);
    }
  }

  // Gone when the customer leaves the page.
  void _showMessage(
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) {
    PageMessages.show(
      ScaffoldMessenger.of(context),
      SnackBar(content: Text(message), duration: duration),
    );
  }

  Future<void> _load({bool quiet = false}) async {
    final repository = context.read<ListingRepository>();
    try {
      final listing = await repository.fetchDetails(widget.listingId);
      if (!mounted) return;
      _loadVendor(repository, listing.id);
      final now = DateTime.now();
      if (!listing.isAvailableAt(now)) {
        _leave(listing.unavailableMessageAt(now), inPlace: quiet);
        return;
      }
      setState(() {
        _listing = listing;
        _error = null;
        if (_quantity > listing.quantityAvailable) {
          _quantity = listing.quantityAvailable;
          _requestId = null;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_leavingCodes.contains(e.code)) {
        _leave(e.message, inPlace: quiet);
      } else if (_listing == null) {
        setState(() => _error = e.message);
      } else if (!quiet) {
        _showMessage(e.message);
      }
    } catch (_) {
      if (!mounted) return;
      if (_listing == null) {
        setState(() => _error = ServerMessages.unreadable);
      } else if (!quiet) {
        _showMessage(ServerMessages.unreadable);
      }
    }
  }

  Future<void> _handleFailure(
    ApiException e,
    String what, {
    required VoidCallback onRetry,
  }) async {
    if (_leavingCodes.contains(e.code)) {
      _leave(e.message);
      return;
    }
    final status = e.statusCode;
    // Stripe couldn't start the payment: say so, with Pay at Pickup as the
    // way round. Nothing was ordered.
    if (e.code == 'CARD_FAILED') {
      _requestId = null;
      _showMessage(e.message);
      return;
    }
    if (status == null || status >= 500) {
      showFailureSnackBar(
        context,
        what: what,
        reason: status == null ? e.message : serverProblem,
        onRetry: onRetry,
      );
      return;
    }
    _requestId = null;
    _showMessage(e.message);
    // The stall stopped taking cards meanwhile: the page shows it.
    if (e.code == 'NOT_ENOUGH_STOCK' || e.code == 'CARD_UNAVAILABLE') {
      await _load();
    }
  }

  // Card can pay when the stall takes it and the total is at least RM 2.00.
  CardChoice? _cardChoice(Listing listing, double total) {
    if (context.read<CardPayments?>() == null) return null;
    if (!listing.acceptsCard) {
      final stall = listing.stallName;
      return CardChoice(
        available: false,
        note: stall == null || stall.isEmpty
            ? 'This stall only takes Pay at Pickup.'
            : '$stall only takes Pay at Pickup.',
      );
    }
    if (total < minCardTotal) {
      return const CardChoice(available: false, note: cardMinimumNote);
    }
    return const CardChoice(available: true);
  }

  Future<void> _orderNow(Listing listing) async {
    final total = _quantity * listing.discountedPrice;
    final method = await showConfirmOrderDialog(
      context,
      lines: [
        OrderLine(
          itemName: listing.title,
          stallName: listing.stallName ?? '',
          pickupAddress: listing.pickupAddress,
          quantity: _quantity,
          lineTotal: _quantity * listing.discountedPrice,
          pickup: pickupLabel(context, listing),
        ),
      ],
      total: total,
      card: _cardChoice(listing, total),
      // Starts on the default from My Profile, or the method used last.
      initialMethod:
          context.read<CardPayments?>()?.startMethod ??
          PaymentMethod.payAtPickup,
    );
    if (method == null || !mounted) return;

    setState(() => _ordering = true);
    final requestId = _requestId ??= newRequestId();
    final cardPayments = context.read<CardPayments?>();
    // Card: the processing screen opens at once, before the order is made
    // and the sheet opens, so nothing looks frozen.
    final processing = method == PaymentMethod.card && cardPayments != null
        ? ProcessingOverlay.show(context)
        : null;
    var tryAgain = false;
    try {
      final placed = await context.read<OrderRepository>().place(
        listingId: listing.id,
        quantity: _quantity,
        requestId: requestId,
        paymentMethod: method,
      );
      await cardPayments?.remember(method);
      final payment = placed.payment;
      if (payment == null || cardPayments == null) {
        await processing?.close();
        if (mounted) widget.onOrdered(context, placed.orders);
        return;
      }
      // Paid or not, the next try is a new order.
      _requestId = null;
      if (!mounted) {
        await processing?.close();
        return;
      }
      final paid = await payByCard(
        context,
        cardPayments,
        payment,
        processing: processing,
        onPaid: (orders) => widget.onOrdered(context, orders),
      );
      if (!mounted) return;
      tryAgain = paid.tryAgain;
      if (paid.outcome != CardPaymentOutcome.paid) {
        // Payment Failed has already said why; this covers "still confirming".
        // Reload quietly first, so a load error (the server may be away)
        // never replaces the message before it can be read.
        await _load(quiet: true);
        if (mounted && paid.outcome == CardPaymentOutcome.stillConfirming) {
          _showMessage(
            paid.message ?? paymentStillConfirming,
            duration: const Duration(seconds: 8),
          );
        }
      }
    } on ApiException catch (e) {
      await processing?.close();
      if (mounted) {
        await _handleFailure(
          e,
          placeOrderFailed,
          onRetry: () {
            final again = _listing;
            if (mounted && again != null) _orderNow(again);
          },
        );
      }
    } finally {
      // Never left over a page, whatever went wrong.
      processing?.close();
      if (mounted) setState(() => _ordering = false);
    }
    // Try Again on Payment Failed opens the order dialog again.
    final again = _listing;
    if (tryAgain && mounted && again != null) await _orderNow(again);
  }

  Future<void> _addToCart(Listing listing) async {
    setState(() => _adding = true);
    try {
      final message = await widget.onAddToCart(context, listing.id, _quantity);
      if (mounted) _showMessage(message);
    } on ApiException catch (e) {
      if (mounted) {
        await _handleFailure(
          e,
          addToCartFailed,
          onRetry: () {
            final again = _listing;
            if (mounted && again != null) _addToCart(again);
          },
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final listing = _listing;
    return Scaffold(
      appBar: AppBar(
        // Shrinks a little rather than cut off beside the buttons.
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('Food Details'),
        ),
        actions: [
          if (listing != null)
            FavouriteButton(
              listingId: listing.id,
              size: 48,
              maxSize: kToolbarHeight,
            ),
          if (listing != null)
            ReportMenuButton(
              types: [
                ReportType.listing,
                if (listing.imageUrl != null) ReportType.listingPhoto,
              ],
              listingId: listing.id,
              subject: reportSubject(listing.title, listing.stallName),
            ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: AnimatedSwitcher(
        duration: _swap,
        child: _gone != null
            ? _Gone(key: const ValueKey('gone'), message: _gone!)
            : _body(listing),
      ),
      bottomNavigationBar: listing == null || _barScrolls(context)
          ? null
          : ListChange(leaving: _gone != null, child: _orderBar(listing)),
    );
  }

  // At large text on a short screen a pinned bar would leave only the photo
  // in view, so the bar comes at the end of the page instead.
  static bool _barScrolls(BuildContext context) =>
      LargeText.isLarge(context) && MediaQuery.sizeOf(context).height < 900;

  static const Duration _swap = Duration(milliseconds: 300);

  Widget _body(Listing? listing) {
    return listing != null
        ? _Details(
            listing: listing,
            vendorInfo: _vendorInfo,
            onShowVendor: () => showVendorPane(context, listing: listing),
            footer: _barScrolls(context)
                ? _orderBar(listing, inline: true)
                : null,
          )
        : _error == null
        ? const Center(child: CircularProgressIndicator())
        : Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: LoadError(
                key: const ValueKey('food-details-error'),
                title: "Couldn't load this food",
                message: _error!,
                onRetry: () {
                  setState(() => _error = null);
                  _load();
                },
              ),
            ),
          );
  }

  // Loaded alongside the food so the vendor pane usually opens already filled.
  void _loadVendor(ListingRepository repository, String id) {
    _vendorInfo ??= repository.cachedVendorInfo(id);
    if (repository.isVendorInfoFresh(id)) return;
    repository.fetchVendorInfo(id).then((info) {
      if (mounted) setState(() => _vendorInfo = info);
    }, onError: (_) {});
  }

  // At large text or on a narrow screen the bar packs tighter: the total
  // goes under the quantity, and the buttons drop their icons or stack.
  Widget _orderBar(Listing listing, {bool inline = false}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final busy = _ordering || _adding;
    final large = LargeText.scaleOf(context) >= 1.3;

    QuantityStepper stepper({bool expand = false}) => QuantityStepper(
      value: _quantity,
      max: listing.quantityAvailable,
      expand: expand,
      onChanged: busy
          ? null
          : (value) => setState(() {
              _quantity = value;
              _requestId = null;
            }),
    );
    final totalLabel = Text(
      'Total',
      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
    );
    final money = _joined(moneyLabel(_quantity * listing.discountedPrice));
    final price = Text(
      money,
      key: const ValueKey('details-total'),
      softWrap: false,
      style: theme.textTheme.titleLarge?.copyWith(
        color: colors.primary,
        fontWeight: FontWeight.w800,
      ),
    );
    final total = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [totalLabel, price],
    );
    Widget spinner() => const SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final totalWidth = _textWidth(
          money,
          theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        );
        final sideBySide =
            QuantityStepper.widthOf(context) + AppSpacing.md + totalWidth <=
            width;
        final totalOnOneLine =
            _textWidth('Total', totalLabel.style) +
                AppSpacing.sm +
                totalWidth <=
            width;
        final buttonWidth = (width - AppSpacing.sm) / 2;
        // Measured in the buttons' own text style, with their padding
        // and border, so a label is never cut.
        final buttonStyle =
            theme.outlinedButtonTheme.style?.textStyle?.resolve(const {}) ??
            theme.textTheme.labelLarge;
        final labelWidth = math.max(
          _textWidth('Add to Cart', buttonStyle),
          _textWidth('Order Now', buttonStyle),
        );
        // With an icon the label keeps less padding, so both fit on phones.
        const iconPadding = EdgeInsets.symmetric(horizontal: 12);
        final icons =
            labelWidth + LargeText.buttonIcon(context) + 36 <= buttonWidth;
        final stacked = labelWidth + 52 > buttonWidth;

        final addButton = OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.primary,
            side: BorderSide(color: colors.primary, width: 1.5),
            minimumSize: const Size.fromHeight(48),
            padding: icons || _adding ? iconPadding : null,
          ),
          onPressed: busy ? null : () => _addToCart(listing),
          icon: _adding
              ? spinner()
              : icons
              ? LargeText.buttonLead(
                  context,
                  const Icon(Icons.shopping_cart_outlined),
                )
              : null,
          label: const Text(
            'Add to Cart',
            softWrap: false,
            textAlign: TextAlign.center,
          ),
        );
        final orderButton = FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            padding: icons || _ordering ? iconPadding : null,
          ),
          onPressed: busy ? null : () => _orderNow(listing),
          icon: _ordering
              ? spinner()
              : icons
              ? LargeText.buttonLead(context, const Icon(Icons.bolt))
              : null,
          label: const Text(
            'Order Now',
            softWrap: false,
            textAlign: TextAlign.center,
          ),
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sideBySide)
              Row(children: [stepper(), const Spacer(), total])
            else ...[
              // Each on a row of its own, filling it.
              stepper(expand: true),
              const SizedBox(height: AppSpacing.xs),
              // The price is never shrunk or split: when it doesn't fit
              // beside "Total", "Total" goes above it.
              if (totalOnOneLine)
                Row(
                  key: const ValueKey('details-total-row'),
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    totalLabel,
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        money,
                        key: const ValueKey('details-total'),
                        textAlign: TextAlign.end,
                        style: price.style,
                      ),
                    ),
                  ],
                )
              else
                Column(
                  key: const ValueKey('details-total-row'),
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    totalLabel,
                    Text(
                      money,
                      key: const ValueKey('details-total'),
                      textAlign: TextAlign.end,
                      style: price.style,
                    ),
                  ],
                ),
            ],
            SizedBox(height: large ? AppSpacing.sm : AppSpacing.md),
            if (stacked) ...[
              orderButton,
              const SizedBox(height: AppSpacing.sm),
              addButton,
            ] else
              Row(
                children: [
                  Expanded(child: addButton),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: orderButton),
                ],
              ),
          ],
        );
      },
    );
    if (inline) {
      return Padding(
        key: const ValueKey('details-order-bar-inline'),
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: content,
      );
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.page,
        boxShadow: AppShadows.card,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: large ? AppSpacing.sm : AppSpacing.md,
          ),
          child: content,
        ),
      ),
    );
  }

  double _textWidth(String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

class _Details extends StatelessWidget {
  const _Details({
    required this.listing,
    required this.onShowVendor,
    this.vendorInfo,
    this.footer,
  });

  // The photo is this tall, but never more than this share of the screen.
  static const double _photoHeight = 200;
  static const double _photoShare = 0.4;

  final Listing listing;
  final VendorInfo? vendorInfo;
  final VoidCallback onShowVendor;
  // The order bar, when it scrolls with the page.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final badge = listing.badgeAt(DateTime.now());
    final description = listing.description;
    final address = listing.pickupAddress;
    final location = listing.pickupLocation;
    final phone = listing.vendorPhone;
    final photoHeight = math.min(
      _photoHeight,
      MediaQuery.sizeOf(context).height * _photoShare,
    );

    // Fades at the top and above the Order Now bar while there is more to
    // scroll, like Order Placed.
    return ScrollEdgeFade(
      maskKey: const ValueKey('food-details-fade'),
      fade: 56,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: SizedBox(
              key: const ValueKey('details-photo'),
              height: photoHeight,
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: LargeText.ribbonScaler(context)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ListingImage(
                      url: listing.imageUrl,
                      placeholderUrl: listing.imageThumbUrl,
                      category: listing.category,
                      iconSize: math.min(80, photoHeight * 0.4),
                    ),
                    if (listing.imageUrl case final url?)
                      Semantics(
                        button: true,
                        label: 'Photo of ${listing.title}, opens full screen',
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: const ValueKey('open-photo'),
                            onTap: () =>
                                openPhotoView(context, url, listing.title),
                          ),
                        ),
                      ),
                    if (badge != null)
                      Positioned(
                        top: AppSpacing.md,
                        left: 0,
                        child: ListingRibbon(badge: badge, listing: listing),
                      ),
                    Positioned(
                      bottom: AppSpacing.sm,
                      right: AppSpacing.sm,
                      child: SavePill(listing: listing),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            listing.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                _joined(moneyLabel(listing.discountedPrice)),
                softWrap: false,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                _joined(moneyLabel(listing.originalPrice)),
                softWrap: false,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.textMuted,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ],
          ),
          // Food for a later day says so up here, not only in Pickup time.
          if (!_isToday(listing.pickupStart)) ...[
            const SizedBox(height: AppSpacing.sm),
            _PickupDayChip(listing: listing),
          ],
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(description),
          ],
          const SizedBox(height: AppSpacing.md),
          VendorDetailsCard(
            stallName: listing.stallName ?? '',
            info: vendorInfo,
            onTap: onShowVendor,
            details: [
              if (address != null)
                PickupInfoRow(
                  icon: Icons.location_on_outlined,
                  label: 'Pickup address',
                  value: address,
                  distanceTo: location,
                  actionLabel: directionsLabel,
                  actionIcon: directionsIcon,
                  actionKey: const ValueKey('details-find-on-maps'),
                  onAction: location == null
                      ? null
                      : () => openDirections(
                          lat: location.lat,
                          lng: location.lng,
                          placeId: listing.pickupPlaceId,
                          address: address,
                          context: context,
                        ),
                ),
              if (phone != null)
                PickupInfoRow(
                  icon: Icons.phone_outlined,
                  label: 'Contact',
                  value: phone,
                  actionLabel: 'Call',
                  actionIcon: Icons.call_outlined,
                  actionKey: const ValueKey('details-call'),
                  onAction: () => callPhone(phone, context: context),
                ),
              // Shown once the app can take cards.
              if (context.read<CardPayments?>() != null)
                PickupInfoRow(
                  key: const ValueKey('details-payment'),
                  icon: Icons.payments_outlined,
                  label: 'Payment methods',
                  value: paymentMethodsText(acceptsCard: listing.acceptsCard),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              children: [
                _InfoRow(
                  icon: Icons.schedule,
                  label: 'Pickup time',
                  value: pickupLabel(context, listing),
                ),
                _InfoRow(
                  icon: Icons.inventory_2_outlined,
                  label: 'Stock',
                  value: '${listing.quantityAvailable} left',
                  valueColor: listing.isLowStock ? AppColors.lowStock : null,
                ),
                _InfoRow(
                  icon: categoryIcon(listing.category),
                  label: 'Category',
                  value: listing.category ?? 'Other',
                ),
                _InfoRow(
                  icon: Icons.verified_outlined,
                  label: 'Halal',
                  value: listing.isHalal == true ? 'Yes' : 'No',
                ),
                _InfoRow(
                  icon: Icons.info_outline,
                  label: 'Allergens',
                  value: listing.allergenSummary,
                ),
              ],
            ),
          ),
          ?footer,
        ],
      ),
    );
  }
}

bool _isToday(DateTime value) {
  final now = DateTime.now();
  return value.year == now.year &&
      value.month == now.month &&
      value.day == now.day;
}

// "Pickup Tomorrow, 12:34 - 4:34 PM" near the price.
class _PickupDayChip extends StatelessWidget {
  const _PickupDayChip({required this.listing});

  final Listing listing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        key: const ValueKey('pickup-day-chip'),
        decoration: BoxDecoration(
          color: AppColors.primaryPale,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.primary),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.event,
                size: LargeText.icon(context, 16),
                color: colors.primary,
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
              Flexible(
                child: Text(
                  'Pickup ${pickupLabel(context, listing, compact: true)}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TwoLineIcon(
            icon,
            color: theme.colorScheme.primary,
            titleStyle: labelStyle,
            lineStyle: theme.textTheme.bodyMedium,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: labelStyle),
                Text.rich(
                  highlightTomorrow(
                    context,
                    value,
                    theme.textTheme.bodyMedium?.copyWith(
                      color: valueColor,
                      fontWeight: FontWeight.w600,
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

class _Gone extends StatelessWidget {
  const _Gone({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Column(
        key: const ValueKey('food-gone'),
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fastfood_outlined,
                      size: 56,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'No Longer Available',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(message, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: SizedBox(
              width: double.infinity,
              child: AppButton(
                label: 'Back',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
