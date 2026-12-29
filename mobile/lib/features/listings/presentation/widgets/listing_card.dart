import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../domain/listing.dart';
import '../../../map/presentation/widgets/distance_pill.dart';
import 'favourite_button.dart';
import 'listing_image.dart';

String pickupLabel(
  BuildContext context,
  Listing listing, {
  bool compact = false,
}) => pickupRangeLabel(
  context,
  listing.pickupStart,
  listing.pickupEnd,
  compact: compact,
);

// "Today, 12:34 PM - 4:34 PM", each time held to its AM/PM. [compact] drops the first AM/PM when both
// times share it: "Today, 12:34 - 4:34 PM".
String pickupRangeLabel(
  BuildContext context,
  DateTime start,
  DateTime end, {
  bool compact = false,
}) {
  final localizations = MaterialLocalizations.of(context);
  String time(DateTime value) =>
      localizations.formatTimeOfDay(TimeOfDay.fromDateTime(value));
  final now = DateTime.now();
  final days = DateTime(
    start.year,
    start.month,
    start.day,
  ).difference(DateTime(now.year, now.month, now.day)).inHours;
  final day = switch ((days / 24).round()) {
    0 => 'Today',
    1 => 'Tomorrow',
    _ => localizations.formatShortMonthDay(start),
  };
  var from = time(start);
  final to = time(end);
  if (compact) {
    for (final period in const [' AM', ' PM']) {
      if (from.endsWith(period) && to.endsWith(period)) {
        from = from.substring(0, from.length - period.length);
      }
    }
  }
  // A time keeps its AM/PM on the same line.
  String joined(String value) =>
      value.replaceAll(' AM', '\u00A0AM').replaceAll(' PM', '\u00A0PM');
  return '$day, ${joined(from)} - ${joined(to)}';
}

// "Tomorrow" stands out, so customers notice they are ordering ahead.
TextSpan highlightTomorrow(
  BuildContext context,
  String label,
  TextStyle? style,
) {
  const day = 'Tomorrow';
  if (!label.startsWith('$day,')) return TextSpan(text: label, style: style);
  return TextSpan(
    style: style,
    children: [
      TextSpan(
        text: day,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
      TextSpan(text: label.substring(day.length)),
    ],
  );
}

const String cardAcceptedLabel = 'Card Payment Accepted';

class ListingCard extends StatelessWidget {
  const ListingCard({
    super.key,
    required this.listing,
    this.showBadges = false,
    this.onTap,
    this.relisted = false,
    this.onRelist,
    this.onShowVendor,
    this.onPressDown,
    this.inStallPane = false,
    this.actions,
    this.actionsWidth = 0,
  });

  // The card height at normal text size for a card about 160 dp wide.
  static const double browseHeight = 290;

  // The photo is never shorter than this. It keeps the shape of a 160 dp
  // wide card's photo as the card widens, up to [maxPhotoHeight]; it never
  // grows with the text.
  static const double photoHeight = 112;
  static const double photoAspect = photoHeight / 160;
  static const double maxPhotoHeight = 200;

  // Cards take the full width at large text, or when two would be narrower
  // than this (which grows a little with the text).
  static const double minTwoUpWidth = 140;

  static int columnsFor(BuildContext context, double width) {
    if (LargeText.isLarge(context)) return 1;
    final minWidth = minTwoUpWidth * LargeText.iconScale(context);
    return (width - AppSpacing.sm) / 2 < minWidth ? 1 : 2;
  }

  // How tall the photo is on a card [width] wide.
  static double photoHeightFor(
    BuildContext context,
    Listing? listing,
    double width, {
    bool showBadges = true,
  }) {
    final shaped = math.max(photoHeight, width * photoAspect);
    final need = _photoNeed(context, listing, width, showBadges: showBadges);
    return math.min(maxPhotoHeight, math.max(shaped, need));
  }

  // The width of one card in a grid or row [width] wide with [columns].
  static double cardWidthFor(double width, int columns) =>
      (width - AppSpacing.sm * (columns - 1)) / columns;

  // A sideways row of cards: two fill the row, or one nearly does with the
  // next one peeking in.
  static double stripCardWidth(BuildContext context, double width) =>
      columnsFor(context, width) == 2 ? cardWidthFor(width, 2) : width * 0.82;

  // The same height for every card in a grid or row: the tallest of
  // [listings] at [width], or room for long text when none are given.
  static double heightFor(
    BuildContext context, {
    required double width,
    Iterable<Listing> listings = const [],
    bool showBadges = true,
    bool inStallPane = false,
    bool withActions = false,
  }) {
    final texts = listings.isEmpty
        ? [
            _textHeight(
              context,
              null,
              width: width,
              showBadges: showBadges,
              inStallPane: inStallPane,
              withActions: withActions,
            ),
          ]
        : [
            for (final listing in listings)
              _textHeight(
                context,
                listing,
                width: width,
                showBadges: showBadges,
                inStallPane: inStallPane,
                withActions: withActions,
              ),
          ];
    final photos = listings.isEmpty
        ? [photoHeightFor(context, null, width, showBadges: showBadges)]
        : [
            for (final listing in listings)
              photoHeightFor(context, listing, width, showBadges: showBadges),
          ];
    final text = texts.reduce(math.max);
    final photo = photos.reduce(math.max);
    return (photo + text).ceilToDouble();
  }

  // Customer cards with the heart and cart buttons under their text.
  static double heightWithActions(
    BuildContext context, {
    double width = 160,
    Iterable<Listing> listings = const [],
  }) => heightFor(context, width: width, listings: listings, withActions: true);

  final Listing listing;
  final bool showBadges;
  final VoidCallback? onTap;
  // Vendor cards only: relisted while the vendor has stayed on the tab.
  final bool relisted;
  // Vendor cards only: a Relist button on the picture once pickup has ended.
  final VoidCallback? onRelist;
  // Customer cards only: a long-press shows the stall, and a finger touching
  // the card starts loading it.
  final VoidCallback? onShowVendor;
  final VoidCallback? onPressDown;
  // In the vendor pane: no stall line, and the stock line shows in its place.
  final bool inStallPane;
  // Customer cards only: buttons at the bottom right, such as the heart, in a
  // row of their own under the text.
  final Widget? actions;
  final double actionsWidth;

  static TextStyle? _titleStyle(ThemeData theme) =>
      theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
  static TextStyle? _priceStyle(ThemeData theme) =>
      theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800);
  static TextStyle? _mutedStyle(ThemeData theme) =>
      theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted);

  // Side-by-side cards keep to one-line names and two lines of allergens,
  // so cards in a row stay close in height; a full-width card (large text
  // or a wide card) has room for three of each. The pickup time is never
  // cut.
  static bool _roomy(BuildContext context, double width) =>
      LargeText.isLarge(context) || width >= minTwoUpWidth * 2;
  static int _titleLines(BuildContext context, double width) =>
      _roomy(context, width) ? 3 : 1;
  static int _infoLines(BuildContext context, double width) =>
      _roomy(context, width) ? 3 : 2;
  static const double _infoGap = 2;
  static const double _cardIconSize = 18;

  static bool _showsStall(Listing? listing, bool showBadges, bool inStall) =>
      showBadges && !inStall && (listing == null || listing.stallName != null);

  static bool _showsStock(bool showBadges, bool inStall) =>
      !showBadges || inStall;

  static TextPainter _painter(
    BuildContext context,
    InlineSpan span, {
    int? maxLines,
    TextScaler? scaler,
  }) => TextPainter(
    text: span,
    textDirection: Directionality.of(context),
    textScaler: scaler ?? MediaQuery.textScalerOf(context),
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  );

  static double _heightOf(
    BuildContext context,
    InlineSpan span,
    double width, {
    int? maxLines,
  }) {
    final painter = _painter(context, span, maxLines: maxLines)
      ..layout(maxWidth: math.max(0, width));
    final height = painter.height;
    painter.dispose();
    return height;
  }

  static Size _sizeOf(
    BuildContext context,
    InlineSpan span, {
    TextScaler? scaler,
  }) {
    final painter = _painter(context, span, maxLines: 1, scaler: scaler)
      ..layout();
    final size = painter.size;
    painter.dispose();
    return size;
  }

  // How tall the words under the photo are. Without a listing, it leaves
  // room for three-line names, times and allergens.
  static double _textHeight(
    BuildContext context,
    Listing? listing, {
    required double width,
    required bool showBadges,
    required bool inStallPane,
    required bool withActions,
  }) {
    final theme = Theme.of(context);
    final muted = _mutedStyle(theme);
    final inner = width - AppSpacing.sm * 2;
    final infoWidth =
        inner - _InfoLine.iconSizeOf(context) - _InfoLine.gapOf(context);
    final mutedLine = _heightOf(
      context,
      TextSpan(text: 'Ag', style: muted),
      inner,
    );
    double lines(String? text, TextStyle? style, double width, int maxLines) =>
        text == null
        ? _heightOf(
            context,
            TextSpan(
              text: List.filled(maxLines, 'Ag').join('\n'),
              style: style,
            ),
            width,
          )
        : _heightOf(
            context,
            TextSpan(text: text, style: style),
            width,
            maxLines: maxLines,
          );

    var height = AppSpacing.sm * 2;
    if (_showsStall(listing, showBadges, inStallPane)) height += mutedLine;
    height += lines(
      listing?.title,
      _titleStyle(theme),
      inner,
      _titleLines(context, width),
    );
    height += AppSpacing.xs;
    height += _priceHeight(context, listing, inner, showBadges: showBadges);
    height += AppSpacing.xs;
    height +=
        _infoGap +
        (listing == null
            ? lines(null, muted, infoWidth, _infoLines(context, width))
            : _heightOf(
                context,
                highlightTomorrow(
                  context,
                  pickupLabel(context, listing, compact: true),
                  muted,
                ),
                infoWidth,
              ));
    if (_showsStock(showBadges, inStallPane)) height += _infoGap + mutedLine;
    height +=
        _infoGap +
        lines(
          listing == null ? null : _allergenText(listing),
          muted,
          infoWidth,
          _infoLines(context, width),
        );
    if (withActions) {
      height += ListingIconButton.boxSize(context) - AppSpacing.sm;
    }
    return height;
  }

  // When the prices and the card icon don't all fit on one line, the icon
  // comes straight after the price, so it never sits alone on a line.
  static bool _cardIconFirst(
    BuildContext context,
    Listing? listing,
    double width,
  ) {
    final theme = Theme.of(context);
    final price = _sizeOf(
      context,
      TextSpan(
        text: moneyLabel(listing?.discountedPrice ?? 9999.99),
        style: _priceStyle(theme),
      ),
    ).width;
    final old = _sizeOf(
      context,
      TextSpan(
        text: moneyLabel(listing?.originalPrice ?? 9999.99),
        style: _mutedStyle(theme)
            ?.copyWith(decoration: TextDecoration.lineThrough),
      ),
    ).width;
    final icon = LargeText.icon(context, _cardIconSize);
    return price + old + icon + AppSpacing.sm * 2 > width;
  }

  // The prices and card icon wrap onto a second line when they don't fit.
  static double _priceHeight(
    BuildContext context,
    Listing? listing,
    double width, {
    required bool showBadges,
  }) {
    final theme = Theme.of(context);
    final price = _sizeOf(
      context,
      TextSpan(
        text: moneyLabel(listing?.discountedPrice ?? 9999.99),
        style: _priceStyle(theme),
      ),
    );
    final old = _sizeOf(
      context,
      TextSpan(
        text: moneyLabel(listing?.originalPrice ?? 9999.99),
        style: _mutedStyle(theme)
            ?.copyWith(decoration: TextDecoration.lineThrough),
      ),
    );
    final iconSize = LargeText.icon(context, _cardIconSize);
    final icon = Size(iconSize, iconSize);
    final withIcon = listing == null || (listing.acceptsCard && showBadges);
    final first = withIcon && _cardIconFirst(context, listing, width);
    final items = [price, if (first) icon, old, if (withIcon && !first) icon];
    var total = 0.0;
    var runWidth = 0.0;
    var runHeight = 0.0;
    for (final item in items) {
      final needed = runWidth == 0
          ? item.width
          : runWidth + AppSpacing.sm + item.width;
      if (runWidth > 0 && needed > width) {
        total += runHeight;
        runWidth = item.width;
        runHeight = item.height;
      } else {
        runWidth = needed;
        runHeight = math.max(runHeight, item.height);
      }
    }
    return total + runHeight;
  }

  static String _allergenText(Listing listing) =>
      'Allergens: ${listing.allergenSummary}';

  // Ribbons and pills on the photo stop growing early, so they stay small
  // corners at large text.
  static TextScaler _onPhoto(BuildContext context) =>
      LargeText.ribbonScaler(context);

  static Size _pill(BuildContext context, String text) =>
      DistancePill.pillSize(context, text, scaler: _onPhoto(context));

  static double _ribbonHeight(BuildContext context) =>
      _pill(context, 'Ag').height + 2;

  // How tall the photo must be for its badges not to overlap.
  static double _photoNeed(
    BuildContext context,
    Listing? listing,
    double width, {
    required bool showBadges,
  }) {
    if (!showBadges) return 0;
    final pill = _pill(context, 'Save 99%');
    final ribbon = _ribbonHeight(context);
    final nonHalal = listing?.isHalal == false || listing == null;
    var top = ribbon;
    if (nonHalal) {
      final ribbonWidth = _pill(context, 'Only 99 left!').width + 2;
      final halalWidth = _pill(context, 'Non-Halal').width;
      if (ribbonWidth + halalWidth + AppSpacing.sm * 2 > width) {
        top += AppSpacing.xs + pill.height;
      }
    }
    final distance = PhotoDistance.widthFor(
      context,
      '99.9 km',
      scaler: _onPhoto(context),
    );
    final besideRoom = width - AppSpacing.sm * 3 - pill.width;
    final bottom = besideRoom < distance
        ? pill.height * 2 + AppSpacing.xs
        : pill.height;
    return AppSpacing.sm * 3 + top + bottom;
  }

  String _semanticLabel() {
    final stall = listing.stallName;
    return [
      listing.title,
      moneyLabel(listing.discountedPrice),
      if (stall != null && !inStallPane && showBadges) 'from $stall',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textHeight = _textHeight(
          context,
          listing,
          width: constraints.maxWidth,
          showBadges: showBadges,
          inStallPane: inStallPane,
          withActions: actions != null,
        );
        final photoFor = photoHeightFor(
          context,
          listing,
          constraints.maxWidth,
          showBadges: showBadges,
        );
        // In a grid or row of equal cards, the photo keeps its own height
        // and the words get the rest. Squeezed into less room than it needs
        // (only when a page gives it a fixed height), the words are clipped
        // at the bottom rather than overflow.
        final photoHeight = constraints.hasBoundedHeight
            ? math.max(
                0.0,
                math.min(photoFor, constraints.maxHeight - textHeight),
              )
            : photoFor;
        final textBox = constraints.hasBoundedHeight
            ? math.max(0.0, constraints.maxHeight - photoHeight)
            : textHeight;
        return _build(context, photoHeight, textBox, constraints.maxWidth);
      },
    );
  }

  Widget _build(
    BuildContext context,
    double photoHeight,
    double textHeight,
    double width,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = _mutedStyle(theme);
    final now = DateTime.now();
    final unlisted = listing.unlistedLabelAt(now);
    final badge = showBadges ? listing.badgeAt(now) : null;
    // The stall takes Card Payment. A vendor's own cards leave it out: it is
    // their own setting.
    final showCard = listing.acceptsCard && unlisted == null && showBadges;
    final cardFirst =
        showCard && _cardIconFirst(context, listing, width - AppSpacing.sm * 2);
    final showRelist =
        onRelist != null && !showBadges && listing.canRelistAt(now);
    final ribbons = unlisted == null
        ? null
        : Positioned(
            top: AppSpacing.sm,
            left: 0,
            child: _onPhotoScale(
              context,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Ribbon(
                    text: unlisted,
                    color: AppColors.endingSoon,
                    fill: AppColors.endingSoonPale,
                  ),
                  // Relisted while turned off: a second ribbon under the first.
                  if (relisted) ...[
                    const SizedBox(height: AppSpacing.xs),
                    KeyedSubtree(
                      key: const ValueKey('relisted-ribbon'),
                      child: _Ribbon(
                        text: 'Relisted',
                        color: colors.primary,
                        fill: AppColors.page,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
    // Non-Halal goes under the stock ribbon when both don't fit side by side.
    final nonHalal = unlisted == null && listing.isHalal == false;
    var halalTop = AppSpacing.sm;
    var halalLeft = false;
    if (nonHalal && badge != null) {
      final ribbonWidth = _sizeOf(
        context,
        TextSpan(
          text: ListingRibbon.textOf(badge, listing),
          style: _Ribbon.style(context, null),
        ),
        scaler: _onPhoto(context),
      ).width;
      final halalWidth = _pill(context, 'Non-Halal').width;
      if (ribbonWidth + AppSpacing.sm * 2 + 2 + halalWidth + AppSpacing.sm * 2 >
          width) {
        halalLeft = true;
        halalTop = AppSpacing.sm + _ribbonHeight(context) + AppSpacing.xs;
      }
    }
    // With "Relist Now", the picture and text fade but its label doesn't;
    // otherwise the whole card fades.
    Widget faded(Widget child) =>
        showRelist ? Opacity(opacity: 0.7, child: child) : child;
    // With "Relist Now", the text area has its own tap and ripple.
    Widget textTap(Widget child) => showRelist && onTap != null
        ? Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey('listing-card-${listing.id}'),
              onTap: onTap,
              child: child,
            ),
          )
        : child;

    final stall = listing.stallName;
    final card = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: unlisted == null ? AppShadows.card : null,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: photoHeight,
            child: _withRelist(
              showRelist ? onRelist : null,
              onPhoto: listing.cardImageUrl != null,
              ribbons: ribbons,
              faded(
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: unlisted == null
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppColors.primaryPale,
                              AppColors.primarySoft,
                            ],
                          )
                        : null,
                    color: unlisted == null ? null : AppColors.unlisted,
                  ),
                  child: _onPhotoScale(
                    context,
                    Stack(
                      fit: StackFit.expand,
                      children: [
                        ListingImage(
                          url: listing.cardImageUrl,
                          category: listing.category,
                          greyed: unlisted != null,
                          greyColor: AppColors.unlisted,
                          showIcon: !showRelist,
                          iconSize: math.min(48, photoHeight * 0.4),
                        ),
                        if (badge != null)
                          Positioned(
                            top: AppSpacing.sm,
                            left: 0,
                            child: ListingRibbon(
                              badge: badge,
                              listing: listing,
                            ),
                          ),
                        if (nonHalal)
                          Positioned(
                            top: halalTop,
                            right: halalLeft ? null : AppSpacing.sm,
                            left: halalLeft ? AppSpacing.sm : null,
                            child: _Pill(
                              text: 'Non-Halal',
                              color: colors.onSurface,
                            ),
                          ),
                        if (showBadges && unlisted == null)
                          Positioned(
                            bottom: AppSpacing.sm,
                            right: AppSpacing.sm,
                            child: SavePill(listing: listing),
                          ),
                        if (unlisted == null && !showRelist && !inStallPane)
                          PhotoDistance(
                            pin: listing.pickupLocation,
                            besideText: showBadges
                                ? 'Save ${listing.savePercent}%'
                                : null,
                            topReserved: halalLeft
                                ? halalTop + _pill(context, 'Non-Halal').height
                                : AppSpacing.sm +
                                      (badge == null
                                          ? 0
                                          : _ribbonHeight(context)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: textHeight,
            child: textTap(
              faded(
                ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    maxHeight: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_showsStall(listing, showBadges, inStallPane))
                            Text(
                              'From $stall',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: muted,
                            ),
                          Text(
                            listing.title,
                            maxLines: _titleLines(context, width),
                            overflow: TextOverflow.ellipsis,
                            style: _titleStyle(theme),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Wrap(
                            spacing: AppSpacing.sm,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                moneyLabel(listing.discountedPrice),
                                maxLines: 1,
                                softWrap: false,
                                style: _priceStyle(theme)?.copyWith(
                                  color: unlisted == null
                                      ? colors.primary
                                      : AppColors.textMuted,
                                ),
                              ),
                              if (showCard && cardFirst)
                                Icon(
                                  Icons.credit_card,
                                  key: const ValueKey('card-accepted-icon'),
                                  size: LargeText.icon(context, _cardIconSize),
                                  color: colors.primary,
                                  semanticLabel: cardAcceptedLabel,
                                ),
                              Text(
                                moneyLabel(listing.originalPrice),
                                maxLines: 1,
                                softWrap: false,
                                style: muted?.copyWith(
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                              if (showCard && !cardFirst)
                                Icon(
                                  Icons.credit_card,
                                  key: const ValueKey('card-accepted-icon'),
                                  size: LargeText.icon(context, _cardIconSize),
                                  color: colors.primary,
                                  semanticLabel: cardAcceptedLabel,
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          _InfoLine(
                            icon: listing.repeat == null
                                ? Icons.schedule
                                : Icons.event_repeat,
                            text: pickupLabel(context, listing, compact: true),
                            maxLines: null,
                          ),
                          if (_showsStock(showBadges, inStallPane))
                            _InfoLine(
                              icon: Icons.inventory_2_outlined,
                              text: '${listing.quantityAvailable} in stock',
                            ),
                          _InfoLine(
                            icon: Icons.info_outline,
                            text: _allergenText(listing),
                            maxLines: _infoLines(context, width),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final tapArea = onTap == null
        ? null
        : Semantics(
            button: true,
            label: _semanticLabel(),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: ValueKey('listing-card-${listing.id}'),
                borderRadius: BorderRadius.circular(AppRadius.lg),
                onTap: onTap,
                onLongPress: onShowVendor,
                onTapDown: onPressDown == null ? null : (_) => onPressDown!(),
              ),
            ),
          );

    if (unlisted == null) {
      if (tapArea == null && !relisted) return card;
      return Stack(
        fit: StackFit.expand,
        children: [
          card,
          if (relisted)
            Positioned(
              key: const ValueKey('relisted-ribbon'),
              top: AppSpacing.sm,
              left: 0,
              child: _onPhotoScale(
                context,
                _Ribbon(
                  text: 'Relisted',
                  color: colors.primary,
                  fill: AppColors.page,
                ),
              ),
            ),
          ?tapArea,
          // Above the tap area, so the buttons take their own taps.
          if (actions != null) Positioned(right: 0, bottom: 0, child: actions!),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (showRelist) card else Opacity(opacity: 0.7, child: card),
        // With "Relist Now" the ribbons sit inside the picture, under it.
        if (!showRelist) ?ribbons,
        if (!showRelist) ?tapArea,
      ],
    );
  }
}

Widget _onPhotoScale(BuildContext context, Widget child) => MediaQuery(
  data: MediaQuery.of(context)
      .copyWith(textScaler: ListingCard._onPhoto(context)),
  child: child,
);

// The greyed picture shows "Relist Now"; tapping the picture relists. Over a
// photo, a dark shade with white words keeps it readable; without a photo
// the words stay green on the plain background.
Widget _withRelist(
  VoidCallback? onRelist,
  Widget picture, {
  bool onPhoto = false,
  Widget? ribbons,
}) {
  if (onRelist == null) return picture;
  return Stack(
    fit: StackFit.expand,
    children: [
      picture,
      if (onPhoto)
        Builder(
          builder: (context) => ColoredBox(
            key: const ValueKey('relist-now-shade'),
            color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.45),
          ),
        ),
      ?ribbons,
      Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('card-relist'),
          onTap: onRelist,
          child: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              final color = onPhoto
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.primary;
              // Shrinks rather than overflow a small picture or large text.
              return Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      key: const ValueKey('relist-now'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.replay, size: 32, color: color),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Relist Now',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: color,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ],
  );
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text, this.maxLines = 1});

  final IconData icon;
  final String text;
  final int? maxLines;

  static double iconSizeOf(BuildContext context) => LargeText.icon(context, 13);
  static double gapOf(BuildContext context) =>
      LargeText.gap(context, AppSpacing.xs);

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    final iconSize = iconSizeOf(context);
    final line = MediaQuery.textScalerOf(context)
        .scale((style?.fontSize ?? 12) * (style?.height ?? 1.33));
    return Padding(
      padding: const EdgeInsets.only(top: ListingCard._infoGap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: math.max(line, iconSize),
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 350),
              // The new icon fades in where the old one was.
              layoutBuilder: (current, previous) => current ?? const SizedBox(),
              child: Icon(
                icon,
                key: ValueKey(icon),
                size: iconSize,
                color: AppColors.textMuted,
              ),
            ),
          ),
          SizedBox(width: gapOf(context)),
          Expanded(
            child: Text.rich(
              highlightTomorrow(context, text, style),
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class ListingRibbon extends StatelessWidget {
  const ListingRibbon({super.key, required this.badge, required this.listing});

  final ListingBadge badge;
  final Listing listing;

  static String textOf(ListingBadge badge, Listing listing) => switch (badge) {
    ListingBadge.lowStock => listing.lowStockLabel,
    ListingBadge.sellingFast => 'Selling Fast',
    ListingBadge.endingSoon => 'Ending Soon',
    ListingBadge.isNew => 'New',
  };

  @override
  Widget build(BuildContext context) {
    return switch (badge) {
      ListingBadge.lowStock => _Ribbon(
        text: listing.lowStockLabel,
        color: AppColors.lowStock,
        fill: AppColors.lowStockPale,
      ),
      ListingBadge.sellingFast => const _Ribbon(
        text: 'Selling Fast',
        color: AppColors.sellingFast,
        fill: AppColors.sellingFastPale,
      ),
      ListingBadge.endingSoon => const _Ribbon(
        text: 'Ending Soon',
        color: AppColors.endingSoon,
        fill: AppColors.endingSoonPale,
      ),
      ListingBadge.isNew => const _Ribbon(
        text: 'New',
        color: AppColors.primary,
        fill: AppColors.page,
      ),
    };
  }
}

class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text, required this.color, required this.fill});

  final String text;
  final Color color;
  final Color fill;

  static TextStyle? style(BuildContext context, Color? color) =>
      Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: color, fontWeight: FontWeight.w700);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: color),
        borderRadius: const BorderRadius.horizontal(
          right: Radius.circular(AppRadius.md),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(text, style: style(context, color)),
      ),
    );
  }
}

class SavePill extends StatelessWidget {
  const SavePill({super.key, required this.listing});

  final Listing listing;

  @override
  Widget build(BuildContext context) =>
      _Pill(text: 'Save ${listing.savePercent}%', color: AppColors.onWarning);
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
