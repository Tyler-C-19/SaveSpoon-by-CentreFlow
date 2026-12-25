import 'package:flutter/material.dart';

import '../network/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/large_text.dart';

// "Couldn't cancel this order. You're offline..." : what failed and why, in
// one wording everywhere.
String failureText(String what, String reason) {
  final why = reason == ServerMessages.unreachable
      ? "You're offline or the server can't be reached."
      : reason;
  return '$what $why';
}

// The short form for the slim offline strip: what failed is always kept.
String failureShortText(BuildContext context, String what, String reason) {
  if (reason != ServerMessages.unreachable) return failureText(what, reason);
  return "$what You're offline.";
}

// One slim strip: an icon, the message and a round Try Again button, on one
// line. Offline failures use the short wording so the strip stays small; at
// large text the words wrap as far as they need, so the reason is never cut.
// [above]: the height of a bar along the bottom of the page (such as a
// checkout bar) that the strip floats above instead of covering.
// [stays]: shown until it is swiped away, retried or replaced.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showFailureSnackBar(
  BuildContext context, {
  required String what,
  required String reason,
  VoidCallback? onRetry,
  double above = 0,
  bool stays = false,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final offline = reason == ServerMessages.unreachable;
  messenger.hideCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      duration: stays ? const Duration(days: 1) : const Duration(seconds: 4),
      margin: above > 0
          ? EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              above + AppSpacing.sm,
            )
          : null,
      // The round button brings its own room at the end.
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        onRetry == null ? AppSpacing.md : AppSpacing.xs,
        AppSpacing.xs,
      ),
      content: Semantics(
        liveRegion: true,
        label: failureText(what, reason),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                offline ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
                color: Colors.white,
                size: LargeText.icon(context, 20),
              ),
            ),
            SizedBox(width: LargeText.gap(context, AppSpacing.sm + 2)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: ExcludeSemantics(
                  child: Text(failureShortText(context, what, reason)),
                ),
              ),
            ),
            if (onRetry != null)
              IconButton(
                key: const ValueKey('failure-retry'),
                tooltip: 'Try Again',
                color: AppColors.primarySoft,
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () {
                  messenger.hideCurrentSnackBar();
                  onRetry();
                },
              ),
          ],
        ),
      ),
    ),
  );
}
