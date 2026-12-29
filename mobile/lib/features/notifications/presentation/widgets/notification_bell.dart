import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../providers/notifications_controller.dart';

// The header bell, with the number of unread notifications. It wiggles when a
// new one comes in.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, required this.role});

  final String role;

  // The room the bell takes, whatever its count.
  static double widthFor(BuildContext context) =>
      LargeText.icon(context, 24) + 16 + _edgeInset;

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell>
    with SingleTickerProviderStateMixin, AutoRefresh {
  late final AnimationController _wiggle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  // In turns, swinging less each time.
  late final Animation<double> _swing = TweenSequence<double>([
    for (final (from, to) in const [
      (0.0, 0.05),
      (0.05, -0.05),
      (-0.05, 0.035),
      (0.035, -0.02),
      (-0.02, 0.0),
    ])
      TweenSequenceItem(
        tween: Tween(begin: from, end: to),
        weight: 1,
      ),
  ]).animate(_wiggle);
  int? _count;

  // Types switched off send no push, so the count is also checked on a timer.
  @override
  Future<void> autoRefresh() async =>
      context.read<NotificationsController?>()?.refreshUnread();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = context.watch<NotificationsController?>()?.unreadCount ?? 0;
    final last = _count;
    _count = count;
    if (last != null &&
        count > last &&
        !MediaQuery.disableAnimationsOf(context)) {
      _wiggle.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _wiggle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NotificationsController?>();
    if (controller == null) return const SizedBox.shrink();
    final count = controller.unreadCount;
    final label = count > 99 ? '99+' : '$count';
    final size = LargeText.icon(context, 24);
    // The bell sits a little in from the screen edge so its count, in the
    // usual badge spot, fits even at "99+" without running off the screen.
    return Padding(
      padding: const EdgeInsets.only(right: _edgeInset),
      child: IconButton(
        key: const ValueKey('notification-bell'),
        tooltip: count == 0 ? 'Notifications' : 'Notifications, $count unread',
        iconSize: size,
        onPressed: () async {
          await context.push<void>(AppRoutes.notificationsFor(widget.role));
          await controller.refreshUnread();
        },
        // The count overlaps the bell's top right corner, like Flutter's Badge,
        // and grows to the right.
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            RotationTransition(
              key: const ValueKey('bell-wiggle'),
              turns: _swing,
              alignment: Alignment.topCenter,
              child: const Icon(Icons.notifications_outlined),
            ),
            if (count > 0)
              Positioned(top: -4, left: size - 10, child: _CountPill(label)),
          ],
        ),
      ),
    );
  }
}

// How far the bell sits in from the screen edge (see build).
const double _edgeInset = 14;

// The unread count, in the style of Flutter's Badge.
class _CountPill extends StatelessWidget {
  const _CountPill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const ValueKey('notification-count'),
      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.error,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        maxLines: 1,
        // Fixed size, so large phone text can't push it off the screen.
        textScaler: TextScaler.noScaling,
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onError,
          fontSize: 11,
          height: 1.2,
        ),
      ),
    );
  }
}
