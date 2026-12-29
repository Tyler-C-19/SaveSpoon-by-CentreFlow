import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../map/data/position_source.dart';
import '../../../map/presentation/providers/user_location_provider.dart';

import '../../../../core/widgets/page_app_bar.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/setting_off_note.dart';
import '../../../profile/presentation/widgets/profile_heading.dart';
import '../../data/notification_repository.dart';
import '../../domain/app_notification.dart';
import '../providers/notifications_controller.dart';
import '../widgets/notification_settings_section.dart';

const savedMessage = 'Notification settings saved.';

// Like Edit Account Details: the switches, and Save Changes once something
// changes. Closing after a save returns the message for My Profile. While
// notifications are off on the phone, only the note to turn them on shows.
class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key, required this.role});

  final String role;

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  NotificationPrefs? _saved;
  NotificationPrefs? _draft;
  // Use my location, as shown when the page opened and as switched now.
  bool? _savedUseLocation;
  bool? _useLocation;
  bool? _phoneAllowed;
  String? _loadError;
  String? _saveError;
  bool _saving = false;
  bool _askedAgain = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await context.read<NotificationRepository>().fetchPrefs();
      if (!mounted) return;
      setState(() {
        _saved = prefs;
        _draft = prefs;
        _loadError = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  bool get _changed {
    final saved = _saved;
    final draft = _draft;
    return (saved != null && draft != null && !draft.sameAs(saved)) ||
        _useLocation != _savedUseLocation;
  }

  // Switched on while the phone doesn't allow it: Android asks, or once it
  // won't ask any more, its Settings open.
  Future<void> _applyLocation(UserLocationProvider location, bool on) async {
    await location.setEnabled(on);
    if (!on || location.phoneAccess == LocationAccess.allowed) return;
    switch (location.phoneAccess) {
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

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    final controller = context.read<NotificationsController?>();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final location = context.read<UserLocationProvider?>();
    final useLocation = _useLocation;
    try {
      if (location != null &&
          useLocation != null &&
          useLocation != _savedUseLocation) {
        await _applyLocation(location, useLocation);
      }
      if (!mounted) return;
      await context.read<NotificationRepository>().savePrefs(_draft!);
      await controller?.syncReminders();
      if (mounted) navigator.pop(savedMessage);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = e.message;
      });
    }
  }

  Future<void> _turnOn(NotificationsController controller) async {
    if (_askedAgain) return controller.openSettings();
    final on = await controller.turnOn();
    if (mounted && !on) setState(() => _askedAgain = true);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NotificationsController?>();
    final draft = _draft;
    final off = controller != null && !controller.permitted;
    // A customer's Location shares this page, as it shares the card in
    // My Profile.
    final location = context.watch<UserLocationProvider?>();
    final withLocation = widget.role == 'customer' && location != null;
    // Allowed in the phone's Settings (or by Turn On) while this page is open:
    // the switch starts from the app's own choice.
    final phoneAllowed = location?.phoneAccess == LocationAccess.allowed;
    if (location != null && phoneAllowed != _phoneAllowed) {
      _phoneAllowed = phoneAllowed;
      _savedUseLocation = _useLocation = phoneAllowed && location.enabled;
    }
    final switches = [
      ...notificationSwitchesFor(widget.role),
      if (withLocation) _locationSwitch,
    ];
    return Scaffold(
      appBar: pageAppBar(
        context,
        title: withLocation
            ? 'Notifications and Location'
            : 'Notification Settings',
      ),
      body: SafeArea(
        child: draft == null
            ? _loadError == null
                  ? const Center(child: CircularProgressIndicator())
                  // Try Again stays in view; the words scroll above it.
                  : StateArea(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: LoadError(
                        title: "Couldn't load your notification settings",
                        message: _loadError!,
                        onRetry: () {
                          setState(() => _loadError = null);
                          _load();
                        },
                      ),
                    )
            : ScrollEdgeFade(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Vendors only have notifications here, so the page
                      // title says it; customers' page has Location too.
                      if (withLocation) ...[
                        Text(
                          'Notifications',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      // Opens the customer's Notifications section beside Location; a
                      // vendor's page is only notifications, which its title says.
                      if (withLocation) ...[
                        PageCaption(
                          'Choose which notifications SaveSpoon sends to your '
                          'phone. All of them still appear in your in-app '
                          'inbox.',
                        ),
                        const SizedBox(height: AppSpacing.lg),
                      ],
                      NotificationStateSwitcher(
                        child: off
                            ? NotificationsOffNote(
                                key: const ValueKey('off'),
                                askedAgain: _askedAgain,
                                onTurnOn: () => _turnOn(controller),
                              )
                            : Column(
                                key: const ValueKey('on'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final item in notificationSwitchesFor(
                                    widget.role,
                                  ))
                                    _SwitchRow(
                                      item: item,
                                      all: switches,
                                      value: draft.isOn(item.key),
                                      onChanged: _saving
                                          ? null
                                          : (on) => setState(
                                              () => _draft = draft.withValue(
                                                item.key,
                                                on,
                                              ),
                                            ),
                                    ),
                                  if (controller != null)
                                    _PhoneSettingsRow(
                                      key: const ValueKey(
                                        'phone-notification-settings',
                                      ),
                                      caption:
                                          'Turn all SaveSpoon notifications on '
                                          'or off, or change their sound',
                                      onTap: controller.openSettings,
                                    ),
                                ],
                              ),
                      ),
                      if (withLocation) ...[
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          'Location',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        PageCaption(
                          'Shows how far away each stall is and lets you sort '
                          'food by Nearest. Only used while the app is open.',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        // Like notifications: while the phone blocks it, Off
                        // with the way to turn it on; once allowed, the switch.
                        NotificationStateSwitcher(
                          child: location.phoneAccess != LocationAccess.allowed
                              ? Padding(
                                  key: const ValueKey('settings-location-off'),
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.md,
                                  ),
                                  child: SettingOffNote(
                                    icon: Icons.location_off_outlined,
                                    label: 'Location',
                                    caption:
                                        "Distances and Nearest can't show.",
                                    actionKey: const ValueKey(
                                      'settings-location-turn-on',
                                    ),
                                    actionLabel:
                                        location.phoneAccess ==
                                                LocationAccess.deniedForever ||
                                            location.phoneAccess ==
                                                LocationAccess.serviceOff
                                        ? 'Open Settings'
                                        : 'Turn On',
                                    onAction: () =>
                                        _applyLocation(location, true),
                                  ),
                                )
                              : Column(
                                  key: const ValueKey('settings-location-on'),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _SwitchRow(
                                      key: const ValueKey(
                                        'settings-use-location',
                                      ),
                                      item: _locationSwitch,
                                      all: switches,
                                      value: _useLocation ?? false,
                                      onChanged: _saving || _useLocation == null
                                          ? null
                                          : (on) => setState(
                                              () => _useLocation = on,
                                            ),
                                    ),
                                    // The same way out to the phone's settings as
                                    // notifications, once the phone allows location.
                                    _PhoneSettingsRow(
                                      key: const ValueKey(
                                        'phone-location-settings',
                                      ),
                                      caption: "Turn SaveSpoon's location access off",
                                      onTap: location.source.openAppSettings,
                                    ),
                                  ],
                                ),
                        ),
                      ],
                      // Saves every choice on the page, so it ends the page.
                      ...[
                        const SizedBox(height: AppSpacing.lg),
                        ErrorText(_saveError),
                        AppButton(
                          key: const ValueKey('notification-settings-save'),
                          label: 'Save Changes',
                          isLoading: _saving,
                          onPressed: _changed ? _save : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

// Opens SaveSpoon in the phone's Settings, to turn all its notifications on or
// off, or change their sound and vibration.
class _PhoneSettingsRow extends StatelessWidget {
  const _PhoneSettingsRow({
    super.key,
    required this.caption,
    required this.onTap,
  });

  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TwoLineIcon(
              Icons.phone_android_outlined,
              color: AppColors.textMuted,
              titleStyle: textTheme.bodyLarge,
              lineStyle: textTheme.bodySmall,
            ),
            SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Phone settings', style: textTheme.bodyLarge),
                  Text(
                    caption,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            TwoLineIcon(
              Icons.open_in_new,
              color: AppColors.textMuted,
              titleStyle: textTheme.bodyLarge,
              lineStyle: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

const _locationSwitch = NotificationSwitch(
  'location',
  'Use my location',
  'Distances to stalls and the Nearest sort',
  Icons.location_on_outlined,
);

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.item,
    required this.all,
    required this.value,
    required this.onChanged,
  });

  final NotificationSwitch item;
  // Every switch on the page: when one has to go under its words, all do.
  final List<NotificationSwitch> all;
  final bool value;
  final ValueChanged<bool>? onChanged;

  // Narrower than this beside the switch, the words would run one or two to
  // a line, so the switch goes under them.
  static const double _fewestForWords = 150;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.label, style: textTheme.bodyLarge),
        Text(
          item.caption,
          style: textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
        ),
      ],
    );
    final toggle = Switch(
      key: ValueKey('notification-switch-${item.key}'),
      value: value,
      onChanged: onChanged,
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: LayoutBuilder(
          builder: (context, box) {
            final lead =
                LargeText.icon(context, 20) +
                LargeText.gap(context, AppSpacing.sm);
            // Beside the switch only when every label still fits one line.
            final room = box.maxWidth - lead - AppSpacing.sm - 60;
            var beside = room >= _fewestForWords;
            for (final other in all) {
              final label = TextPainter(
                text: TextSpan(text: other.label, style: textTheme.bodyLarge),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              )..layout();
              beside = beside && room >= label.width;
              label.dispose();
            }
            Widget withIcon(Widget child) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TwoLineIcon(
                  item.icon,
                  color: AppColors.textMuted,
                  titleStyle: textTheme.bodyLarge,
                  lineStyle: textTheme.bodySmall,
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                Expanded(child: child),
              ],
            );
            if (!beside) {
              return withIcon(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [words, toggle],
                ),
              );
            }
            return Row(
              children: [
                Expanded(child: withIcon(words)),
                const SizedBox(width: AppSpacing.sm),
                toggle,
              ],
            );
          },
        ),
      ),
    );
  }
}
