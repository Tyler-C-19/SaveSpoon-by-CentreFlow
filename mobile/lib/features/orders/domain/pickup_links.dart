import 'package:flutter/widgets.dart';

import 'pickup_link.dart';

// Pickup QR links the phone hands to the app, such as from its own camera.
// Each waits here until a page can open it, so a link never replaces the
// page that is open or skips signing in.
class PickupLinks extends ChangeNotifier with WidgetsBindingObserver {
  String? _pending;

  String? get pending => _pending;

  // Before the router starts, so links reach this first.
  void start() {
    final binding = WidgetsBinding.instance..addObserver(this);
    _pending = _codeIn(binding.platformDispatcher.defaultRouteName);
  }

  String? take() {
    final code = _pending;
    _pending = null;
    return code;
  }

  static bool _isLink(String route) => Uri.tryParse(route)?.hasScheme ?? false;

  static String? _codeIn(String route) =>
      _isLink(route) ? pickupCodeFromScan(route) : null;

  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    final route = routeInformation.uri.toString();
    if (!_isLink(route)) return false;
    final code = _codeIn(route);
    if (code != null) {
      _pending = code;
      notifyListeners();
    }
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
