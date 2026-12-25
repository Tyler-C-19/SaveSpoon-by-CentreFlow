import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../network/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/large_text.dart';
import 'scroll_edge_fade.dart';

// A failed load with a Try Again button. Server-down messages get a plug icon.
// Inside a [StateArea] or [SliverStateArea] the button stays in view: when
// the words don't fit above it, they scroll with a fade instead.
class LoadError extends StatelessWidget {
  const LoadError({
    super.key,
    required this.message,
    required this.onRetry,
    this.title,
  });

  final String message;
  final VoidCallback onRetry;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final serverDown = ServerMessages.all.contains(message);
    return StateMessage(
      icon: serverDown ? Icons.power_off_outlined : Icons.error_outline,
      title: title,
      message: message,
      actionLabel: 'Try Again',
      onAction: onRetry,
    );
  }
}

// An empty or error state: an icon, an optional title, the words and an
// optional button, centred. Laid out like [LoadError], which uses it.
class StateMessage extends StatelessWidget {
  const StateMessage({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.actionLabel,
    this.onAction,
    this.actionKey,
  });

  final IconData icon;
  final String? title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    // At large text the block stays compact: the gaps shrink, so the message
    // and the button fit on screen.
    final large = LargeText.isLarge(context);
    final gap = large ? AppSpacing.sm : AppSpacing.md;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Grows with the text, from a smaller start at large text so the
        // words and the button keep the room.
        Icon(
          icon,
          size: large ? LargeText.icon(context, 32) : 56,
          color: theme.colorScheme.primary,
        ),
        SizedBox(height: gap),
        if (title != null) ...[
          Text(
            title!,
            textAlign: TextAlign.center,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        Text(
          message,
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
        ),
      ],
    );
    final label = actionLabel;
    final action = onAction;
    if (label == null || action == null) {
      return StateArea.isBounded(context) ? _scrolling(words) : words;
    }
    final button = FilledButton.tonal(
      key: actionKey,
      style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
      onPressed: action,
      child: Text(label, textAlign: TextAlign.center),
    );
    if (StateArea.isBounded(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: _scrolling(words)),
          SizedBox(height: gap),
          button,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        words,
        SizedBox(height: gap),
        button,
      ],
    );
  }

  // Words that scroll on their own when taller than the room, without
  // taking drags from the page while they fit.
  static Widget _scrolling(Widget words) => NotificationListener<Notification>(
    onNotification: (note) =>
        note is ScrollNotification || note is ScrollMetricsNotification,
    child: ScrollEdgeFade(
      fullAfter: 8,
      child: SingleChildScrollView(child: words),
    ),
  );
}

// The room an empty or error state has on a page: what is left on screen
// below the content before it, above the floating nav bar (or the phone's
// bottom edge on a page without one). The state is centred in that room;
// a [LoadError] or [StateMessage] in it keeps its button in view at any text
// size. Use [StateArea] where the room is already bounded (for example in an
// Expanded), and [SliverStateArea] as the last sliver of a scrolling page.
class StateArea extends StatelessWidget {
  const StateArea({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.md),
  });

  final Widget child;
  // Around the state, inside the room.
  final EdgeInsets padding;

  // The gap kept above the nav bar.
  static double bottomInset(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + AppSpacing.md;

  static bool isBounded(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_StateAreaScope>() != null;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding.add(EdgeInsets.only(bottom: bottomInset(context))),
      child: _StateAreaScope(child: Center(child: child)),
    );
  }
}

// [StateArea] as a sliver: as tall as the screen's room below what comes
// before it, but never under [minHeight], so the page scrolls instead.
class SliverStateArea extends StatelessWidget {
  const SliverStateArea({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    this.minHeight = 200,
  });

  final Widget child;
  final EdgeInsets padding;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final room =
            constraints.viewportMainAxisExtent -
            constraints.precedingScrollExtent;
        final height = math.max(
          room,
          minHeight + StateArea.bottomInset(context) + padding.vertical,
        );
        return SliverToBoxAdapter(
          child: SizedBox(
            height: height,
            child: StateArea(padding: padding, child: child),
          ),
        );
      },
    );
  }
}

class _StateAreaScope extends InheritedWidget {
  const _StateAreaScope({required super.child});

  @override
  bool updateShouldNotify(_StateAreaScope oldWidget) => false;
}
