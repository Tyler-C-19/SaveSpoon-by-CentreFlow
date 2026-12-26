import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../network/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/large_text.dart';
import 'first_line_icon.dart';

// Slides down over the top of every page, under its header, while the server
// is starting up or slow to answer; the page underneath stays put.
class ServerWakeBanner extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<ServerWait>(
            valueListenable: serverWait,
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
                  ServerWait.waking => const _Banner(wakingMessage),
                  ServerWait.slow => const _Banner(slowMessage),
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.message);

  final String message;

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
