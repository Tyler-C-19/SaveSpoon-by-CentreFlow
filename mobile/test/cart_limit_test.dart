import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/widgets/quantity_stepper.dart';
import 'package:savespoon/features/cart/data/cart_repository.dart';
import 'package:savespoon/features/cart/domain/cart.dart';
import 'package:savespoon/features/cart/presentation/providers/cart_provider.dart';
import 'package:savespoon/features/cart/presentation/widgets/cart_item_tile.dart';
import 'package:savespoon/features/cart/presentation/widgets/cart_tab_icon.dart';

import 'helpers.dart';

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

Map<String, dynamic> _item(String id, int quantity, {int stock = 9}) => {
  'listingId': id,
  'itemName': 'Item $id',
  'stallName': 'Warung Pak Din',
  'quantity': quantity,
  'unitPrice': 2,
  'lineTotal': 2.0 * quantity,
  'available': true,
  'reason': null,
  'notices': const <String>[],
  'stockLeft': stock,
  'pickupStart': _inHours(1),
  'pickupEnd': _inHours(3),
};

Cart _cart(List<Map<String, dynamic>> items, {int? maxItems}) => Cart.fromJson({
  'items': items,
  'total': 0,
  'warnings': const <String>[],
  'maxItems': ?maxItems,
});

void main() {
  test('the cart counts every item with its quantity', () {
    final cart = _cart([_item('a', 3), _item('b', 2)], maxItems: 10);

    expect(cart.quantityTotal, 5);
    expect(cart.maxItems, 10);
    expect(cart.maxQuantityOf(cart.items.first), 8);
  });

  test('a full or over-full cart lets a quantity go down, not up', () {
    final full = _cart([_item('a', 4), _item('b', 6)]);
    final over = _cart([_item('a', 7), _item('b', 6)]);

    expect(full.maxItems, Cart.defaultMaxItems);
    expect(full.maxQuantityOf(full.items.first), 4);
    expect(over.maxQuantityOf(over.items.first), 7);
  });

  testWidgets('the cart badge shows how many items, counting quantities', (
    tester,
  ) async {
    final api = ApiClient(
      client: MockClient(
        (_) async => jsonResponse({
          'cart': {
            'items': [_item('a', 3), _item('b', 2)],
            'total': 10,
            'warnings': const <String>[],
            'maxItems': 10,
          },
        }),
      ),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<CartProvider>(
        create: (_) => CartProvider(CartRepository(api)),
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: Center(child: CartTabIcon(icon: Icons.shopping_cart)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('5'), findsOneWidget);

    final icon = tester.getRect(find.byIcon(Icons.shopping_cart));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('5')).top,
      greaterThanOrEqualTo(icon.top - 8),
      reason: 'the count stays inside the bar at large text',
    );
  });

  testWidgets('the cart\'s + stops where the cart is full', (tester) async {
    final cart = _cart([_item('a', 3), _item('b', 5)]);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: CartItemTile(
              item: cart.items.first,
              maxQuantity: cart.maxQuantityOf(cart.items.first),
              onQuantityChanged: (_) {},
              onRemove: () {},
            ),
          ),
        ),
      ),
    );

    expect(tester.widget<QuantityStepper>(find.byType(QuantityStepper)).max, 5);
  });
}
