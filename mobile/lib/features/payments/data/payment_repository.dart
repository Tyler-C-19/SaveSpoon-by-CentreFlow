import '../../../core/network/api_client.dart';
import '../../orders/domain/order.dart';
import '../domain/payment.dart';

// What the server says about a card payment, with its orders.
class PaymentOutcome {
  const PaymentOutcome({required this.status, required this.orders});

  // `paid`, `awaiting_payment` or `payment_failed`.
  final String status;
  final List<Order> orders;

  bool get paid => status == 'paid';
  bool get waiting => status == 'awaiting_payment';
}

class PaymentRepository {
  PaymentRepository(this.api);

  final ApiClient api;

  PaymentOutcome _outcome(dynamic data) => PaymentOutcome(
    status: data['status'] as String? ?? 'awaiting_payment',
    orders: [
      for (final item in data['orders'] as List? ?? const [])
        Order.fromJson(item as Map<String, dynamic>),
    ],
  );

  // Asks the server, which also checks with Stripe.
  Future<PaymentOutcome> status(String intentId) async =>
      _outcome(await api.get('/api/payments/$intentId'));

  // The customer closed the payment sheet: the orders are cancelled and their
  // stock comes back, unless Stripe says it was paid after all. The empty body
  // matters: with none the client sends `null`, which the server's JSON parser
  // refuses, and closed payments would keep their stock for 15 minutes.
  // Saved cards, only the signed-in customer's own.
  Future<List<SavedCard>> cards() async {
    final data = await api.get('/api/payments/cards');
    return [
      for (final item in data['cards'] as List? ?? const [])
        SavedCard.fromJson(item as Map<String, dynamic>),
    ];
  }

  Future<CardSetup> startCardSetup() async {
    final data = await api.post('/api/payments/cards/setup', body: const {});
    return CardSetup.fromJson(data['setup'] as Map<String, dynamic>);
  }

  Future<void> removeCard(String cardId) =>
      api.delete('/api/payments/cards/$cardId');

  // [declined]: the sheet saw the card refused, so My Orders says "Card
  // declined".
  Future<PaymentOutcome> cancel(
    String intentId, {
    bool declined = false,
  }) async => _outcome(
    await api.post(
      '/api/payments/$intentId/cancel',
      body: {'declined': declined},
    ),
  );
}
