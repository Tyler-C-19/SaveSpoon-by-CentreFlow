import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'dart:math' as math;

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../seller_profile/domain/geo_point.dart';
import '../../domain/distance.dart';
import '../providers/user_location_provider.dart';

// Vendors look at their own listings, so they never see distances.
bool _isVendor(BuildContext context) =>
    context.read<AuthProvider?>()?.user?.role == 'vendor';

// A small white pill with the distance, for the bottom-left corner of a food
// photo. Nothing shows without the customer's location.
class DistancePill extends StatelessWidget {
  const DistancePill({super.key, required this.pin});

  final GeoPoint? pin;

  static TextStyle? textStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700);

  // Size of a photo pill with [text], such as the Save pill beside this one.
  // [scaler] measures it as it will be drawn, when that differs from here.
  static Size pillSize(
    BuildContext context,
    String text, {
    TextScaler? scaler,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: scaler ?? MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final size = Size(
      painter.width + AppSpacing.sm * 2,
      painter.height + AppSpacing.xs * 2,
    );
    painter.dispose();
    return size;
  }

  @override
  Widget build(BuildContext context) {
    if (_isVendor(context)) return const SizedBox.shrink();
    final here = context.watch<UserLocationProvider?>()?.position;
    final distance = distanceBetween(here, pin);
    if (distance == null) return const SizedBox.shrink();
    return DecoratedBox(
      key: const ValueKey('distance-pill'),
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(AppRadius.md),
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
              Icons.near_me_outlined,
              size: LargeText.icon(context, 12),
              color: AppColors.primary,
            ),
            const SizedBox(width: 2),
            Text(
              distance,
              key: const ValueKey('distance-text'),
              maxLines: 1,
              softWrap: false,
              style: textStyle(context),
            ),
          ],
        ),
      ),
    );
  }
}

// Puts the distance pill in a photo's bottom-left corner, leaving room for a
// pill on the right ([besideText], such as "Save 44%"). When there is no room
// beside it, it sits just above that pill instead, and when the photo is too
// short for that too it is left out: it is never shrunk. [topReserved] is how
// far down the photo's top badges reach. Goes straight in the photo's Stack.
class PhotoDistance extends StatelessWidget {
  const PhotoDistance({
    super.key,
    required this.pin,
    this.besideText,
    this.topReserved = 0,
  });

  final GeoPoint? pin;
  final String? besideText;
  final double topReserved;

  // How wide the pill is with [distance] in it.
  static double widthFor(
    BuildContext context,
    String distance, {
    TextScaler? scaler,
  }) {
    final scale = scaler == null
        ? LargeText.iconScale(context)
        : math.min(math.max(1.0, scaler.scale(14) / 14), LargeText.iconCap);
    return DistancePill.pillSize(context, distance, scaler: scaler).width +
        12 * scale +
        2;
  }

  @override
  Widget build(BuildContext context) {
    if (_isVendor(context)) return const SizedBox.shrink();
    final here = context.watch<UserLocationProvider?>()?.position;
    final distance = distanceBetween(here, pin);
    if (distance == null) return const SizedBox.shrink();
    final beside = besideText;
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final full = constraints.maxWidth - AppSpacing.sm * 2;
          final besideSize = beside == null
              ? Size.zero
              : DistancePill.pillSize(context, beside);
          final width = widthFor(context, distance);
          final room =
              full - (beside == null ? 0 : besideSize.width + AppSpacing.sm);
          final lift = room < width ? besideSize.height + AppSpacing.xs : 0.0;
          final height = DistancePill.pillSize(context, distance).height;
          final tooLow =
              constraints.maxHeight <
              topReserved + lift + height + AppSpacing.sm * 2;
          if (width > full || tooLow) return const SizedBox.shrink();
          return Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.sm,
                AppSpacing.sm,
                AppSpacing.sm + lift,
              ),
              child: DistancePill(pin: pin),
            ),
          );
        },
      ),
    );
  }
}

// "350 m away" on its own green line, for an address. Nothing without the
// customer's location.
class DistanceLine extends StatelessWidget {
  const DistanceLine({super.key, required this.pin});

  final GeoPoint? pin;

  @override
  Widget build(BuildContext context) {
    final away = distanceAwayFrom(context, pin);
    if (away == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('distance-line'),
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        children: [
          Icon(
            Icons.near_me_outlined,
            size: LargeText.icon(context, 14),
            color: AppColors.primary,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
          Flexible(
            child: Text(
              away,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// "350 m away" for one pin, or null.
String? distanceAwayFrom(BuildContext context, GeoPoint? pin) {
  if (_isVendor(context)) return null;
  final here = context.watch<UserLocationProvider?>()?.position;
  final distance = distanceBetween(here, pin);
  return distance == null ? null : '$distance away';
}
