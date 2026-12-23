import 'dart:math' as math;

import 'package:flutter/widgets.dart';

abstract final class LargeText {
  static const double largeFrom = 1.5;
  static const double smallScreenBelow = 360;
  static const double iconCap = 1.6;
  static const double buttonIconCap = 1.3;
  static const double ribbonCap = 1.3;

  // Measured at a small size: Android 14 and later grow large text less
  // than small text, so its 1.5 setting turns 14 sp into only about 20 sp
  // while small sizes still grow by the full 1.5.
  static const double _reference = 10;

  static double scaleOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_reference) / _reference;

  static bool isLarge(BuildContext context) => scaleOf(context) >= largeFrom;

  static bool isSmallScreen(BuildContext context) =>
      MediaQuery.sizeOf(context).width < smallScreenBelow;

  // Large text or a narrow phone: cards stack their photo above the words.
  static bool isCompact(BuildContext context) =>
      isLarge(context) || isSmallScreen(context);

  static double iconScale(BuildContext context, {double cap = iconCap}) =>
      math.min(math.max(1.0, scaleOf(context)), cap);

  static double icon(BuildContext context, double base) =>
      base * iconScale(context);

  static double buttonIcon(BuildContext context, [double base = 18]) =>
      base * iconScale(context, cap: buttonIconCap);

  // Ribbons and pills on photos stop growing early so they keep to a corner.
  static TextScaler ribbonScaler(BuildContext context) {
    final scale = math.min(scaleOf(context), ribbonCap);
    return TextScaler.linear(scale);
  }

  // A gap that grows with the text, for icon-to-text spacing.
  // A labelled button's icon, left out at large text so the words get the
  // room.
  static Widget? buttonLead(BuildContext context, Widget icon) =>
      isLarge(context) ? null : icon;

  static double gap(BuildContext context, double base) =>
      base * iconScale(context);
}
