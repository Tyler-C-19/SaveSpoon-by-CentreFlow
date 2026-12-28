import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_router.dart';
import '../domain/app_notification.dart';

// Where a notification leads for this role, or null when it leads nowhere.
String? notificationLocation(NotificationLink link, String role) {
  switch (link.type) {
    // Stalls open the order; a customer's cancel by the stall opens theirs.
    case NotificationType.newOrder:
    case NotificationType.orderCancelled:
      final orderId = link.orderId;
      if (orderId == null) return null;
      if (role == 'vendor') return AppRoutes.vendorOrderFor(orderId);
      return role == 'customer' ? AppRoutes.orderDetailsFor(orderId) : null;
    case NotificationType.itemChanged:
    case NotificationType.pickupReminder:
      final orderId = link.orderId;
      return role == 'customer' && orderId != null
          ? AppRoutes.orderDetailsFor(orderId)
          : null;
    case NotificationType.stockLow:
    case NotificationType.listingRemoved:
    case NotificationType.listingRestored:
      final listingId = link.listingId;
      return role == 'vendor' && listingId != null
          ? AppRoutes.vendorListingFor(listingId)
          : null;
    case NotificationType.favouriteBack:
      final listingId = link.listingId;
      return role == 'customer' && listingId != null
          ? AppRoutes.foodDetailsFor(listingId)
          : null;
    case NotificationType.verification:
      return role == 'vendor' ? AppRoutes.vendorProfile : null;
    // A tapped push opens the inbox, where the notice opens its details.
    case NotificationType.accountNotice:
    case NotificationType.reportUpdate:
      return AppRoutes.notificationsFor(role);
    // Newer order updates, such as a stall confirming, open the order.
    case NotificationType.other:
      final orderId = link.orderId;
      return role == 'customer' && orderId != null
          ? AppRoutes.orderDetailsFor(orderId)
          : null;
  }
}

// Pages open on top, and a message they close with (such as "sold out") is
// shown.
Future<void> openNotification(
  BuildContext context,
  NotificationLink link,
  String role,
) async {
  final location = notificationLocation(link, role);
  if (location == null) return;
  // My Profile is a tab, so it is switched to rather than opened on top.
  if (location == AppRoutes.vendorProfile) {
    context.go(location);
    return;
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await context.push<Object?>(location);
  if (result is String && result.isNotEmpty) {
    messenger?.showSnackBar(SnackBar(content: Text(result)));
  }
}
