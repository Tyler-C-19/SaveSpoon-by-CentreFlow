// How payments and refunds show on order screens, and the vendor's
// card switch in Business Profile.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/auth/data/auth_repository.dart';
import 'package:savespoon/features/auth/presentation/providers/auth_provider.dart';
import 'package:savespoon/features/listings/domain/listing.dart';
import 'package:savespoon/features/listings/presentation/widgets/listing_card.dart';
import 'package:savespoon/features/listings/presentation/widgets/search_result_row.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_cancelled_page.dart';
import 'package:savespoon/features/orders/presentation/widgets/cancel_order_dialog.dart';
import 'package:savespoon/features/orders/presentation/widgets/order_card.dart';
import 'package:savespoon/features/payments/domain/payment.dart';
import 'package:savespoon/features/seller_profile/data/location_service.dart';
import 'package:savespoon/features/seller_profile/data/vendor_repository.dart';
import 'package:savespoon/features/seller_profile/domain/geo_point.dart';
import 'package:savespoon/features/seller_profile/domain/vendor_profile.dart';
import 'package:savespoon/features/seller_profile/presentation/pages/vendor_setup_page.dart';
import 'package:savespoon/features/vendor_orders/domain/order_group.dart';
import 'package:savespoon/features/vendor_orders/domain/vendor_order.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_cancel_dialog.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/today_summary.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_order_card.dart';

import 'helpers.dart';
import 'vendor_order_repository_test.dart' show groupJson, vendorOrderJson;
import 'vendor_setup_test.dart' show vendorJson;

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

Map<String, dynamic> _paid(
  String id, {
  String status = 'pending',
  String paymentStatus = 'paid',
}) => vendorOrderJson(
  id: id,
  item: 'Nasi Lemak Ayam Goreng Berempah Special With Extra Sambal',
  quantity: 12,
  total: 1234.5,
  status: status,
  extra: {'paymentMethod': 'card', 'paymentStatus': paymentStatus},
);

Map<String, dynamic> _customerOrder({
  String status = 'pending',
  String? paymentMethod = 'card',
  String? paymentStatus = 'paid',
}) => {
  '_id': 'o1',
  'itemName': 'Nasi Lemak',
  'stallName': 'Warung Pak Din',
  'quantity': 2,
  'totalPrice': 9,
  'pickupStart': _inHours(1),
  'pickupEnd': _inHours(3),
  'status': status,
  'paymentMethod': ?paymentMethod,
  'paymentStatus': ?paymentStatus,
};

class _NoLocation implements LocationService {
  @override
  Future<GeoPoint?> currentLocation() async => null;

  @override
  Future<String?> addressAt(GeoPoint point) async => null;
}

Widget _noMap(
  BuildContext context,
  GeoPoint target,
  GeoPoint? pin,
  ValueChanged<GeoPoint> onTap,
) => const SizedBox.shrink();

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 411,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 2400),
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _failed(String? failure) => {
  ..._customerOrder(status: 'cancelled', paymentStatus: 'payment_failed'),
  'cancelledBy': 'system',
  'cancelReason': 'payment_not_completed',
  'cancelledAt': _inHours(0),
  'createdAt': _inHours(0),
  'paymentFailure': ?failure,
};

void main() {
  group('customer My Orders', () {
    Widget card(Map<String, dynamic> json) => SingleChildScrollView(
      child: OrderCard(
        order: Order.fromJson(json),
        now: DateTime.now(),
        onInfo: () {},
      ),
    );

    testWidgets('each card has a small payment line, like the vendor cards', (
      tester,
    ) async {
      for (final (json, line) in [
        (_customerOrder(), 'Paid · Card Payment'),
        (
          _customerOrder(paymentMethod: 'pay_at_pickup', paymentStatus: null),
          'Pay at Pickup',
        ),
        (
          _customerOrder(paymentMethod: null, paymentStatus: null),
          'Pay at Pickup',
        ),
        (
          _customerOrder(status: 'cancelled', paymentStatus: 'refunded'),
          'Refunded · Card Payment',
        ),
      ]) {
        await _pump(tester, card(json));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('order-payment')),
            matching: find.text(line),
            matchRoot: true,
          ),
          findsOneWidget,
          reason: line,
        );
      }
    });

    testWidgets('a failed payment is its own state with what happened, not '
        'cancelled', (tester) async {
      for (final (failure, text) in [
        ('declined', 'Card Declined'),
        ('closed', 'Incomplete Payment'),
        ('timed_out', 'Payment Timed Out'),
        (null, 'Incomplete Payment'),
      ]) {
        await _pump(tester, card(_failed(failure)));
        expect(find.text('Payment Failed'), findsOneWidget);
        expect(find.text('Cancelled'), findsNothing);
        expect(find.text(text), findsOneWidget, reason: '$failure');
        // No payment line; the red line says it all.
        expect(find.byKey(const ValueKey('order-payment')), findsNothing);
      }
    });

    testWidgets('Order Details says Payment Failed and why, not Order '
        'Cancelled', (tester) async {
      tester.view.physicalSize = const Size(411, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = ApiClient(
        client: MockClient(
          (request) async => jsonResponse({'order': _failed('declined')}),
        ),
      );
      await tester.pumpWidget(
        Provider<OrderRepository>.value(
          value: OrderRepository(api),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const OrderDetailsPage(orderId: 'o1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Payment Failed'), findsWidgets);
      expect(find.text('Order Cancelled'), findsNothing);
      expect(find.text('You cancelled this order'), findsNothing);
      expect(
        find.byKey(const ValueKey('order-payment-failure')),
        findsOneWidget,
      );
      expect(find.text('Card Declined'), findsOneWidget);
      expect(find.text(paymentFailedNote), findsOneWidget);
    });

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('the payment and failure lines fit at $width x $scale', (
          tester,
        ) async {
          await _pump(
            tester,
            Column(
              children: [
                card(
                  _customerOrder(
                    status: 'cancelled',
                    paymentStatus: 'refunded',
                  ),
                ),
                card(_failed('closed')),
              ],
            ),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('Card Payment shown to customers', () {
    Map<String, dynamic> listing({bool? acceptsCard}) => {
      '_id': 'l1',
      'title': 'Nasi Lemak',
      'category': 'Rice',
      'isHalal': true,
      'originalPrice': 8,
      'discountedPrice': 4.5,
      'quantityAvailable': 3,
      'soldCount': 0,
      'pickupStart': _inHours(1),
      'pickupEnd': _inHours(3),
      'status': 'active',
      'stallName': 'Warung Pak Din',
      'allergens': const <String>[],
      'otherAllergens': const <String>[],
      'acceptsCard': ?acceptsCard,
    };

    testWidgets('Home food cards show a card icon only for stalls that take '
        'Card Payment', (tester) async {
      for (final (accepts, count) in [(true, 1), (false, 0), (null, 0)]) {
        await _pump(
          tester,
          SizedBox(
            width: 200,
            height: ListingCard.browseHeight,
            child: ListingCard(
              listing: Listing.fromJson(listing(acceptsCard: accepts)),
              showBadges: true,
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey('card-accepted-icon')),
          findsNWidgets(count),
          reason: '$accepts',
        );
      }
    });

    testWidgets('search results show a card icon only for stalls that take '
        'Card Payment', (tester) async {
      for (final (accepts, count) in [(true, 1), (false, 0), (null, 0)]) {
        await _pump(
          tester,
          SearchResultRow(
            listing: Listing.fromJson(listing(acceptsCard: accepts)),
          ),
        );
        expect(
          find.byKey(const ValueKey('card-accepted-icon')),
          findsNWidgets(count),
          reason: '$accepts',
        );
      }
    });

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('the search result icon fits at $width x $scale', (
          tester,
        ) async {
          await _pump(
            tester,
            SearchResultRow(
              listing: Listing.fromJson(listing(acceptsCard: true)),
            ),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('card-accepted-icon')),
            findsOneWidget,
          );
        });

        testWidgets('the card icon fits at $width x $scale', (tester) async {
          await _pump(
            tester,
            SizedBox(
              width: (width - 48) / 2,
              height: ListingCard.browseHeight * scale,
              child: ListingCard(
                listing: Listing.fromJson(listing(acceptsCard: true)),
                showBadges: true,
              ),
            ),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('card-accepted-icon')),
            findsOneWidget,
          );
        });
      }
    }
  });

  group('vendor order card', () {
    test('a cancelled card item says its refund, so a bundle shows '
        'which item was refunded', () {
      VendorOrder cancelled(String? method, String status) =>
          VendorOrder.fromJson(
            vendorOrderJson(
              id: 'o1',
              status: 'cancelled',
              extra: {
                'cancelledBy': 'vendor',
                'cancelReason': 'sold_out',
                'paymentMethod': ?method,
                'paymentStatus': status,
              },
            ),
          );
      expect(
        cancelledItemLabel(cancelled('card', 'refunded')),
        endsWith(' · Refunded'),
      );
      expect(
        cancelledItemLabel(cancelled('card', 'refund_pending')),
        endsWith(' · Refund Pending'),
      );
      expect(
        cancelledItemLabel(cancelled(null, 'due_at_pickup')),
        cancelledLabel(cancelled(null, 'due_at_pickup')),
      );
    });

    String paymentOn(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey('order-payment'))).data!;

    testWidgets('shows Paid, Pay at Pickup, Refund Pending or Refunded', (
      tester,
    ) async {
      final cases = {
        'Paid · Card Payment': groupJson([_paid('o1')]),
        'Pay at Pickup': groupJson([vendorOrderJson(id: 'o2')]),
        'Refund Pending · Card Payment': groupJson([
          _paid('o3', status: 'cancelled', paymentStatus: 'refund_pending'),
        ]),
        'Refunded · Card Payment': groupJson([
          _paid('o4', status: 'cancelled', paymentStatus: 'refunded'),
        ]),
      };
      for (final entry in cases.entries) {
        await _pump(
          tester,
          VendorOrderCard(
            group: OrderGroup.fromJson(entry.value),
            now: DateTime.now(),
            onOpen: () {},
          ),
        );
        expect(paymentOn(tester), entry.key);
      }
    });

    testWidgets(
      'a checkout with one item refunded and one to collect is Paid',
      (tester) async {
        final group = OrderGroup.fromJson(
          groupJson([
            _paid('g1'),
            _paid('g2', status: 'cancelled', paymentStatus: 'refunded'),
          ], key: 'checkout-1'),
        );
        expect(group.paymentLabelText, 'Paid');
        expect(group.paymentMethodText, 'Paid · Card Payment');
        expect(group.paidByCard, isTrue);
      },
    );

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('the payment line fits at $width x $scale', (tester) async {
          await _pump(
            tester,
            SingleChildScrollView(
              child: VendorOrderCard(
                group: OrderGroup.fromJson(
                  groupJson([
                    _paid(
                      'o1',
                      status: 'cancelled',
                      paymentStatus: 'refund_pending',
                    ),
                  ], name: 'Muhammadiyahsyafiqah'),
                ),
                now: DateTime.now(),
                onOpen: () {},
              ),
            ),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('order-payment')), findsOneWidget);
        });
      }
    }
  });

  group('cancelling', () {
    testWidgets('the vendor dialog says card payments are refunded, only when '
        'some were', (tester) async {
      Future<void> open(List<VendorOrder> orders) async {
        await _pump(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showVendorCancelDialog(
                context,
                orders: orders,
                customerName: 'Aisyah',
              ),
              child: const Text('open'),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      await open([VendorOrder.fromJson(_paid('o1'))]);
      expect(find.text(cardRefundNote), findsOneWidget);

      await open([VendorOrder.fromJson(vendorOrderJson(id: 'o2'))]);
      expect(find.text(cardRefundNote), findsNothing);
    });

    testWidgets("Cancel All today says so when today's orders include card", (
      tester,
    ) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCancelAllTodayDialog(
              context,
              count: 3,
              items: const [PrepareItem('Nasi Lemak', 3)],
              paidByCard: true,
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(cardRefundNote), findsOneWidget);
    });

    test("today's summary reads whether any order was paid by card", () {
      expect(TodaySummary.fromJson(const {'toCollect': 1}).paidByCard, isFalse);
      expect(
        TodaySummary.fromJson(const {'toCollect': 1, 'paidByCard': true})
            .paidByCard,
        isTrue,
      );
    });

    testWidgets('the customer dialog says how much goes back to the card', (
      tester,
    ) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCancelOrderDialog(
              context,
              Order.fromJson(_customerOrder()),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        find.text('RM 9.00 will be refunded to your card.'),
        findsOneWidget,
      );
    });

    testWidgets('Order Cancelled says refunded for card, nothing taken for '
        'Pay at Pickup', (tester) async {
      Future<String> noteFor(Map<String, dynamic> json) async {
        await _pump(
          tester,
          OrderCancelledPage(cancelled: [Order.fromJson(json)], onDone: (_) {}),
        );
        return tester
            .widget<Text>(find.byKey(const ValueKey('order-cancelled-payment')))
            .data!;
      }

      expect(
        await noteFor(
          _customerOrder(status: 'cancelled', paymentStatus: 'refund_pending'),
        ),
        'RM 9.00 will be refunded to your card.',
      );
      expect(
        await noteFor(
          _customerOrder(
            status: 'cancelled',
            paymentMethod: null,
            paymentStatus: null,
          ),
        ),
        'No payment was taken, as you chose Pay at Pickup.',
      );
    });
  });

  group('Business Profile', () {
    testWidgets('Pay at Pickup is always on; turning Card on saves it', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final sent = <Map<String, dynamic>>[];
      final storage = FakeTokenStorage(token: 'saved');
      final api = ApiClient(
        client: MockClient((http.Request request) async {
          if (request.method == 'PUT') {
            sent.add(jsonDecode(request.body) as Map<String, dynamic>);
            return jsonResponse({'vendor': {}, 'listingsUpdated': 0});
          }
          return jsonResponse({'user': vendorJson});
        }),
        tokenReader: storage.readToken,
      );
      final auth = AuthProvider()
        ..attach(AuthRepository(api: api, storage: storage), FakeGoogleAuth());
      await auth.restoreSession();
      const profile = VendorProfile(
        businessName: 'Warung Pak Din',
        phone: '012-3456781',
        address: 'Cafeteria A, UTM Skudai',
        description: '',
        pin: GeoPoint(1.559, 103.6385),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            Provider<VendorRepository>.value(value: VendorRepository(api)),
          ],
          child: MaterialApp(
            home: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<String>(
                builder: (_) => VendorSetupPage(
                  mapBuilder: _noMap,
                  locationService: _NoLocation(),
                  initial: profile,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pickup = tester.widget<Switch>(
        find.byKey(const ValueKey('vendor-pay-at-pickup')),
      );
      expect(pickup.value, isTrue);
      expect(pickup.onChanged, isNull, reason: 'Pay at Pickup is mandatory');
      final card = find.byKey(const ValueKey('vendor-accepts-card'));
      expect(tester.widget<Switch>(card).value, isFalse);

      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(card).value, isTrue);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(sent.single['acceptsCard'], isTrue);
    });

    test('the profile reads acceptsCard, off when missing', () {
      Map<String, dynamic> json(Object? accepts) => {
        'stallName': 'Warung Pak Din',
        'location': {
          'coordinates': [103.6385, 1.559],
        },
        'acceptsCard': ?accepts,
      };
      expect(VendorProfile.fromJson(json(true)).acceptsCard, isTrue);
      expect(VendorProfile.fromJson(json(null)).acceptsCard, isFalse);
    });
  });

  testWidgets('an (i) beside "To collect" says card payments are left out', (
    tester,
  ) async {
    await _pump(
      tester,
      TodaySummaryCard(
        summary: const TodaySummary(
          toCollect: 2,
          value: 4.5,
          pending: 0,
          paidByCard: true,
        ),
        onConfirmAll: () {},
        onCancelAll: () {},
        animate: false,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('to-collect-info')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(toCollectInfo), findsOneWidget);
    // A small bubble near the (i), not a strip across the screen.
    final bubble = tester.getRect(find.text(toCollectInfo));
    final icon = tester.getRect(find.byKey(const ValueKey('to-collect-info')));
    expect(bubble.width, lessThanOrEqualTo(toCollectInfoWidth));
    expect((bubble.center.dx - icon.center.dx).abs(), lessThan(120));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  group('who cancelled', () {
    VendorOrder cancelledBy(String who, [String? reason]) =>
        VendorOrder.fromJson(
          vendorOrderJson(
            id: 'o-$who-$reason',
            status: 'cancelled',
            extra: {'cancelledBy': who, 'cancelReason': ?reason},
          ),
        );

    test('a customer cancel says Cancelled by customer, with or without a '
        'reason', () {
      expect(cancelledLabel(cancelledBy('customer')), 'Cancelled by customer');
      expect(
        cancelledLabel(cancelledBy('customer', 'changed_mind')),
        'Cancelled by customer: Changed their mind',
      );
      expect(
        cancelledLabel(cancelledBy('vendor', 'sold_out')),
        'Cancelled by you: Sold out',
      );
    });

    test('a bundle cancelled for different reasons says who, when it is '
        'one side', () {
      OrderGroup group(List<VendorOrder> orders) => OrderGroup(
        key: 'c1',
        customerName: 'Aina',
        totalPrice: 9,
        orders: orders,
      );
      expect(
        cancelledGroupLabel(
          group([
            cancelledBy('customer', 'changed_mind'),
            cancelledBy('customer'),
          ]),
        ),
        'Cancelled by customer',
      );
      expect(
        cancelledGroupLabel(
          group([
            cancelledBy('customer', 'changed_mind'),
            cancelledBy('vendor', 'sold_out'),
          ]),
        ),
        'Cancelled',
      );
    });
  });
}
