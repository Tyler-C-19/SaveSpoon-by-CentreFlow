import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/setting_off_note.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../data/position_source.dart';
import '../providers/user_location_provider.dart';

// Whether the phone lets SaveSpoon use location. On is a plain row; Off is
// the same warning box as notifications being off, with the way to turn it
// on.
class LocationSetting extends StatelessWidget {
  const LocationSetting({super.key, required this.id});

  final String id;

  // Android stops asking once location is denied for good, and can't turn
  // the phone's location on for the app, so those cases open Settings.
  Future<void> _turnOn(UserLocationProvider location) async {
    switch (location.access) {
      case LocationAccess.deniedForever:
        await location.source.openAppSettings();
      case LocationAccess.serviceOff:
        await location.source.openLocationSettings();
      case LocationAccess.unknown || LocationAccess.denied:
        await location.askPermission();
      case LocationAccess.allowed:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final location = context.watch<UserLocationProvider?>();
    if (location == null) return const SizedBox.shrink();
    final access = location.access;
    final labelStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    final on = access == LocationAccess.allowed;
    // The icon is taller than the small label and spills above it; the fold
    // clips to its box, so the box starts that much higher.
    final spill = math.max(
      0.0,
      (LargeText.icon(context, 20) -
              FirstLineIcon.lineHeight(context, labelStyle)) /
          2,
    );
    return Padding(
      key: ValueKey(id),
      padding: const EdgeInsets.only(
        right: AppSpacing.sm,
        bottom: AppSpacing.sm,
      ),
      // Off and On fold into each other, as notifications do.
      child: Transform.translate(
        offset: Offset(0, -spill),
        child: FoldSwitcher(
          child: Padding(
            key: ValueKey(on ? '$id-on-box' : '$id-off-box'),
            padding: EdgeInsets.only(top: spill),
            child: on
                ? SettingOffNote(
                    key: ValueKey('$id-on'),
                    icon: Icons.location_on_outlined,
                    label: 'Location',
                    value: 'On',
                  )
                : SettingOffNote(
                    key: ValueKey('$id-off'),
                    icon: Icons.location_off_outlined,
                    label: 'Location',
                    caption: access == LocationAccess.serviceOff
                        ? "The phone's location is off, so distances and Nearest "
                              "can't show."
                        : "Distances and Nearest can't show.",
                    actionKey: ValueKey('$id-turn-on'),
                    actionLabel:
                        access == LocationAccess.deniedForever ||
                            access == LocationAccess.serviceOff
                        ? 'Open Settings'
                        : 'Turn On',
                    onAction: () => _turnOn(location),
                  ),
          ),
        ),
      ),
    );
  }
}
