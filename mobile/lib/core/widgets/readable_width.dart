import 'dart:math' as math;

import 'package:flutter/material.dart';

// On wide screens (foldables, tablets) the app keeps a phone-like column in
// the middle instead of stretching every row edge to edge. While a dialog or
// sheet dims the column, the margins beside it dim with it.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({super.key, required this.child});

  static const double maxWidth = 600;

  // The dimming of the dialog or sheet on top, if any; kept by
  // [ScrimObserver].
  static final ValueNotifier<Color?> scrim = ValueNotifier(null);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = math.min(media.size.width, maxWidth);
    final side = (media.size.width - width) / 2;
    final column = MediaQuery(
      data: media.copyWith(size: Size(width, media.size.height)),
      child: child,
    );
    if (side <= 0) return column;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: column,
          ),
          for (final left in [true, false])
            Positioned(
              top: 0,
              bottom: 0,
              width: side,
              left: left ? 0 : null,
              right: left ? null : 0,
              child: IgnorePointer(
                child: ValueListenableBuilder<Color?>(
                  valueListenable: scrim,
                  builder: (context, color, _) => AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    color: color ?? Colors.transparent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Keeps [ReadableWidth.scrim] in step with the dialogs and sheets that dim
// the screen. A new app starts with nothing dimmed.
class ScrimObserver extends NavigatorObserver {
  ScrimObserver() {
    ReadableWidth.scrim.value = null;
  }

  final List<ModalRoute<dynamic>> _dimming = [];

  void _sync() {
    _dimming.removeWhere((route) => !route.isActive);
    ReadableWidth.scrim.value = _dimming.isEmpty
        ? null
        : _dimming.last.barrierColor;
  }

  bool _dims(Route<dynamic>? route) =>
      route is PopupRoute && route.barrierColor != null;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!_dims(route)) return;
    _dimming.add(route as ModalRoute<dynamic>);
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_dimming.remove(route)) _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_dimming.remove(route)) _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _dimming.remove(oldRoute);
    if (_dims(newRoute)) _dimming.add(newRoute! as ModalRoute<dynamic>);
    _sync();
  }
}
