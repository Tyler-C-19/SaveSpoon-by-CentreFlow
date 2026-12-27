import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/external_links.dart';
import '../../../listings/data/listing_repository.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../profile/presentation/widgets/profile_avatar.dart';
import '../../../reports/presentation/widgets/report_stall_line.dart';
import '../../domain/vendor_info.dart';
import 'pickup_info_row.dart';
import '../../../map/presentation/widgets/distance_pill.dart';
import '../../domain/stall_photo.dart';
import '../pages/stall_page.dart';
import 'stall_photo_thumbnails.dart';
import 'stall_rating.dart';
import 'verified_badge.dart';
import '../../../payments/data/card_payments.dart';
import '../../../payments/domain/payment.dart';

const String vendorGone = 'This stall is no longer available.';
const String vendorLoadFailed = "Unable to load this stall's information.";
const String vendorLoadHint = 'Check your connection and try again.';

typedef OpenListing = Future<void> Function(Listing listing);

// Opens the stall's details as a sheet above the page and the tab bar. What
// [listing] already knows shows at once; the rest fills in when it arrives.
// Another listing opens on top of the sheet, so Back returns to it.
// [allItems] lists [listing] among the stall's items too (from the map), with
// [first] (what matched the map's search) ahead of the rest.
Future<void> showVendorPane(
  BuildContext context, {
  required Listing listing,
  OpenListing? onOpenListing,
  bool allItems = false,
  List<Listing> first = const [],
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _PaneMessages(
      child: VendorPane(
        listing: listing,
        onOpenListing: onOpenListing ?? (other) => _openDetails(context, other),
        allItems: allItems,
        first: first,
      ),
    ),
  );
}

// Opens the stall's pane from an order or a cart line, which know only the
// item's listing and the stall's name; the rest fills in when it arrives.
Future<void> showVendorPaneFor(
  BuildContext context, {
  required String listingId,
  required String stallName,
  String itemName = '',
}) {
  final now = DateTime.now();
  return showVendorPane(
    context,
    listing: Listing(
      id: listingId,
      title: itemName,
      originalPrice: 0,
      discountedPrice: 0,
      quantityAvailable: 0,
      pickupStart: now,
      pickupEnd: now,
      allergens: const [],
      otherAllergens: const [],
      status: 'active',
      stallName: stallName,
    ),
  );
}

// A stall's name after a stall icon, opening its pane, in the brand colour
// with an arrow; plain text when there is no listing to open it from.
class StallNameLink extends StatelessWidget {
  const StallNameLink({
    super.key,
    required this.stallName,
    required this.listingId,
    this.itemName = '',
    this.style,
    this.center = false,
  });

  final String stallName;
  final String? listingId;
  final String itemName;
  final TextStyle? style;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final listingId = this.listingId;
    final align = center ? TextAlign.center : TextAlign.start;
    final iconSize = (style?.fontSize ?? 14) + 4;
    final primary = Theme.of(context).colorScheme.primary;
    WidgetSpan stallIcon(Color color) => WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Padding(
        padding: const EdgeInsets.only(right: AppSpacing.xs),
        child: Icon(
          Icons.storefront_outlined,
          key: const ValueKey('stall-name-icon'),
          size: iconSize,
          color: color,
        ),
      ),
    );
    if (listingId == null) {
      return Text.rich(
        TextSpan(
          children: [
            stallIcon(AppColors.textMuted),
            TextSpan(text: stallName),
          ],
        ),
        textAlign: align,
        style: style,
      );
    }
    final arrow = iconSize;
    return Align(
      alignment: center ? Alignment.center : Alignment.centerLeft,
      child: InkWell(
        key: const ValueKey('stall-name-link'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => showVendorPaneFor(
          context,
          listingId: listingId,
          stallName: stallName,
          itemName: itemName,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(
            TextSpan(
              children: [
                stallIcon(primary),
                TextSpan(text: stallName),
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Icon(Icons.chevron_right, size: arrow, color: primary),
                ),
              ],
            ),
            textAlign: align,
            style: style?.copyWith(color: primary) ?? TextStyle(color: primary),
          ),
        ),
      ),
    );
  }
}

// Messages sent from inside the pane, such as a report's thank-you, show at
// the bottom of the pane and close with it, not on the page underneath.
class _PaneMessages extends StatelessWidget {
  const _PaneMessages({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ScaffoldMessenger(
      child: Stack(
        children: [
          child,
          const Positioned.fill(
            child: IgnorePointer(
              child: Scaffold(backgroundColor: Colors.transparent),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _openDetails(BuildContext context, Listing listing) async {
  final message = await context.push<String>(
    AppRoutes.foodDetailsFor(listing.id),
  );
  if (!context.mounted || message == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

// How a stall can be paid: always Pay at Pickup, and Card when it takes cards.
String paymentMethodsText({required bool acceptsCard}) => acceptsCard
    ? '${PaymentMethod.payAtPickup.label}, ${PaymentMethod.card.label}'
    : PaymentMethod.payAtPickup.label;

class VendorPane extends StatefulWidget {
  const VendorPane({
    super.key,
    required this.listing,
    required this.onOpenListing,
    this.allItems = false,
    this.first = const [],
  });

  final Listing listing;
  final OpenListing onOpenListing;
  final bool allItems;
  final List<Listing> first;

  @override
  State<VendorPane> createState() => _VendorPaneState();
}

class _VendorPaneState extends State<VendorPane> {
  late final ListingRepository _repository;
  VendorInfo? _info;
  bool _loading = false;
  String? _error;
  bool _gone = false;
  String? _linkError;
  late bool _acceptsCard = widget.listing.acceptsCard;

  String get _listingId => widget.listing.id;

  @override
  void initState() {
    super.initState();
    _repository = context.read<ListingRepository>();
    _info = _repository.cachedVendorInfo(_listingId, all: widget.allItems);
    if (context.read<CardPayments?>() != null) _checkCard();
    if (!_repository.isVendorInfoFresh(_listingId, all: widget.allItems)) {
      _loading = true;
      _fetch();
    }
  }

  void _load() {
    setState(() {
      _loading = true;
      _error = null;
    });
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final info = await _repository.fetchVendorInfo(
        _listingId,
        all: widget.allItems,
      );
      if (mounted) setState(() => _info = info);
    } on ApiException catch (e) {
      if (!mounted) return;
      final gone = e.statusCode == 404;
      setState(() {
        _gone = gone;
        // An older copy stays on screen if refreshing it fails.
        if (gone || _info == null) {
          _error = gone ? vendorGone : vendorLoadFailed;
        }
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // The vendor can turn card payments on or off at any time, so the row is
  // read again from the server each time the pane opens.
  Future<void> _checkCard() async {
    try {
      final now = await _repository.fetchDetails(_listingId);
      if (mounted && now.acceptsCard != _acceptsCard) {
        setState(() => _acceptsCard = now.acceptsCard);
      }
    } catch (_) {
      // The listing's own value stays.
    }
  }

  static const int _stripSize = 4;

  // Search matches first, then the stall's other items, still up to 4.
  List<Listing> _firstItems(List<Listing> items) {
    if (widget.first.isEmpty) return items;
    final firstIds = {for (final item in widget.first) item.id};
    return [
      ...widget.first,
      for (final item in items)
        if (!firstIds.contains(item.id)) item,
    ].take(_stripSize).toList();
  }

  Future<void> _openLink(Future<bool> Function() open, String failed) async {
    setState(() => _linkError = null);
    final opened = await open();
    if (!opened && mounted) setState(() => _linkError = failed);
  }

  Future<void> _openListing(Listing listing) async {
    await widget.onOpenListing(listing);
    if (mounted) _load();
  }

  // The stall page opens on top of the pane, so Back returns to it.
  Future<void> _openStall() async {
    await openStallPage(context, widget.listing);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        key: const ValueKey('vendor-pane'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _content(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context) {
    final theme = Theme.of(context);
    final listing = widget.listing;
    final info = _gone ? null : _info;
    final name = info?.stallName ?? listing.stallName ?? '';
    final address = info?.address ?? listing.pickupAddress;
    final phone = info?.phone ?? listing.vendorPhone;
    final location = info?.location ?? listing.pickupLocation;
    final placeId = info?.placeId ?? listing.pickupPlaceId;
    final description = info?.description;
    final others = _firstItems(info?.otherListings ?? const <Listing>[]);
    final photos = info?.photos ?? const <StallPhoto>[];
    final error = _error;
    final linkError = _linkError;

    final rows = [
      if (address != null && !_gone)
        PickupInfoRow(
          icon: Icons.location_on_outlined,
          label: 'Pickup address',
          value: address,
          note: DistanceLine(pin: location),
          actionLabel: directionsLabel,
          actionIcon: directionsIcon,
          actionKey: const ValueKey('pane-find-on-maps'),
          onAction: location == null
              ? null
              : () => _openLink(
                  () => openDirections(
                    lat: location.lat,
                    lng: location.lng,
                    placeId: placeId,
                    address: address,
                  ),
                  mapsFailed,
                ),
        ),
      if (phone != null && !_gone)
        PickupInfoRow(
          icon: Icons.phone_outlined,
          label: 'Contact',
          value: phone,
          actionLabel: 'Call',
          actionIcon: Icons.call_outlined,
          actionKey: const ValueKey('pane-call'),
          onAction: () => _openLink(() => callPhone(phone), phoneFailed),
        ),
      // How the stall can be paid, once the app takes cards.
      if (!_gone && context.read<CardPayments?>() != null)
        PickupInfoRow(
          key: const ValueKey('pane-payment-methods'),
          icon: Icons.payments_outlined,
          label: 'Payment methods',
          value: paymentMethodsText(acceptsCard: _acceptsCard),
        ),
    ];

    return [
      const _PaneHeading(
        icon: Icons.storefront,
        text: 'Vendor Details',
        large: true,
      ),
      const SizedBox(height: AppSpacing.md),
      Row(
        children: [
          ProfileAvatar(
            name: name,
            photoUrl: info?.photoUrl,
            size: 64,
            isLoading: info == null && error == null,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StallNameText(
                  name,
                  verified: info?.verified ?? false,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                // Space kept while loading, so the stall's rating fades in
                // without moving anything.
                const SizedBox(height: AppSpacing.xs),
                AnimatedOpacity(
                  opacity: info == null ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: StallRatingLine(
                    key: const ValueKey('pane-stall-rating'),
                    average: info?.ratingAverage,
                    count: info?.ratingCount ?? 0,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      if (photos.isNotEmpty)
        _FadeIn(
          key: const ValueKey('pane-photos'),
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: StallPhotoThumbnails(photos: photos, onTap: _openStall),
          ),
        ),
      if (description != null && description.isNotEmpty)
        _FadeIn(
          key: const ValueKey('about'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpacing.lg),
              const _PaneHeading(
                icon: Icons.info_outline,
                text: 'About This Stall',
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Text(description),
              ),
            ],
          ),
        ),
      if (rows.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(children: rows),
        ),
      ],
      if (!_gone) ...[
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
          key: const ValueKey('pane-view-stall'),
          onPressed: _openStall,
          icon: const Icon(Icons.storefront_outlined),
          label: const Text('View Stall'),
        ),
      ],
      if (linkError != null) ...[
        const SizedBox(height: AppSpacing.sm),
        Text(
          linkError,
          key: const ValueKey('pane-link-error'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ],
      if (error != null)
        _FadeIn(
          key: ValueKey('error-$error'),
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.lg),
            child: Column(
              children: [
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (!_gone) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    vendorLoadHint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                if (!_gone)
                  TextButton(
                    onPressed: _loading ? null : _load,
                    child: const Text('Try Again'),
                  ),
              ],
            ),
          ),
        )
      else if (info == null)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (others.isNotEmpty)
        _FadeIn(
          key: const ValueKey('more'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpacing.lg),
              _PaneHeading(
                icon: Icons.restaurant_menu,
                text: widget.allItems
                    ? 'On Sale at This Stall'
                    : 'More From This Stall',
                trailing: TextButton(
                  key: const ValueKey('pane-view-all'),
                  onPressed: _openStall,
                  child: const Text('View All'),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              // The Running Out Soon card and size, without the stall line.
              LayoutBuilder(
                builder: (context, constraints) => SizedBox(
                  key: const ValueKey('more-from-stall'),
                  height: ListingCard.browseHeight,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    itemCount: others.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(width: AppSpacing.sm),
                    itemBuilder: (context, index) => SizedBox(
                      width: (constraints.maxWidth - AppSpacing.sm) / 2,
                      child: ListingCard(
                        listing: others[index],
                        showBadges: true,
                        inStallPane: true,
                        onTap: () => _openListing(others[index]),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      if (info != null)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: ReportStallLine(
            listingId: listing.id,
            stallName: name,
            linkKey: const ValueKey('pane-report-stall'),
          ),
        ),
    ];
  }
}

// Same look as the Home section titles; [large] for the pane's own title.
class _PaneHeading extends StatelessWidget {
  const _PaneHeading({
    required this.icon,
    required this.text,
    this.large = false,
    this.trailing,
  });

  final IconData icon;
  final String text;
  final bool large;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: large ? 24 : 22, color: theme.colorScheme.primary),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style:
                (large
                        ? theme.textTheme.titleLarge
                        : theme.textTheme.titleMedium)
                    ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (context, value, child) => Opacity(opacity: value, child: child),
      child: child,
    );
  }
}
