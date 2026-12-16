import 'dart:async';

import 'package:flutter/material.dart';

// Messages that belong to the page they were shown on, such as "Added to cart",
// so none stays up after leaving its page. One goes as soon as another page
// opens, its page closes or the tab changes.
class PageMessages {
  PageMessages._();

  static ScaffoldMessengerState? _messenger;
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _shown;

  static void show(ScaffoldMessengerState messenger, SnackBar bar) {
    messenger.hideCurrentSnackBar();
    final shown = messenger.showSnackBar(bar);
    _messenger = messenger;
    _shown = shown;
    shown.closed.whenComplete(() {
      if (identical(_shown, shown)) {
        _shown = null;
        _messenger = null;
      }
    });
  }

  // Takes the message away at once, without its closing animation.
  static void close() {
    final messenger = _messenger;
    final shown = _shown;
    _messenger = null;
    _shown = null;
    if (messenger == null || shown == null || !messenger.mounted) return;
    messenger.removeCurrentSnackBar();
  }

  // After the frame, as pages are pushed while the navigator builds.
  static void closeSoon() {
    if (_shown == null) return;
    scheduleMicrotask(close);
  }
}

// Closes a page's message when a page opens or closes over it. Dialogs and
// sheets leave it alone.
class PageMessageCloser extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) PageMessages.closeSoon();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) PageMessages.closeSoon();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) PageMessages.closeSoon();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    PageMessages.closeSoon();
  }
}
