import '../../../core/network/api_client.dart';
import '../../listings/domain/listing.dart';
import '../domain/order.dart';

class OrderPage {
  const OrderPage({required this.orders, required this.hasMore});

  final List<Order> orders;
  final bool hasMore;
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

class OrderRepository {
  OrderRepository(this.api);

  final ApiClient api;

  Future<Order> place({
    required String listingId,
    required int quantity,
    required String requestId,
  }) async {
    final data = await api.post(
      '/api/orders',
      body: {
        'listingId': listingId,
        'quantity': quantity,
        'requestId': requestId,
      },
    );
    return Order.fromJson(data['order'] as Map<String, dynamic>);
  }

  Future<OrderPage> fetchOrders({
    OrderTab tab = OrderTab.all,
    int page = 1,
  }) async {
    final data = await api.get('/api/orders?tab=${tab.name}&page=$page');
    return OrderPage(
      orders: [
        for (final item in data['orders'] as List? ?? const [])
          Order.fromJson(item as Map<String, dynamic>),
      ],
      hasMore: data['hasMore'] as bool? ?? false,
    );
  }

  Future<Order> fetchOrder(String id) async {
    final data = await api.get('/api/orders/$id');
    return Order.fromJson(data['order'] as Map<String, dynamic>);
  }

  Future<CancelResult> cancelOrder(
    String id, {
    CancelReason? reason,
    bool wholeCheckout = false,
  }) async {
    final data = await api.post(
      '/api/orders/$id/cancel',
      body: {'reason': ?reason?.value, 'wholeCheckout': wholeCheckout},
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

  Future<List<Listing>> fetchOrderAgain() async {
    final data = await api.get('/api/orders/again');
    return [
      for (final item in data['listings'] as List? ?? const [])
        Listing.fromJson(item as Map<String, dynamic>),
    ];
  }
}
