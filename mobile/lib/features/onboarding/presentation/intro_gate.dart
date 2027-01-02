import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../../notifications/presentation/providers/notifications_controller.dart';
import '../../sales/domain/sales_summary.dart' show firstNameOf;
import 'intro_controller.dart';
import 'intro_page.dart';
import 'nav_tour.dart';
import 'welcome_burst.dart';

// In front of the tab shell: the intro the first time an account signs in
// on this phone, then the navigation tour over the real screens and a
// welcome. The shell is built (hidden) under the intro, so Home has loaded
// by the time the tour starts. Without an IntroController (as in most
// tests) it shows the shell alone.
class IntroGate extends StatefulWidget {
  const IntroGate({super.key, required this.role, required this.child});

  final String role;
  final Widget child;

  @override
  State<IntroGate> createState() => _IntroGateState();
}

// Tabs are gone to; other pages open on top.
const Set<String> _tabRoutes = {
  AppRoutes.vendorHome,
  AppRoutes.vendorListings,
  AppRoutes.vendorOrders,
};

class _IntroGateState extends State<IntroGate> {
  OverlayEntry? _tour;
  bool _profileOpen = false;

  bool get _vendor => widget.role == 'vendor';

  String get _profileRoute =>
      _vendor ? AppRoutes.vendorProfile : AppRoutes.customerProfile;

  void _open(String route) {
    if (_tabRoutes.contains(route)) {
      context.go(route);
    } else {
      context.push(route);
    }
  }

  // My Profile opens on top for its step and closes for the others.
  void _showStep(TourStep step) {
    if (step.target == TourTarget.page) {
      if (!_profileOpen) {
        _profileOpen = true;
        context.push(_profileRoute);
      }
      return;
    }
    if (_profileOpen) {
      _profileOpen = false;
      context.pop();
    }
    if (step.route case final route?) context.go(route);
  }

  // The first tour ends on Home, under the welcome. One replayed from My
  // Profile ends back there, also when skipped on another step.
  void _endTour(IntroController controller, String account) {
    final onProfile = _profileOpen;
    _profileOpen = false;
    controller.finishTour();
    final replayed = controller.stage(account) == IntroStage.done;
    if (replayed && onProfile) return;
    context.go(AppRoutes.homeFor(widget.role));
    if (replayed) context.push(_profileRoute);
  }

  void _endWelcome(IntroController controller) {
    final route = controller.takeOpenAfter();
    controller.finishWelcome();
    // A vendor who skipped the notifications page is asked now.
    if (_vendor) context.read<NotificationsController?>()?.askOnce();
    if (route != null) _open(route);
  }

  // The tour goes above every page, so it can point at My Profile too.
  void _syncTour(IntroController controller, String account, bool showing) {
    if (showing == (_tour != null)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (showing && _tour == null) {
        final entry = OverlayEntry(
          builder: (_) => NavTour(
            steps: _vendor ? vendorTour : customerTour,
            tabCount: _vendor ? 3 : 4,
            onStep: _showStep,
            onDone: () => _endTour(controller, account),
          ),
        );
        _tour = entry;
        Overlay.of(context, rootOverlay: true).insert(entry);
      } else if (!showing && _tour != null) {
        _tour!.remove();
        _tour = null;
      }
    });
  }

  @override
  void dispose() {
    _tour?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<IntroController?>();
    final account = context.watch<AuthProvider?>()?.user?.id;
    if (controller == null || account == null) return widget.child;
    final stage = controller.stage(account);
    if (stage == IntroStage.checking) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => controller.check(account),
      );
    }
    _syncTour(controller, account, stage == IntroStage.tour);
    final covered = stage == IntroStage.checking || stage == IntroStage.intro;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300);
    return Stack(
      children: [
        Offstage(
          offstage: covered,
          child: TickerMode(enabled: !covered, child: widget.child),
        ),
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: duration,
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: switch (stage) {
              IntroStage.checking => const ColoredBox(
                key: ValueKey('intro-checking'),
                color: AppColors.page,
              ),
              IntroStage.intro => IntroPage(
                key: const ValueKey('intro'),
                role: widget.role,
                onDone: ([openAfter]) {
                  controller.finishIntro(openAfter: openAfter);
                  // The tour starts on Home, also when replayed from Profile.
                  context.go(AppRoutes.homeFor(widget.role));
                },
              ),
              IntroStage.welcome => WelcomeBurst(
                key: const ValueKey('welcome'),
                name: firstNameOf(
                  context.read<AuthProvider?>()?.user?.name ?? '',
                ),
                onDone: () => _endWelcome(controller),
              ),
              IntroStage.tour || IntroStage.done => const SizedBox.shrink(
                key: ValueKey('intro-none'),
              ),
            },
          ),
        ),
      ],
    );
  }
}
