import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/setting_off_note.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../profile/presentation/widgets/profile_heading.dart';
import '../../data/notification_repository.dart';
import '../../domain/app_notification.dart';
import '../providers/notifications_controller.dart';

class NotificationSwitch {
  const NotificationSwitch(this.key, this.label, this.caption, this.icon);

  final String key;
  final String label;
  final String caption;
  final IconData icon;
}

const _vendorSwitches = [
  NotificationSwitch(
    NotificationPrefs.orderAlerts,
    'Order alerts',
    'New orders and cancellations',
    Icons.receipt_long_outlined,
  ),
  NotificationSwitch(
    NotificationPrefs.stockAlerts,
    'Stock alerts',
    'When an item is running low or out of stock',
    Icons.inventory_2_outlined,
  ),
];

const _customerSwitches = [
  NotificationSwitch(
    NotificationPrefs.orderPlaced,
    'Order placed',
    'A receipt each time you place an order',
    Icons.receipt_long_outlined,
  ),
  NotificationSwitch(
    NotificationPrefs.pickupReminders,
    'Pickup reminders',
    '30 minutes before pickup opens and before it ends',
    Icons.alarm_outlined,
  ),
  NotificationSwitch(
    NotificationPrefs.itemChanges,
    'Changes to your orders',
    'When a stall changes food you ordered',
    Icons.edit_note_outlined,
  ),
  NotificationSwitch(
    NotificationPrefs.favourites,
    'Favourites',
    'When a favourite is back on sale or in stock',
    Icons.favorite_border,
  ),
];

List<NotificationSwitch> notificationSwitchesFor(String role) =>
    role == 'vendor' ? _vendorSwitches : _customerSwitches;

const _switchDuration = Duration(milliseconds: 300);

// The old content folds away as the new folds in, both fading, so the box's
// height glides, such as when notifications are turned on and the settings
// appear. Each state's child needs its own key.
class NotificationStateSwitcher extends StatelessWidget {
  const NotificationStateSwitcher({super.key, required this.child});

  final Widget child;

  // Row icons spill a little above their first line; the fold clips to its
  // box, so the box reaches this much higher.
  static const double _room = 4;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: const Offset(0, -_room),
    child: AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : _switchDuration,
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      layoutBuilder: (current, previous) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: _room),
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
      child: child,
    ),
  );
}

// The Notifications section on My Profile, laid out like Account Details. The
// pencil opens Notification Settings. While notifications are off on the
// phone, only the note to turn them on shows.
class NotificationSettingsSection extends StatefulWidget {
  const NotificationSettingsSection({
    super.key,
    required this.role,
    required this.onEdit,
    this.reloads = 0,
    this.title = 'Notifications',
    this.extra,
  });

  final String role;
  final String title;

  // Another phone setting shown under the notification rows, in the same
  // card (Location, for customers).
  final Widget? extra;

  // Opens a page from My Profile, which shows its closing message.
  final Future<void> Function(String location) onEdit;

  // Goes up when My Profile reloads (Try Again or pull to refresh), so the
  // settings load again with it.
  final int reloads;

  @override
  State<NotificationSettingsSection> createState() =>
      _NotificationSettingsSectionState();
}

class _NotificationSettingsSectionState
    extends State<NotificationSettingsSection> {
  // The last settings loaded for each account (per repository), so the
  // section shows them at once when it scrolls back into view and refreshes
  // quietly.
  static final Expando<Map<String, NotificationPrefs>> _loaded = Expando();

  late final Map<String, NotificationPrefs> _cache =
      _loaded[context.read<NotificationRepository>()] ??= {};
  late final String _account =
      '${widget.role}:${context.read<AuthProvider?>()?.user?.id ?? ''}';
  late NotificationPrefs? _prefs = _cache[_account];
  bool _failed = false;
  bool _askedAgain = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NotificationSettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reloads != oldWidget.reloads) _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await context.read<NotificationRepository>().fetchPrefs();
      _cache[_account] = prefs;
      if (mounted) {
        setState(() {
          _prefs = prefs;
          _failed = false;
        });
      }
    } on ApiException {
      // Settings already shown stay; only a first load says it failed.
      if (mounted && _prefs == null) setState(() => _failed = true);
    }
  }

  Future<void> _edit() async {
    await widget.onEdit(AppRoutes.profileNotificationsFor(widget.role));
    if (mounted) await _load();
  }

  Future<void> _turnOn(NotificationsController controller) async {
    if (_askedAgain) return controller.openSettings();
    final on = await controller.turnOn();
    if (mounted && !on) setState(() => _askedAgain = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = context.watch<NotificationsController?>();
    final prefs = _prefs;
    final off = controller != null && !controller.permitted;

    return Container(
      key: const ValueKey('notification-settings'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: SectionTitle(widget.title)),
              IconButton(
                key: const ValueKey('notification-settings-edit'),
                tooltip: 'Edit notification settings',
                icon: const Icon(Icons.edit_outlined),
                onPressed: prefs == null ? null : _edit,
              ),
            ],
          ),
          NotificationStateSwitcher(child: _body(off, controller, prefs)),
          ?widget.extra,
        ],
      ),
    );
  }

  Widget _body(
    bool off,
    NotificationsController? controller,
    NotificationPrefs? prefs,
  ) {
    final theme = Theme.of(context);
    return KeyedSubtree(
      key: ValueKey(
        off
            ? 'off'
            : _failed
            ? 'failed'
            : prefs == null
            ? 'loading'
            : 'on',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (off)
            Padding(
              padding: const EdgeInsets.only(
                right: AppSpacing.sm,
                bottom: AppSpacing.sm,
              ),
              child: NotificationsOffNote(
                askedAgain: _askedAgain,
                onTurnOn: () => _turnOn(controller!),
              ),
            )
          // My Profile's own error box has the Try Again for this.
          else if (_failed)
            Padding(
              padding: const EdgeInsets.only(
                right: AppSpacing.sm,
                bottom: AppSpacing.sm,
              ),
              child: Text(
                "Couldn't load your notification settings.",
                key: const ValueKey('notification-settings-failed'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            )
          else if (prefs == null)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.sm),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            for (final item in notificationSwitchesFor(widget.role))
              _ValueRow(item: item, on: prefs.isOn(item.key)),
        ],
      ),
    );
  }
}

// The same row as Account Details: icon, small label, value.
class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.item, required this.on});

  final NotificationSwitch item;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    return Padding(
      padding: const EdgeInsets.only(
        right: AppSpacing.sm,
        bottom: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TwoLineIcon(
            item.icon,
            color: AppColors.textMuted,
            titleStyle: labelStyle,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.label, style: labelStyle),
                Text(
                  on ? 'On' : 'Off',
                  key: ValueKey('notification-value-${item.key}'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Shown when notifications are turned off for SaveSpoon in Android. Once
// Android stops asking, the button opens the phone's Settings instead.
class NotificationsOffNote extends StatelessWidget {
  const NotificationsOffNote({
    super.key,
    required this.askedAgain,
    required this.onTurnOn,
  });

  final bool askedAgain;
  final VoidCallback onTurnOn;

  @override
  Widget build(BuildContext context) {
    return SettingOffNote(
      key: const ValueKey('notifications-off'),
      icon: Icons.notifications_off_outlined,
      label: 'Notifications',
      caption: askedAgain
          ? "Still off. Turn them on in your phone's Settings."
          : 'No alerts on this phone. You can still see them in the app.',
      actionKey: const ValueKey('notifications-turn-on'),
      actionLabel: askedAgain ? 'Open Settings' : 'Turn On',
      onAction: onTurnOn,
    );
  }
}
