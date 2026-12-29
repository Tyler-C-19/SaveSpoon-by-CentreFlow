import '../../../core/network/api_client.dart';
import '../../listings/domain/listing.dart';
import '../../payments/domain/payment.dart';
import '../domain/order.dart';
import '../domain/order_bundle.dart';

// Orders just placed. A card order also has its payment, still to be paid in
// the app before it counts as placed.
class PlacedOrders {
  const PlacedOrders({required this.orders, this.payment});

  factory PlacedOrders.fromJson(dynamic data, List<Order> orders) {
    final payment = data['payment'];
    return PlacedOrders(
      orders: orders,
      payment: payment is Map<String, dynamic>
          ? PaymentStart.fromJson(payment)
          : null,
    );
  }

  final List<Order> orders;
  final PaymentStart? payment;
}

class OrderPage {
  const OrderPage({required this.bundles, required this.hasMore});

  final List<OrderBundle> bundles;
  final bool hasMore;

  List<Order> get orders => [for (final bundle in bundles) ...bundle.orders];
}

class CancelResult {
  const CancelResult({required this.cancelled, required this.skipped});

  final List<Order> cancelled;
  final List<Order> skipped;
}

class ArrivalResult {
  const ArrivalResult({required this.arriveAround, required this.savesLeft});

  final DateTime? arriveAround;
  final int savesLeft;
}

class RatingResult {
  const RatingResult({required this.rating, this.rateUntil});

  final int rating;
  final DateTime? rateUntil;
}

class OrderRepository {
  OrderRepository(this.api);

  final ApiClient api;

  Future<PlacedOrders> place({
    required String listingId,
    required int quantity,
    required String requestId,
    PaymentMethod paymentMethod = PaymentMethod.payAtPickup,
  }) async {
    final data = await api.post(
      '/api/orders',
      body: {
        'listingId': listingId,
        'quantity': quantity,
        'requestId': requestId,
        // Left out for Pay at Pickup, which the server assumes.
        if (paymentMethod == PaymentMethod.card) 'paymentMethod': 'card',
      },
    );
    return PlacedOrders.fromJson(data, [
      Order.fromJson(data['order'] as Map<String, dynamic>),
    ]);
  }

  Future<OrderPage> fetchOrders({
    OrderTab tab = OrderTab.all,
    int page = 1,
  }) async {
    final data = await api.get('/api/orders?tab=${tab.name}&page=$page');
    // A server without bundles sends each order on its own.
    final bundles = data['bundles'] as List?;
    return OrderPage(
      bundles: bundles != null
          ? [
              for (final item in bundles)
                OrderBundle.fromJson(item as Map<String, dynamic>),
            ]
          : [
              for (final item in data['orders'] as List? ?? const [])
                OrderBundle.single(
                  Order.fromJson(item as Map<String, dynamic>),
                ),
            ],
      hasMore: data['hasMore'] as bool? ?? false,
    );
  }

  // Every order from the stall in the same checkout as [id].
  Future<OrderBundle> fetchBundle(String id) async {
    final data = await api.get('/api/orders/$id/bundle');
    return OrderBundle.fromJson(data['bundle'] as Map<String, dynamic>);
  }

  Future<Order> fetchOrder(String id) async {
    final data = await api.get('/api/orders/$id');
    return Order.fromJson(data['order'] as Map<String, dynamic>);
  }

  Future<CancelResult> cancelOrder(
    String id, {
    CancelReason? reason,
    bool wholeCheckout = false,
    bool wholeBundle = false,
  }) async {
    final data = await api.post(
      '/api/orders/$id/cancel',
      body: {
        'reason': ?reason?.value,
        'wholeCheckout': wholeCheckout,
        if (wholeBundle) 'wholeBundle': true,
      },
    );
    List<Order> read(Object? items) => [
      for (final item in items as List? ?? const [])
        Order.fromJson(item as Map<String, dynamic>),
    ];
    return CancelResult(
      cancelled: read(data['cancelled']),
      skipped: read(data['skipped']),
    );
  }

  // Sets the time the customer expects to arrive, or clears it with null.
  Future<ArrivalResult> setArrival(String id, DateTime? time) async {
    final data = await api.put(
      '/api/orders/$id/arrival',
      body: {'arriveAround': time?.toUtc().toIso8601String()},
    );
    final order = data['order'] as Map<String, dynamic>? ?? const {};
    final saved = order['arriveAround'] as String?;
    return ArrivalResult(
      arriveAround: saved == null ? null : DateTime.parse(saved).toLocal(),
      savesLeft: data['arrivalSavesLeft'] as int? ?? 0,
    );
  }

  // Rates the stall for the visit [id] belongs to: 1 to 5 stars.
  Future<RatingResult> rateOrder(String id, int stars) async {
    final data = await api.put(
      '/api/orders/$id/rating',
      body: {'stars': stars},
    );
    final until = data['rateUntil'] as String?;
    return RatingResult(
      rating: data['rating'] as int? ?? stars,
      rateUntil: until == null ? null : DateTime.parse(until).toLocal(),
    );
  }

  Future<List<Listing>> fetchOrderAgain() async {
    final data = await api.get('/api/orders/again');
    return [
      for (final item in data['listings'] as List? ?? const [])
        Listing.fromJson(item as Map<String, dynamic>),
    ];
  }
}
