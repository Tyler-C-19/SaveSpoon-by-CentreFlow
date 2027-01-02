import '../../orders/domain/order.dart';
import 'vendor_order.dart';

// The orders one customer placed together at this stall, or a single order.
class OrderGroup {
  const OrderGroup({
    required this.key,
    required this.customerName,
    required this.totalPrice,
    required this.orders,
  });

  factory OrderGroup.fromJson(Map<String, dynamic> json) => OrderGroup(
    key: json['key'] as String,
    customerName: json['customerName'] as String? ?? 'Customer',
    totalPrice: (json['totalPrice'] as num).toDouble(),
    orders: [
      for (final item in json['orders'] as List? ?? const [])
        VendorOrder.fromJson(item as Map<String, dynamic>),
    ],
  );

  final String key;
  final String customerName;
  final double totalPrice;
  final List<VendorOrder> orders;

  bool get isGroup => orders.length > 1;

  VendorOrder get first => orders.first;

  int get itemCount => orders.fold(0, (sum, order) => sum + order.quantity);

  DateTime get firstPickup => orders
      .map((order) => order.pickupStart)
      .reduce((a, b) => a.isBefore(b) ? a : b);

  DateTime? get placedAt {
    DateTime? latest;
    for (final order in orders) {
      final placed = order.createdAt;
      if (placed != null && (latest == null || placed.isAfter(latest))) {
        latest = placed;
      }
    }
    return latest;
  }

  // One payment method per checkout: "Pay at Pickup", or for card
  // "Paid" while any item is still to collect, then "Refund Pending" or
  // "Refunded" once every item was cancelled.
  String get paymentLabelText {
    if (!orders.any((order) => order.paymentMethod == 'card')) {
      return first.paymentLabelText;
    }
    final statuses = {for (final order in orders) order.paymentStatus};
    if (statuses.contains('paid')) return 'Paid';
    if (statuses.contains('refund_pending')) return 'Refund Pending';
    return 'Refunded';
  }

  bool get paidByCard => orders.any((order) => order.paidByCard);

  // "Pay at Pickup" or "Paid · Card Payment", for the card's
  // payment line and the Payment Method row.
  String get paymentMethodText => first.paymentMethod == 'card'
      ? '$paymentLabelText · Card Payment'
      : paymentLabelText;

  // The shorter "Paid · Card" for the Order Details' Payment Method half,
  // which is only half the width.
  String get paymentMethodShortText => first.paymentMethod == 'card'
      ? '$paymentLabelText · Card'
      : paymentLabelText;

  // Times show to the minute, so seconds apart still read as one window.
  bool get sharesPickup => orders.every(
    (order) =>
        _close(order.pickupStart, first.pickupStart) &&
        _close(order.pickupEnd, first.pickupEnd),
  );

  static bool _close(DateTime a, DateTime b) =>
      a.difference(b).abs() < const Duration(minutes: 1);

  List<VendorOrder> confirmableAt(DateTime now) => [
    for (final order in orders)
      if (order.canConfirmAt(now)) order,
  ];

  List<VendorOrder> cancellableAt(DateTime now) => [
    for (final order in orders)
      if (order.canCancelAt(now)) order,
  ];

  List<VendorOrder> get collectable => [
    for (final order in orders)
      if (order.canCollect) order,
  ];

  // The chip for the whole group: one stage when every order shares it,
  // otherwise the stage of the order still needing the most attention.
  OrderStage stageAt(DateTime now) {
    final stages = [for (final order in orders) order.stageAt(now)];
    for (final stage in const [
      OrderStage.pending,
      OrderStage.confirmed,
      OrderStage.completed,
      OrderStage.pickupEnded,
    ]) {
      if (stages.contains(stage)) return stage;
    }
    return OrderStage.cancelled;
  }

  // The earliest arrival time given for an order still to collect. A
  // cancelled or collected order's time no longer applies.
  DateTime? get arriveAround {
    DateTime? earliest;
    for (final order in orders) {
      if (!order.isOpen) continue;
      final time = order.arriveAround;
      if (time != null && (earliest == null || time.isBefore(earliest))) {
        earliest = time;
      }
    }
    return earliest;
  }
}

// One item in today's "To prepare" line.
class PrepareItem {
  const PrepareItem(this.itemName, this.quantity, {this.times = const []});

  final String itemName;
  final int quantity;
  // How many are wanted when, soonest first.
  final List<PrepareTime> times;
}

// [quantity] of an item wanted at [at]: a customer's arrival time when
// [arrival], otherwise the time its pickup window opens.
class PrepareTime {
  const PrepareTime(this.quantity, this.at, {this.arrival = false});

  final int quantity;
  final DateTime at;
  final bool arrival;
}

class TodaySummary {
  const TodaySummary({
    required this.toCollect,
    required this.value,
    required this.pending,
    this.toPrepare = const [],
    this.paidByCard = false,
  });

  factory TodaySummary.fromJson(Map<String, dynamic> json) => TodaySummary(
    toCollect: json['toCollect'] as int? ?? 0,
    value: (json['value'] as num? ?? 0).toDouble(),
    pending: json['pending'] as int? ?? 0,
    toPrepare: [
      for (final item in json['toPrepare'] as List? ?? const [])
        if (item is Map<String, dynamic>)
          PrepareItem(
            item['itemName'] as String? ?? '',
            item['quantity'] as int? ?? 0,
            times: [
              for (final time in item['times'] as List? ?? const [])
                if (time is Map<String, dynamic> &&
                    DateTime.tryParse(time['at'] as String? ?? '') != null)
                  PrepareTime(
                    time['quantity'] as int? ?? 0,
                    DateTime.parse(time['at'] as String).toLocal(),
                    arrival: time['arrival'] == true,
                  ),
            ],
          ),
    ],
    paidByCard: json['paidByCard'] == true,
  );

  final int toCollect;
  final double value;
  final int pending;
  // Today's open orders added up per item, most first.
  final List<PrepareItem> toPrepare;
  // Some of today's orders were paid by card. `value` ("To collect")
  // is Pay at Pickup money only.
  final bool paidByCard;

  bool get hasOrders => toCollect > 0 || pending > 0;
}
