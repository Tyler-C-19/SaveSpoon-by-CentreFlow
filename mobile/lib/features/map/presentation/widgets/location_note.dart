import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../data/position_source.dart';
import '../providers/user_location_provider.dart';

// What the customer's location is for where the note shows.
enum LocationPurpose { nearby, distances }

// Says why no distance shows, with the one action that can fix it.
// Shows nothing when location is fully allowed.
class LocationNote extends StatelessWidget {
  const LocationNote({
    super.key,
    this.padding = EdgeInsets.zero,
    this.purpose = LocationPurpose.nearby,
    this.askWhenUnknown = false,
  }) : compact = false;

  // One short line with a Turn On button, for where Nearest is picked.
  // Nothing shows while location is allowed, even when only approximate.
  const LocationNote.compact({super.key, this.padding = EdgeInsets.zero})
    : purpose = LocationPurpose.nearby,
      askWhenUnknown = false,
      compact = true;

  final EdgeInsetsGeometry padding;
  final LocationPurpose purpose;
  final bool compact;
  // Location was never asked about: offer Allow Location too (once the page
  // has finished checking, so nothing flashes while it does).
  final bool askWhenUnknown;

  // Whether the note shows its button, whose tap area already leaves room
  // under the words.
  static bool showsAction(
    UserLocationProvider? location, {
    bool askWhenUnknown = false,
  }) => switch (location?.access) {
    LocationAccess.denied ||
    LocationAccess.deniedForever ||
    LocationAccess.serviceOff => true,
    LocationAccess.unknown => askWhenUnknown,
    _ => false,
  };

  static const double _buttonTuck = 0.8;

  static const String off = 'Location is off';
  static const String turnOn = 'Turn On';

  static const String switchedOff =
      'Location is off for SaveSpoon. Turn it on to discover food near you.';
  static const String switchedOffDistances =
      'Location is off for SaveSpoon. Turn it on to see how far away each '
      'meal is.';
  static const String turnOnLocation = 'Turn On Location';

  static const String approximate =
      'Using approximate location, so distances are estimates.';
  static const String denied = 'Allow location to discover food near you.';
  static const String deniedForever =
      'Location permissions are off for SaveSpoon. Allow them in Settings to '
      'discover food near you.';
  static const String serviceOff =
      "Your phone's location is off. Turn it on to discover food near you.";
  static const String deniedDistances =
      'Allow location to see how far away each meal is.';
  static const String deniedForeverDistances =
      'Location permissions are off for SaveSpoon. Allow them in Settings to '
      'see how far away each meal is.';
  static const String serviceOffDistances =
      "Your phone's location is off. Turn it on to see how far away each "
      'meal is.';

  static bool _fitsOneLine(BuildContext context, String label, double width) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge?.merge(
      theme.textButtonTheme.style?.textStyle?.resolve(const {}),
    );
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final fits = painter.width + 2 * AppSpacing.md <= width;
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final location = context.watch<UserLocationProvider?>();
    if (location == null) return const SizedBox.shrink();
    final forDistances = purpose == LocationPurpose.distances;
    final (
      String message,
      String? action,
      VoidCallback? onAction,
    ) = switch (location.access) {
      // Switched off in the app while the phone still allows it.
      LocationAccess.denied when !location.enabled => (
        forDistances ? switchedOffDistances : switchedOff,
        turnOnLocation,
        location.requestAndLocate,
      ),
      LocationAccess.allowed when location.approximate => (
        approximate,
        null,
        null,
      ),
      LocationAccess.unknown when askWhenUnknown => (
        forDistances ? deniedDistances : denied,
        'Allow Location',
        location.requestAndLocate,
      ),
      LocationAccess.denied => (
        forDistances ? deniedDistances : denied,
        'Allow Location',
        location.requestAndLocate,
      ),
      LocationAccess.deniedForever => (
        forDistances ? deniedForeverDistances : deniedForever,
        'Open Settings',
        location.source.openAppSettings,
      ),
      LocationAccess.serviceOff => (
        forDistances ? serviceOffDistances : serviceOff,
        turnOnLocation,
        location.source.openLocationSettings,
      ),
      _ => ('', null, null),
    };
    if (message.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    // Darker than the usual grey so the small words stay readable.
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final iconSize = LargeText.icon(context, 16);
    if (compact) {
      if (onAction == null) return const SizedBox.shrink();
      return Padding(
        padding: padding,
        child: Row(
          key: const ValueKey('location-note-compact'),
          children: [
            Icon(
              Icons.location_off_outlined,
              size: iconSize,
              color: AppColors.textMuted,
            ),
            SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
            Expanded(
              child: Text(
                off,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ),
            TextButton(
              key: const ValueKey('location-note-turn-on'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onAction,
              child: const Text(
                turnOn,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      );
    }
    final lineHeight = MediaQuery.textScalerOf(context)
        .scale((muted?.fontSize ?? 12) * (muted?.height ?? 1.33));
    return Padding(
      padding: padding,
      child: Row(
        key: const ValueKey('location-note'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: lineHeight > iconSize ? lineHeight : iconSize,
            child: Icon(
              Icons.info_outline,
              size: iconSize,
              color: AppColors.textMuted,
            ),
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(right: action == null ? 0 : 12),
                  child: Text(message, style: muted),
                ),
                if (action != null)
                  LayoutBuilder(
                    builder: (context, box) {
                      // Tucked up under the message while its words fit on
                      // one line: the button's own padding already spaces it
                      // from the words. A wrapped label is never pulled up
                      // over them.
                      final tuck = _fitsOneLine(context, action, box.maxWidth);
                      return Align(
                        alignment: Alignment.bottomRight,
                        heightFactor: tuck ? _buttonTuck : 1,
                        child: TextButton(
                          key: const ValueKey('location-note-action'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: onAction,
                          child: Text(action, textAlign: TextAlign.end),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
