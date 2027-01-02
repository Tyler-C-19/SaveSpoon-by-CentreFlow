import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../notification_links.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../onboarding/presentation/intro_controller.dart';
import '../providers/notifications_controller.dart';

// Opens a tapped notification once the tab shell is showing, so the login
// and splash screens can't send the user elsewhere afterwards. For a vendor
// who skipped the intro, also asks for the notification permission once per
// phone; customers are asked after their first order instead.
class NotificationLinkOpener extends StatefulWidget {
  const NotificationLinkOpener({
    super.key,
    required this.role,
    required this.child,
  });

  final String role;
  final Widget child;

  @override
  State<NotificationLinkOpener> createState() => _NotificationLinkOpenerState();
}

class _NotificationLinkOpenerState extends State<NotificationLinkOpener> {
  NotificationsController? _controller;
  IntroController? _intro;

  // The tabs are built under the intro; nothing opens or asks until it ends.
  bool get _introShowing {
    final intro = _intro;
    final account = context.read<AuthProvider?>()?.user?.id;
    return intro != null &&
        account != null &&
        intro.stage(account) != IntroStage.done;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final intro = context.read<IntroController?>();
    if (intro != _intro) {
      _intro?.removeListener(_openPending);
      _intro = intro?..addListener(_openPending);
    }
    final controller = context.read<NotificationsController?>();
    if (controller == _controller) return;
    _controller?.removeListener(_openPending);
    _controller = controller?..addListener(_openPending);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openPending();
      if (mounted && widget.role == 'vendor' && !_introShowing) {
        controller?.askOnce();
      }
    });
  }

  void _openPending() {
    final controller = _controller;
    if (!mounted || _introShowing || controller?.pendingLink == null) return;
    if (controller!.role != widget.role) return;
    final link = controller.takePendingLink()!;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openNotification(context, link, widget.role);
    });
  }

  @override
  void dispose() {
    _intro?.removeListener(_openPending);
    _controller?.removeListener(_openPending);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
