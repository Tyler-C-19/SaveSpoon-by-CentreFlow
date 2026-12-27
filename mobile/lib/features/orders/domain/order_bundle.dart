import 'order.dart';

// A checkout's orders from one stall, which share one pickup QR, or a single
// order placed on its own.
class OrderBundle {
  const OrderBundle({
    required this.key,
    required this.stallName,
    required this.totalPrice,
    required this.orders,
    this.checkoutId,
  });

  factory OrderBundle.fromJson(Map<String, dynamic> json) => OrderBundle(
    key: json['key'] as String,
    stallName: json['stallName'] as String,
    totalPrice: (json['totalPrice'] as num).toDouble(),
    checkoutId: json['checkoutId'] as String?,
    orders: [
      for (final item in json['orders'] as List? ?? const [])
        Order.fromJson(item as Map<String, dynamic>),
    ],
  );

  factory OrderBundle.single(Order order) => OrderBundle(
    key: 'order:${order.id}',
    stallName: order.stallName,
    totalPrice: order.totalPrice,
    checkoutId: order.checkoutId,
    orders: [order],
  );

  final String key;
  final String stallName;
  final double totalPrice;
  final String? checkoutId;
  final List<Order> orders;

  bool get isBundle => orders.length > 1;

  Order get first => orders.first;

  // The first item still to collect, so a cancelled item never leads.
  Order get lead =>
      orders.firstWhere((order) => order.isOpen, orElse: () => first);

  bool get allCancelled => orders.every((order) => order.status == 'cancelled');

  int get cancelledCount =>
      orders.where((order) => order.status == 'cancelled').length;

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

  bool get sharesPickup => orders.every(
    (order) =>
        order.pickupStart == first.pickupStart &&
        order.pickupEnd == first.pickupEnd,
  );

  // The bundle's next step: an item still to collect wins, then an ended
  // pickup, then collected; cancelled only when nothing else is left.
  OrderStage stageAt(DateTime now) {
    final stages = {for (final order in orders) order.stageAt(now)};
    for (final stage in const [
      OrderStage.pending,
      OrderStage.confirmed,
      OrderStage.pickupEnded,
      OrderStage.completed,
    ]) {
      if (stages.contains(stage)) return stage;
    }
    return stages.length == 1 ? stages.first : OrderStage.cancelled;
  }

  // One rating covers the stall visit: every collected item carries it.
  int? get rating {
    for (final order in orders) {
      if (order.rating != null) return order.rating;
    }
    return null;
  }

  // The latest of the collected items' rating deadlines.
  DateTime? get rateUntil {
    DateTime? latest;
    for (final order in orders) {
      final until = order.rateUntil;
      if (until != null && (latest == null || until.isAfter(latest))) {
        latest = until;
      }
    }
    return latest;
  }

  // The collected item the rating is sent for.
  Order? get rateOrder {
    for (final order in orders) {
      if (order.status == 'completed') return order;
    }
    return null;
  }

  // The order whose pickup QR stands for the bundle while it is open.
  Order? qrOrderAt(DateTime now) {
    for (final order in orders) {
      if (order.showsPickupQrAt(now)) return order;
    }
    return null;
  }

  List<Order> cancellableAt(DateTime now) => [
    for (final order in orders)
      if (order.canCancelAt(now)) order,
  ];

  // The order whose payment line stands for the bundle, as on the stall's
  // card: "Paid" while any card item is paid, then "Refund Pending", then
  // "Refunded".
  Order get paymentOrder {
    for (final status in const ['paid', 'refund_pending', 'refunded']) {
      for (final order in orders) {
        if (order.paymentMethod == 'card' && order.paymentStatus == status) {
          return order;
        }
      }
    }
    return lead;
  }
}
