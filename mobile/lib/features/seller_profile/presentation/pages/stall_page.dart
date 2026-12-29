import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../widgets/avatar_heading.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/external_links.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../listings/data/listing_repository.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/pages/photo_view_page.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../listings/presentation/widgets/listing_card_rows.dart';
import '../../../listings/presentation/widgets/listing_image.dart';
import '../../../payments/data/card_payments.dart';
import '../../../profile/presentation/widgets/profile_avatar.dart';
import '../../../reports/domain/report_options.dart';
import '../../../reports/presentation/widgets/report_menu_button.dart';
import '../../../reports/presentation/widgets/report_stall_line.dart';
import '../../domain/stall_details.dart';
import '../../domain/stall_photo.dart';
import '../../domain/vendor_info.dart';
import '../widgets/pickup_info_row.dart';
import '../widgets/vendor_pane.dart' show paymentMethodsText, vendorGone;
import '../widgets/stall_rating.dart';
import '../widgets/verified_badge.dart';

typedef OpenStallListing = Future<void> Function(
  BuildContext context,
  Listing listing,
);

// Opens the stall page of the stall selling [listing].
Future<void> openStallPage(BuildContext context, Listing listing) =>
    context.push<void>(AppRoutes.stallFor(listing.id), extra: listing);

// A stall's own page: its photos, About, pickup info, best sellers and
// everything it has on sale. What [listing] and any cached vendor info know
// shows at once; the rest fills in when it arrives.
class StallPage extends StatefulWidget {
  const StallPage({
    super.key,
    required this.listingId,
    this.listing,
    this.onOpenListing,
  });

  final String listingId;
  final Listing? listing;
  final OpenStallListing? onOpenListing;

  @override
  State<StallPage> createState() => _StallPageState();
}

class _StallPageState extends State<StallPage> with AutoRefresh {
  late final ListingRepository _repository;
  VendorInfo? _cached;
  StallDetails? _details;
  String? _error;
  bool _gone = false;
  String? _linkError;
  late bool? _acceptsCard = widget.listing?.acceptsCard;

  @override
  void initState() {
    super.initState();
    _repository = context.read<ListingRepository>();
    _cached =
        _repository.cachedVendorInfo(widget.listingId) ??
        _repository.cachedVendorInfo(widget.listingId, all: true);
    _load();
  }

  // While the page shows, it reloads every 30 s and when shown again, so a
  // badge an admin just gave or removed appears without reopening the stall.
  @override
  Future<void> autoRefresh() => _load(silent: true);

  // A background reload that fails keeps what is shown, unless the stall is
  // gone.
  Future<void> _load({bool silent = false}) async {
    if (context.read<CardPayments?>() != null) _checkCard();
    try {
      final details = await _repository.fetchStall(widget.listingId);
      if (mounted) {
        setState(() {
          _details = details;
          _error = null;
          _gone = false;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (silent && e.statusCode != 404 && _details != null) return;
      setState(() {
        _gone = e.statusCode == 404;
        _error = _gone ? vendorGone : e.message;
      });
    } catch (_) {
      if (!mounted || (silent && _details != null)) return;
      setState(() => _error = ServerMessages.unreadable);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  // The vendor can turn card payments on or off at any time, so the row is
  // read again from the server each time the page loads.
  Future<void> _checkCard() async {
    try {
      final now = await _repository.fetchDetails(widget.listingId);
      if (mounted && now.acceptsCard != _acceptsCard) {
        setState(() => _acceptsCard = now.acceptsCard);
      }
    } catch (_) {
      // The listing's own value stays.
    }
  }

  Future<void> _openLink(Future<bool> Function() open, String failed) async {
    setState(() => _linkError = null);
    final opened = await open();
    if (!opened && mounted) setState(() => _linkError = failed);
  }

  Future<void> _openListing(Listing listing) async {
    final open = widget.onOpenListing;
    if (open != null) {
      await open(context, listing);
    } else {
      await context.push<String>(AppRoutes.foodDetailsFor(listing.id));
    }
    // Stock may have changed while the item was open: coming back reloads the
    // stall (AutoRefresh), so it isn't loaded twice here.
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final info = details?.vendor ?? _cached;
    final listing = widget.listing;
    final name = info?.stallName ?? listing?.stallName ?? '';

    final items = _gone ? const <Listing>[] : details?.listings ?? const [];
    const sides = EdgeInsets.symmetric(horizontal: AppSpacing.md);
    // Nothing to show about the stall at all: one message near the top
    // instead of an empty header.
    final failedBlank =
        _error != null && !_gone && info == null && name.isEmpty;
    // Nothing known about the stall yet: one loader for the whole page.
    final loadingBlank =
        _error == null && !_gone && info == null && details == null;

    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('Stall Details'),
        ),
        actions: [
          if (!_gone)
            ReportMenuButton(
              types: const [ReportType.vendor],
              listingId: widget.listingId,
              subject: reportSubject(null, name),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ScrollEdgeFade(
          child: RefreshIndicator(
            onRefresh: _load,
            // Slivers build only the cards on screen, so long stalls scroll smoothly.
            child: CustomScrollView(
              key: const ValueKey('stall-page'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (failedBlank)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: LoadError(
                          key: const ValueKey('stall-load-error'),
                          title: "Couldn't load this stall",
                          message: _error!,
                          onRetry: _retry,
                        ),
                      ),
                    ),
                  ),
                if (_gone)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        child: _GoneMessage(),
                      ),
                    ),
                  ),
                if (loadingBlank)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      key: ValueKey('stall-loading'),
                      child: CircularProgressIndicator(),
                    ),
                  ),
                if (!_gone && !failedBlank && !loadingBlank)
                  SliverToBoxAdapter(
                    child: RepaintBoundary(
                      child: StallPhotoCarousel(
                        photos: info?.photos ?? const [],
                        stallName: name,
                      ),
                    ),
                  ),
                if (!_gone && !failedBlank && !loadingBlank)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _content(context, info, details, name),
                      ),
                    ),
                  ),
                if (items.isNotEmpty)
                  SliverPadding(
                    padding: sides,
                    sliver: ListingCardRows(
                      key: const ValueKey('stall-items'),
                      listings: items,
                      inStallPane: true,
                      cardBuilder: (listing) => ListingCard(
                        listing: listing,
                        showBadges: true,
                        inStallPane: true,
                        onTap: () => _openListing(listing),
                      ),
                    ),
                  ),
                if (!_gone && info != null)
                  SliverPadding(
                    padding: sides.copyWith(top: AppSpacing.md),
                    sliver: SliverToBoxAdapter(
                      child: ReportStallLine(
                        listingId: widget.listingId,
                        stallName: name,
                        linkKey: const ValueKey('stall-report-stall'),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: AppSpacing.lg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    VendorInfo? info,
    StallDetails? details,
    String name,
  ) {
    final theme = Theme.of(context);
    final listing = widget.listing;
    final address = info?.address ?? listing?.pickupAddress;
    final phone = info?.phone ?? listing?.vendorPhone;
    final location = info?.location ?? listing?.pickupLocation;
    final placeId = info?.placeId ?? listing?.pickupPlaceId;
    final description = info?.description;
    final error = _error;
    final linkError = _linkError;
    final acceptsCard = _gone ? null : _acceptsCard;
    final failed = error != null && details == null;

    final rows = [
      if (address != null)
        PickupInfoRow(
          icon: Icons.location_on_outlined,
          label: 'Pickup address',
          value: address,
          distanceTo: location,
          actionLabel: directionsLabel,
          actionIcon: directionsIcon,
          actionKey: const ValueKey('stall-find-on-maps'),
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
      if (phone != null)
        PickupInfoRow(
          icon: Icons.phone_outlined,
          label: 'Contact',
          value: phone,
          actionLabel: 'Call',
          actionIcon: Icons.call_outlined,
          actionKey: const ValueKey('stall-call'),
          onAction: () => _openLink(() => callPhone(phone), phoneFailed),
        ),
      if (acceptsCard != null && context.read<CardPayments?>() != null)
        PickupInfoRow(
          key: const ValueKey('stall-payment-methods'),
          icon: Icons.payments_outlined,
          label: 'Payment methods',
          value: paymentMethodsText(acceptsCard: acceptsCard),
        ),
    ];

    return [
      AvatarHeading(
        avatar: ProfileAvatar(
          name: name,
          photoUrl: info?.photoUrl,
          size: 56 * LargeText.iconScale(context, cap: 1.5),
          isLoading: info == null && error == null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StallNameText(
              name,
              textKey: const ValueKey('stall-name'),
              verified: info?.verified ?? false,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            // Space kept while loading, so the stall's rating fades in
            // without moving anything.
            const SizedBox(height: AppSpacing.xs),
            AnimatedOpacity(
              opacity: info == null ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: StallRatingLine(
                key: const ValueKey('stall-page-rating'),
                average: info?.ratingAverage,
                count: info?.ratingCount ?? 0,
              ),
            ),
          ],
        ),
      ),
      // Said right under the name, so it shows without scrolling.
      if (failed) ...[
        const SizedBox(height: AppSpacing.lg),
        LoadError(
          key: const ValueKey('stall-load-error'),
          title: "Couldn't load this stall",
          message: error,
          onRetry: _retry,
        ),
      ],
      if (description != null && description.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.lg),
        const StallHeading(icon: Icons.info_outline, text: 'About This Stall'),
        const SizedBox(height: AppSpacing.sm),
        _Box(child: Text(description)),
      ],
      if (rows.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        _Box(child: Column(children: rows)),
      ],
      if (linkError != null) ...[
        const SizedBox(height: AppSpacing.sm),
        Text(
          linkError,
          key: const ValueKey('stall-link-error'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ],
      if (failed)
        const SizedBox.shrink()
      else if (details == null)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.xl),
          child: Center(child: CircularProgressIndicator()),
        )
      else
        ..._items(context, details),
    ];
  }

  List<Widget> _items(BuildContext context, StallDetails details) {
    final theme = Theme.of(context);
    final best = details.bestSellers;
    final items = details.listings;
    return [
      if (best.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.lg),
        const StallHeading(
          icon: Icons.local_fire_department_outlined,
          text: 'Best Sellers',
        ),
        const SizedBox(height: AppSpacing.sm),
        _BestSellersRow(listings: best, onOpen: _openListing),
      ],
      const SizedBox(height: AppSpacing.lg),
      StallHeading(
        icon: Icons.restaurant_menu,
        text: items.isEmpty ? 'On Sale Now' : 'On Sale Now (${items.length})',
      ),
      const SizedBox(height: AppSpacing.sm),
      if (items.isEmpty)
        Padding(
          key: const ValueKey('stall-empty'),
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
          child: Text(
            'Nothing on sale right now. Check back later.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ),
    ];
  }
}

// The Best Sellers strip. Like the active filter chips, an edge fades only
// while there is more to swipe that way, so cards slide in and out softly.
class _BestSellersRow extends StatefulWidget {
  const _BestSellersRow({required this.listings, required this.onOpen});

  static const double fadeWidth = 32;

  final List<Listing> listings;
  final Future<void> Function(Listing listing) onOpen;

  @override
  State<_BestSellersRow> createState() => _BestSellersRowState();
}

class _BestSellersRowState extends State<_BestSellersRow> {
  // Below the cards, so their shadow isn't cut off by the clip.
  static const double _shadowRoom = 18;

  final _scroll = ScrollController();
  // How strong each edge's fade is, 0 to 1.
  double _before = 0;
  double _after = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateFades);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _updateFades() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    // Each fade grows over the first fadeWidth of scrolling towards that
    // edge, instead of switching on at once.
    const reach = _BestSellersRow.fadeWidth;
    final before = (position.pixels / reach).clamp(0.0, 1.0);
    final after = (position.extentAfter / reach).clamp(0.0, 1.0);
    if (before != _before || after != _after) {
      setState(() {
        _before = before;
        _after = after;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateFades();
    });
    final listings = widget.listings;
    const fade = _BestSellersRow.fadeWidth;
    return LayoutBuilder(
      builder: (context, constraints) => EdgeFade(
        key: const ValueKey('stall-best-sellers-fade'),
        width: fade,
        before: _before,
        after: _after,
        child: SizedBox(
          key: const ValueKey('stall-best-sellers'),
          height:
              ListingCard.heightFor(
                context,
                width: bestSellerWidth(
                  constraints.maxWidth,
                  listings.length,
                  oneUp:
                      ListingCard.columnsFor(context, constraints.maxWidth) ==
                      1,
                ),
                listings: listings,
                inStallPane: true,
              ) +
              _shadowRoom,
          child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            // Clipped to the faded area, so no card shows past the fade into
            // the page margin. The padding leaves room for card shadows.
            clipBehavior: Clip.hardEdge,
            padding: const EdgeInsets.only(bottom: _shadowRoom),
            itemCount: listings.length,
            separatorBuilder: (context, index) =>
                const SizedBox(width: AppSpacing.sm),
            itemBuilder: (context, index) => SizedBox(
              width: bestSellerWidth(
                constraints.maxWidth,
                listings.length,
                oneUp:
                    ListingCard.columnsFor(context, constraints.maxWidth) == 1,
              ),
              child: ListingCard(
                listing: listings[index],
                showBadges: true,
                inStallPane: true,
                onTap: () => widget.onOpen(listings[index]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Fades a sideways row's edges to clear: [before] the left, [after] the right,
// each from 0 (no fade) to 1 (fully clear at the edge).
class EdgeFade extends StatelessWidget {
  const EdgeFade({
    super.key,
    required this.width,
    required this.before,
    required this.after,
    required this.child,
  });

  final double width;
  final double before;
  final double after;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 1 - before),
          Colors.white,
          Colors.white,
          Colors.white.withValues(alpha: 1 - after),
        ],
        stops: [
          0,
          (width / bounds.width).clamp(0.0, 0.5),
          (1 - width / bounds.width).clamp(0.5, 1.0),
          1,
        ],
      ).createShader(bounds),
      child: child,
    );
  }
}

// Two cards fill the row. With 3, they are a little narrower so the third
// peeks in at the edge, showing the row can be swiped. With large text one
// card nearly fills the row.
double bestSellerWidth(double rowWidth, int count, {bool oneUp = false}) {
  if (oneUp) return count <= 1 ? rowWidth : rowWidth * 0.82;
  final two = (rowWidth - AppSpacing.sm) / 2;
  if (count <= 2) return two;
  const peek = 0.25;
  return (rowWidth - AppSpacing.sm * 2) / (2 + peek);
}

// Up to 3 stall photos, swiped sideways, with dots below. Tapping one shows
// it full screen. A plain storefront box when the stall has none.
class StallPhotoCarousel extends StatefulWidget {
  const StallPhotoCarousel({
    super.key,
    required this.photos,
    required this.stallName,
  });

  final List<StallPhoto> photos;
  final String stallName;

  @override
  State<StallPhotoCarousel> createState() => _StallPhotoCarouselState();
}

class _StallPhotoCarouselState extends State<StallPhotoCarousel> {
  // Only the dots redraw when the page changes, not the photos.
  final _page = ValueNotifier<int>(0);

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final photos = widget.photos;
    if (photos.isEmpty) {
      return _PhotoBox(
        child: ColoredBox(
          key: const ValueKey('stall-photo-placeholder'),
          color: AppColors.field,
          child: Center(
            child: Icon(Icons.storefront, size: 64, color: colors.primary),
          ),
        ),
      );
    }
    return Column(
      children: [
        _PhotoBox(
          child: PageView.builder(
            key: const ValueKey('stall-photos'),
            itemCount: photos.length,
            onPageChanged: (index) => _page.value = index,
            itemBuilder: (context, index) => Semantics(
              button: true,
              label:
                  'Photo ${index + 1} of ${photos.length} of '
                  '${widget.stallName}, opens full screen',
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PhotoViewPage(
                      url: photos[index].url,
                      title: widget.stallName,
                    ),
                  ),
                ),
                child: ListingImage(
                  url: photos[index].url,
                  placeholderUrl: photos[index].thumbUrl,
                  category: null,
                  iconSize: 64,
                ),
              ),
            ),
          ),
        ),
        if (photos.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: ValueListenableBuilder<int>(
              valueListenable: _page,
              builder: (context, value, _) {
                final page = value.clamp(0, photos.length - 1);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < photos.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == page ? 18 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == page
                              ? colors.primary
                              : colors.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

// The photo keeps its shape from the screen's width, but never takes more
// than 40% of the screen's height.
class _PhotoBox extends StatelessWidget {
  const _PhotoBox({required this.child});

  static const double maxShare = 0.4;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * maxShare;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxWidth / Listing.photoAspect;
        return SizedBox(
          width: double.infinity,
          height: height < maxHeight ? height : maxHeight,
          child: child,
        );
      },
    );
  }
}

// Same look as the vendor pane's section titles.
class StallHeading extends StatelessWidget {
  const StallHeading({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FirstLineIcon(
          icon,
          size: 22,
          color: theme.colorScheme.primary,
          style: style,
        ),
        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: child,
    );
  }
}

class _GoneMessage extends StatelessWidget {
  const _GoneMessage();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('stall-gone'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.storefront_outlined, size: 48, color: AppColors.textMuted),
          const SizedBox(height: AppSpacing.sm),
          Text(
            vendorGone,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton.tonal(
            key: const ValueKey('stall-gone-browse'),
            style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
            onPressed: () => context.go(AppRoutes.customerSearch),
            child: const Text(
              'Browse Other Stalls',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
