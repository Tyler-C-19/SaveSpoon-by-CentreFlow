import 'package:flutter/material.dart';

import '../../orders/domain/order.dart';
import '../../orders/domain/order_bundle.dart';

// The same lead time the server uses to add reminders to the inbox.
const Duration reminderLead = Duration(minutes: 30);

// How long after collecting the rating is asked for.
const Duration ratingDelay = Duration(hours: 1);
// The same window the server gives for rating.
const Duration ratingWindow = Duration(days: 3);
// A rating reminder due at night waits for the morning.
const int _nightFrom = 22;
const int _nightUntil = 7;
const int _morning = 10;

class PickupReminder {
  const PickupReminder({
    required this.id,
    required this.orderId,
    required this.at,
    required this.title,
    required this.body,
  });

  final int id;
  final String orderId;
  final DateTime at;
  final String title;
  final String body;
}

// A stable number for each reminder, since the phone identifies reminders by
// number.
int reminderIdFor(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

String _time(DateTime value) => const DefaultMaterialLocalizations()
    .formatTimeOfDay(TimeOfDay.fromDateTime(value.toLocal()));

// "5:00–6:00 PM", or "11:30 AM–12:30 PM" when the halves of the day differ.
String pickupWindowLabel(DateTime start, DateTime end) {
  final from = _time(start).split(' ');
  final to = _time(end);
  return from.length == 2 && from[1] == to.split(' ').last
      ? '${from[0]}–$to'
      : '${_time(start)}–$to';
}

String _place(Order order) {
  final address = order.pickupAddress;
  return address == null || address.isEmpty
      ? order.stallName
      : '${order.stallName}, $address';
}

String opensBody(Order order) =>
    '${order.quantity} x ${order.itemName} at ${_place(order)}. '
    '${pickupWindowLabel(order.pickupStart, order.pickupEnd)}.';

String endsBody(Order order) =>
    "Don't forget to collect ${order.quantity} x ${order.itemName} at "
    '${order.stallName} before ${_time(order.pickupEnd)}.';

// Each open order is reminded 30 minutes before pickup opens and 30 minutes
// before it ends, when that time is still ahead and the order was placed
// before it. The closing one only when pickup lasts longer than 30 minutes.
List<PickupReminder> planReminders(Iterable<Order> orders, DateTime now) {
  final reminders = <PickupReminder>[];
  for (final order in orders) {
    if (!order.isOpen || !order.pickupEnd.isAfter(now)) continue;
    final created = order.createdAt;
    bool due(DateTime at) =>
        at.isAfter(now) && (created == null || !created.isAfter(at));

    final opens = order.pickupStart.subtract(reminderLead);
    if (due(opens)) {
      reminders.add(
        PickupReminder(
          id: reminderIdFor(order.id),
          orderId: order.id,
          at: opens,
          title: 'Pickup opens in 30 minutes',
          body: opensBody(order),
        ),
      );
    }
    final ends = order.pickupEnd.subtract(reminderLead);
    if (ends.isAfter(order.pickupStart) && due(ends)) {
      reminders.add(
        PickupReminder(
          id: reminderIdFor('${order.id}:end'),
          orderId: order.id,
          at: ends,
          title: 'Pickup ends in 30 minutes',
          body: endsBody(order),
        ),
      );
    }
  }
  return reminders;
}

DateTime ratingReminderTime(DateTime collected) {
  final at = collected.toLocal().add(ratingDelay);
  if (at.hour >= _nightFrom) {
    return DateTime(at.year, at.month, at.day + 1, _morning);
  }
  if (at.hour < _nightUntil) {
    return DateTime(at.year, at.month, at.day, _morning);
  }
  return at;
}

// One reminder for each collected visit not rated yet, and only one for a
// stall when several are due.
List<PickupReminder> planRatingReminders(
  Iterable<OrderBundle> bundles,
  DateTime now,
) {
  final byStall = <String, PickupReminder>{};
  for (final bundle in bundles) {
    final order = bundle.rateOrder;
    if (order == null || bundle.rating != null) continue;
    DateTime? firstUntil;
    for (final item in bundle.orders) {
      final until = item.rateUntil;
      if (item.status != 'completed' || until == null) continue;
      if (firstUntil == null || until.isBefore(firstUntil)) firstUntil = until;
    }
    if (firstUntil == null) continue;
    final at = ratingReminderTime(firstUntil.subtract(ratingWindow));
    final planned = byStall[bundle.stallName];
    if (!at.isAfter(now) || (planned != null && !at.isBefore(planned.at))) {
      continue;
    }
    byStall[bundle.stallName] = PickupReminder(
      id: reminderIdFor('${order.id}:rate'),
      orderId: order.id,
      at: at,
      title: 'How was ${bundle.stallName}?',
      body: 'Tap to rate your order.',
    );
  }
  return byStall.values.toList();
}
