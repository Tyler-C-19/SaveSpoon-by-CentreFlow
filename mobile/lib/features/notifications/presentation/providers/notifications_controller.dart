import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../core/network/api_client.dart';
import '../../../orders/data/order_repository.dart';
import '../../../orders/domain/order.dart';
import '../../data/notification_repository.dart';
import '../../data/push_platform.dart';
import '../../domain/app_notification.dart';
import '../../domain/pickup_reminders.dart';

const _ordersChanged = 'orders_changed';
// A silent push: an admin suspended this account, so the app checks its
// session now instead of on the next request.
const _accountSuspended = 'account_suspended';
// Pushes after which a vendor's listings look different: removed, restored,
// or hidden while the account's suspension waits.
const _listingPushes = {
  'listing_removed',
  'listing_restored',
  'account_notice',
};
// A silent push: something on a stall's orders changed that needs no alert,
// such as a customer's arrival time.
const _stallOrdersChanged = 'stall_orders_changed';
// A silent push to every customer: a listing was removed or came back.
const _listingsChanged = 'listings_changed';
// Pushes that change what a stall's Orders tab shows.
const _stallOrderPushes = {'new_order', 'order_cancelled'};
// The account type each notification type is sent to. A phone shared by a
// stall and a customer must not open one's notification for the other.
const _sentTo = {
  'new_order': 'vendor',
  'order_cancelled': 'vendor',
  'stock_low': 'vendor',
  'verification': 'vendor',
  'listing_removed': 'vendor',
  'listing_restored': 'vendor',
  'order_placed': 'customer',
  'order_confirmed': 'customer',
  'vendor_cancelled': 'customer',
  'item_changed': 'customer',
  'pickup_reminder': 'customer',
  'pickup_verified': 'customer',
  'favourite_back': 'customer',
};
// Logging out shouldn't wait long on a slow server.
const _removeTimeout = Duration(seconds: 5);
const _reminderPages = 3;

class NotificationsController extends ChangeNotifier
    with WidgetsBindingObserver {
  NotificationsController({
    required this.platform,
    required this.repository,
    required this.orders,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final PushPlatform platform;
  final NotificationRepository repository;
  final OrderRepository orders;
  final DateTime Function() _clock;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  final _verificationChanges = StreamController<void>.broadcast();
  // Checks the signed-in session with the server; set by the app.
  Future<void> Function()? onAccountCheck;
  // Tells open listing screens to reload; set by the app.
  VoidCallback? onListingsChanged;
  Future<bool>? _starting;
  String? _role;
  String? _token;
  bool _registered = false;
  int _unreadCount = 0;
  int _ordersVersion = 0;
  bool _permitted = true;
  NotificationLink? _pending;
  String? _pendingFor;
  // The notification that started the app is opened once, at the first
  // sign-in, never again on a later one.
  bool _launchRead = false;
  bool _disposed = false;

  int get unreadCount => _unreadCount;

  // Goes up each time a push says the stall's orders (or, for a customer,
  // their own orders) changed, so an open Orders tab or Order Details can
  // reload.
  int get ordersVersion => _ordersVersion;

  // False when notifications are turned off for SaveSpoon on this phone.
  bool get permitted => _permitted;

  String? get role => _role;

  // An admin verified, rejected or unverified this vendor while the app was
  // open, so My Profile can show the new status.
  Stream<void> get verificationChanges => _verificationChanges.stream;

  // A tapped notification waiting for the tab shell to open it.
  NotificationLink? get pendingLink => _pending;

  NotificationLink? takePendingLink() {
    final link = _pending;
    _pending = null;
    return _pendingFor == null || _pendingFor == _role ? link : null;
  }

  Future<void> signedIn(String role) async {
    _role = role;
    final hasFirebase = await (_starting ??= _start());
    if (_role != role) return;
    _permitted = await platform.isPermitted();
    _notify();
    if (hasFirebase) await _registerToken();
    unawaited(refreshUnread());
    if (role == 'customer') unawaited(syncReminders());
    if (_launchRead) return;
    _launchRead = true;
    final launch = await platform.launchMessage();
    if (launch != null && _role == role) _queueOpen(launch);
  }

  // Runs before the session is cleared, while the server still knows who
  // this is.
  Future<void> beforeSignOut() async {
    final token = _token;
    _role = null;
    _token = null;
    _unreadCount = 0;
    _pending = null;
    _notify();
    await platform.clearReminders();
    if (token == null) return;
    try {
      await repository.removeDevice(token).timeout(_removeTimeout);
    } on Object catch (e) {
      debugPrint('Device not removed: $e');
    }
  }

  Future<bool> _start() async {
    WidgetsBinding.instance.addObserver(this);
    final hasFirebase = await platform.start();
    _subscriptions
      ..add(platform.received.listen(_onReceived))
      ..add(platform.opened.listen(_queueOpen))
      ..add(platform.tokenRefreshes.listen((token) => _registerToken(token)));
    return hasFirebase;
  }

  Future<void> _registerToken([String? fresh]) async {
    if (_role == null) return;
    _registered = false;
    final token = fresh ?? await platform.token();
    if (token == null) return;
    try {
      await repository.registerDevice(token);
      _token = token;
      _registered = true;
    } on ApiException catch (e) {
      debugPrint('Device not registered: ${e.message}');
    }
  }

  Future<void> refreshUnread() async {
    if (_role == null) return;
    try {
      _unreadCount = await repository.fetchUnreadCount();
      _notify();
    } on ApiException {
      return;
    }
  }

  void setUnreadCount(int count) {
    _unreadCount = count;
    _notify();
  }

  // Reschedules the phone's reminders: pickup times from the open orders, and
  // rating from the ones just collected.
  Future<void> syncReminders() async {
    if (_role != 'customer') return;
    try {
      final prefs = await repository.fetchPrefs();
      if (!prefs.isOn(NotificationPrefs.pickupReminders)) {
        await platform.clearReminders();
        return;
      }
      final upcoming = <Order>[];
      for (var page = 1; page <= _reminderPages; page++) {
        final result = await orders.fetchOrders(
          tab: OrderTab.upcoming,
          page: page,
        );
        upcoming.addAll(result.orders);
        if (!result.hasMore) break;
      }
      final past = await orders.fetchOrders(tab: OrderTab.history);
      if (_role != 'customer') return;
      final now = _clock();
      await platform.replaceReminders([
        ...planReminders(upcoming, now),
        ...planRatingReminders(past.bundles, now),
      ]);
    } on ApiException catch (e) {
      debugPrint('Reminders not updated: ${e.message}');
    }
  }

  // Asks for Android's notification permission once per phone.
  Future<void> askOnce() async {
    if (await platform.wasAsked()) return;
    await platform.markAsked();
    _permitted = await platform.requestPermission();
    _notify();
  }

  // Asked from the intro: counts as the one ask, so it isn't asked again.
  Future<bool> askFromIntro() async {
    await platform.markAsked();
    return turnOn();
  }

  // The intro's Not Now also counts as the ask.
  Future<void> skipAsk() => platform.markAsked();

  Future<bool> turnOn() async {
    _permitted = await platform.requestPermission();
    _notify();
    return _permitted;
  }

  // After Android stops asking, notifications can only be turned on in the
  // phone's Settings. The app checks again when it comes back.
  Future<void> openSettings() => platform.openSettings();

  Future<void> _onReceived(PushMessage message) async {
    if (message.type == _accountSuspended) {
      await onAccountCheck?.call();
      return;
    }
    if (message.type == _ordersChanged) {
      // An open Order Details page reloads too (its pickup QR goes
      // away as soon as the order is cancelled).
      _ordersVersion++;
      _notify();
      await syncReminders();
      return;
    }
    if (message.type == _listingsChanged) {
      onListingsChanged?.call();
      return;
    }
    if (message.type == _stallOrdersChanged) {
      if (_role == 'vendor') {
        _ordersVersion++;
        _notify();
      }
      return;
    }
    if (_role == 'vendor' && _stallOrderPushes.contains(message.type)) {
      _ordersVersion++;
      _notify();
    }
    await platform.show(message);
    if (_listingPushes.contains(message.type)) onListingsChanged?.call();
    if (message.type == NotificationType.verification.value &&
        !_verificationChanges.isClosed) {
      _verificationChanges.add(null);
    }
    await refreshUnread();
  }

  // A tapped notification opens only for a signed-in account of the type it
  // was sent to; one tapped while signed out, or meant for the other kind
  // of account, is dropped.
  void _queueOpen(PushMessage message) {
    final sentTo = _sentTo[message.data['type']];
    if (_role == null || (sentTo != null && sentTo != _role)) return;
    final id = message.data['notificationId'];
    if (id is String && id.isNotEmpty) {
      unawaited(
        repository.markRead(id).then((_) => refreshUnread(), onError: (_) {}),
      );
    }
    final link = NotificationLink.fromData(message.data);
    if (link.type == NotificationType.other && link.orderId == null) return;
    _pending = link;
    _pendingFor = sentTo;
    _notify();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _role == null) return;
    unawaited(_onResume());
  }

  Future<void> _onResume() async {
    if (!_registered) unawaited(_registerToken());
    _permitted = await platform.isPermitted();
    _notify();
    await refreshUnread();
    await syncReminders();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_starting != null) WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _verificationChanges.close();
    super.dispose();
  }
}
