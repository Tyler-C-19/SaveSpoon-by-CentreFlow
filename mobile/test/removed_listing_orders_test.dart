import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/vendor_orders/domain/vendor_order.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_order_card.dart';

Map<String, dynamic> _order(Map<String, dynamic> fields) => {
  '_id': 'o1',
  'ref': 'A1B2',
  'itemName': 'Nasi Lemak',
  'stallName': 'Warung Pak Din',
  'quantity': 2,
  'totalPrice': 8,
  'pickupStart': '2026-12-14T09:00:00.000Z',
  'pickupEnd': '2026-12-14T11:00:00.000Z',
  'status': 'cancelled',
  ...fields,
};

void main() {
  const removed = {
    'cancelledBy': 'admin',
    'cancelReason': 'listing_removed',
    'cancelNote': 'Food safety concern',
  };

  test('an order SaveSpoon cancelled with its listing says so', () {
    final order = Order.fromJson(_order(removed));
    expect(order.cancelledBySaveSpoon, isTrue);
    expect(order.cancelledByStall, isFalse);
    expect(order.paymentFailed, isFalse);
    expect(order.cancelNote, 'Food safety concern');
  });

  test('the stall sees SaveSpoon cancelled it, with the reason', () {
    final order = VendorOrder.fromJson(_order(removed));
    expect(cancelledByLabel(order), 'Cancelled by SaveSpoon');
    expect(
      cancelledLabel(order),
      'Cancelled by SaveSpoon: Food safety concern',
    );

    final own = VendorOrder.fromJson(
      _order({'cancelledBy': 'vendor', 'cancelReason': 'sold_out'}),
    );
    expect(cancelledLabel(own), 'Cancelled by you: Sold out');
  });
}
