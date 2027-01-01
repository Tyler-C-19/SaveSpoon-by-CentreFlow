import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../network/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/large_text.dart';
import 'first_line_icon.dart';

// Slides down over the top of every page, under its header, while the server
// is starting up or slow to answer; the page underneath stays put. A swipe
// hides it until that wait is over, so it shows again on the next one.
class ServerWakeBanner extends StatefulWidget {
  const ServerWakeBanner({
    super.key,
    required this.serverWait,
    required this.child,
  });

  static const wakingMessage =
      'Waking up the server. This can take up to a minute.';
  static const slowMessage =
      'This is taking longer than usual. Please wait a moment.';
  static const bannerKey = ValueKey('server-wake-banner');

  final ValueListenable<ServerWait> serverWait;
  final Widget child;

  @override
  State<ServerWakeBanner> createState() => _ServerWakeBannerState();
}

class _ServerWakeBannerState extends State<ServerWakeBanner> {
  bool _dismissed = false;
  int _waits = 0;

  @override
  void initState() {
    super.initState();
    widget.serverWait.addListener(_waitChanged);
  }

  @override
  void didUpdateWidget(ServerWakeBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serverWait != widget.serverWait) {
      oldWidget.serverWait.removeListener(_waitChanged);
      widget.serverWait.addListener(_waitChanged);
    }
  }

  @override
  void dispose() {
    widget.serverWait.removeListener(_waitChanged);
    super.dispose();
  }

  void _waitChanged() {
    if (widget.serverWait.value == ServerWait.none && _dismissed) {
      setState(() {
        _dismissed = false;
        _waits++;
      });
    }
  }

  void _dismiss() => setState(() => _dismissed = true);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
          left: 0,
          right: 0,
          child: _dismissed
              ? const SizedBox(width: double.infinity)
              : Dismissible(
                  key: ValueKey(_waits),
                  onDismissed: (_) => _dismiss(),
                  child: _waitBanner(context),
                ),
        ),
      ],
    );
  }

  Widget _waitBanner(BuildContext context) =>
      ValueListenableBuilder<ServerWait>(
        valueListenable: widget.serverWait,
        builder: (context, wait, _) => Material(
          type: MaterialType.transparency,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            switchInCurve: Curves.easeInOutCubic,
            switchOutCurve: Curves.easeInOutCubic,
            transitionBuilder: (child, animation) => SlideTransition(
              position: Tween(
                begin: const Offset(0, -0.25),
                end: Offset.zero,
              ).animate(animation),
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: switch (wait) {
              ServerWait.none => const SizedBox(width: double.infinity),
              ServerWait.waking => _Banner(
                ServerWakeBanner.wakingMessage,
                onDismiss: _dismiss,
              ),
              ServerWait.slow => _Banner(
                ServerWakeBanner.slowMessage,
                onDismiss: _dismiss,
              ),
            },
          ),
        ),
      );
}

class _Banner extends StatelessWidget {
  const _Banner(this.message, {required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.w600);
    return Padding(
      key: ServerWakeBanner.bannerKey,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        0,
      ),
      child: Semantics(
        liveRegion: true,
        onDismiss: onDismiss,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.primaryPale,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.primarySoft),
            boxShadow: AppShadows.card,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + AppSpacing.xs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FirstLineIcon(
                  Icons.hourglass_top_rounded,
                  color: AppColors.primary,
                  style: style,
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                Expanded(child: Text(message, style: style)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
