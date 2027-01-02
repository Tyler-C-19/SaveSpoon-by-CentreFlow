import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/domain/order_bundle.dart';
import 'package:savespoon/features/orders/presentation/pages/bundle_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_confirmation_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_route_page.dart';
import 'package:savespoon/features/orders/presentation/pages/orders_page.dart';
import 'package:savespoon/features/orders/presentation/widgets/bundle_card.dart';
import 'package:savespoon/features/orders/presentation/widgets/cancel_order_dialog.dart';
import 'package:savespoon/features/orders/presentation/widgets/order_text.dart';
import 'package:savespoon/features/orders/presentation/widgets/pickup_qr.dart';
import 'package:savespoon/features/orders/presentation/widgets/stall_rating_box.dart';
import 'package:savespoon/features/reports/data/report_repository.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;

const String _longName =
    'Nasi Lemak Ayam Berempah Special with Extra Sambal Extra';

const List<(double, double)> _sizes = [
  (320, 1.0),
  (360, 1.5),
  (360, 2.0),
  (411, 2.0),
];

Map<String, dynamic> _order(
  String id, {
  String item = 'Nasi Lemak',
  String status = 'pending',
  Duration startIn = const Duration(hours: -1),
  Map<String, dynamic> extra = const {},
}) {
  final start = DateTime.now().add(startIn);
  return {
    ...orderJson(id: id, status: status),
    'itemName': item,
    'listingId': 'l-$id',
    'pickupStart': start.toUtc().toIso8601String(),
    'pickupEnd': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    if (status == 'pending') 'pickupCode': 'K7Q2M9',
    ...extra,
  };
}

Map<String, dynamic> _bundle(List<Map<String, dynamic>> orders) => {
  'key': 'v1:c1',
  'stallName': 'Warung Pak Din',
  'checkoutId': 'c1',
  'totalPrice': orders.fold<num>(0, (sum, o) => sum + (o['totalPrice'] as num)),
  'orders': [
    for (final order in orders) {...order, 'checkoutId': 'c1'},
  ],
};

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required double width,
  double height = 1600,
  required double scale,
  required Future<http.Response> Function(http.Request request) answer,
  Duration timeout = const Duration(seconds: 75),
  double bottomPadding = 0,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(client: MockClient(answer), timeout: timeout);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<OrderRepository>(create: (_) => OrderRepository(api)),
        Provider<ReportRepository>(create: (_) => ReportRepository(api)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            padding: EdgeInsets.only(bottom: bottomPadding),
          ),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _plain(WidgetTester tester, Key key) {
  final text = tester.widget<Text>(find.byKey(key));
  return text.data ?? text.textSpan!.toPlainText();
}

Widget _opener(Future<void> Function(BuildContext context) open) => Scaffold(
  body: Builder(
    builder: (context) =>
        TextButton(onPressed: () => open(context), child: const Text('open')),
  ),
);

void main() {
  group('order opened from a link', () {
    testWidgets('a server that never answers ends in Try Again, not a '
        'spinner', (tester) async {
      var answer = false;
      await _pump(
        tester,
        const OrderRoutePage(orderId: 'o1'),
        width: 360,
        scale: 2,
        timeout: const Duration(seconds: 2),
        answer: (request) async {
          if (!answer) return Completer<http.Response>().future;
          return jsonResponse({
            'bundle': _bundle([_order('o1'), _order('o2', item: 'Teh Tarik')]),
          });
        },
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.text("Couldn't load this order"), findsOneWidget);
      expect(find.text(ServerMessages.timeout), findsOneWidget);
      final retry = find.widgetWithText(FilledButton, 'Try Again');
      expect(retry.hitTestable(), findsOneWidget);
      expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);

      answer = true;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byType(BundleDetailsPage), findsOneWidget);
    });

    testWidgets('a missing order still opens its own page', (tester) async {
      await _pump(
        tester,
        const OrderRoutePage(orderId: 'o1'),
        width: 360,
        scale: 1,
        answer: (request) async => jsonResponse({'error': 'Not found.'}, 404),
      );
      expect(find.byType(OrderDetailsPage), findsOneWidget);
      expect(find.text("Couldn't load this order"), findsOneWidget);
    });
  });

  for (final (width, scale) in _sizes) {
    group('at $width x$scale', () {
      testWidgets("a bundle card is titled with the stall's name", (
        tester,
      ) async {
        final bundle = OrderBundle.fromJson(
          _bundle([
            _order('o1', item: _longName),
            _order('o2', item: 'Teh Tarik'),
          ]),
        );
        await _pump(
          tester,
          Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                BundleCard(bundle: bundle, now: DateTime.now(), onInfo: () {}),
              ],
            ),
          ),
          width: width,
          scale: scale,
          answer: (request) async => jsonResponse({}),
        );
        expect(tester.takeException(), isNull);
        final title = _plain(tester, const ValueKey('bundle-card-title'));
        expect(title, bundle.stallName);
        expect(find.byIcon(Icons.storefront_outlined), findsNothing);
      });

      testWidgets('Order Details of a tomorrow order says so above the QR, '
          'and its QR has a TalkBack label', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(
          tester,
          const OrderDetailsPage(orderId: 'o1'),
          width: width,
          scale: scale,
          answer: (request) async => jsonResponse({
            'order': _order('o1', startIn: const Duration(days: 1)),
          }),
        );
        expect(tester.takeException(), isNull);
        final day = find.byKey(const ValueKey('order-pickup-day'));
        expect(
          find.descendant(
            of: day,
            matching: find.textContaining('Pickup Tomorrow,'),
          ),
          findsOneWidget,
        );
        expect(
          tester.getRect(day).top,
          lessThan(tester.getRect(find.byType(PickupQrCard)).top),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });

      testWidgets('a refunded card order says when the money shows, with '
          'the card digits kept together', (tester) async {
        await _pump(
          tester,
          const OrderDetailsPage(orderId: 'o1'),
          width: width,
          scale: scale,
          answer: (request) async => jsonResponse({
            'order': _order(
              'o1',
              status: 'cancelled',
              extra: {
                'cancelledBy': 'vendor',
                'cancelReason': 'sold_out',
                'paymentMethod': 'card',
                'paymentStatus': 'refunded',
                'cardBrand': 'visa',
                'cardLast4': '4242',
              },
            ),
          }),
        );
        expect(tester.takeException(), isNull);
        final refund = _plain(tester, const ValueKey('order-refund'));
        expect(refund, contains('••••\u00a04242'));
        expect(refund, contains('5-10 working days'));
      });

      testWidgets('My Orders errors keep Try Again above the nav bar', (
        tester,
      ) async {
        await _pump(
          tester,
          const Scaffold(body: OrdersPage()),
          width: width,
          height: 640,
          scale: scale,
          bottomPadding: 100,
          answer: (request) async => http.Response('', 200),
        );
        expect(tester.takeException(), isNull);
        final retry = find.widgetWithText(FilledButton, 'Try Again');
        expect(retry.hitTestable(), findsOneWidget);
        expect(tester.getRect(retry).bottom, lessThanOrEqualTo(640 - 100));
      });

      testWidgets('empty My Orders offers Browse Food above the nav bar', (
        tester,
      ) async {
        await _pump(
          tester,
          const Scaffold(body: OrdersPage()),
          width: width,
          height: 640,
          scale: scale,
          bottomPadding: 100,
          answer: (request) async =>
              jsonResponse({'bundles': <Object>[], 'hasMore': false}),
        );
        expect(tester.takeException(), isNull);
        final browse = find.byKey(const ValueKey('orders-browse-food'));
        expect(browse.hitTestable(), findsOneWidget);
        expect(tester.getRect(browse).bottom, lessThanOrEqualTo(640 - 100));
      });

      testWidgets('the Pickup QR sheet scrolls with a fade and centres '
          'its heading and lines', (tester) async {
        final order = Order.fromJson(_order('o1'));
        await _pump(
          tester,
          _opener((context) => showPickupQrSheet(context, order)),
          width: width,
          height: 640,
          scale: scale,
          answer: (request) async => jsonResponse({'order': _order('o1')}),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('pickup-qr-sheet-fade')),
          findsOneWidget,
        );
        expect(find.byTooltip('Close'), findsNothing);
        final heading = tester.getRect(find.text('Pickup QR'));
        final window = tester.getRect(
          find.byKey(const ValueKey('pickup-qr-sheet-window')),
        );
        expect(heading.center.dx, moreOrLessEquals(width / 2, epsilon: 1));
        expect(window.center.dx, moreOrLessEquals(width / 2, epsilon: 1));
        expect(
          tester.getRect(find.textContaining('Nasi Lemak ·')).center.dx,
          moreOrLessEquals(width / 2, epsilon: 1),
        );
      });

      testWidgets('the cancel dialog fits and keeps its whole hint', (
        tester,
      ) async {
        final order = Order.fromJson(_order('o1'));
        await _pump(
          tester,
          _opener((context) => showCancelOrderDialog(context, order)),
          width: width,
          height: 640,
          scale: scale,
          answer: (request) async => jsonResponse({}),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('cancel-dialog-fade')),
          findsOneWidget,
        );
        expect(find.text('Choose a reason'), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, 'Cancel Order').hitTestable(),
          findsOneWidget,
        );
      });
    });
  }

  testWidgets('text on the QR card, the cancel dialog and the rate hint '
      'meets contrast', (tester) async {
    final handle = tester.ensureSemantics();
    final order = Order.fromJson(_order('o1'));
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const PickupQrCard(code: 'K7Q2M9', stallName: 'Warung Pak Din'),
            StallRatingBox(
              orderId: 'o1',
              stallName: 'Kafe Komputeran',
              rating: null,
              rateUntil: DateTime.now().add(const Duration(days: 2)),
            ),
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showCancelOrderDialog(context, order),
                child: const Text('open'),
              ),
            ),
          ],
        ),
      ),
      width: 360,
      scale: 1,
      answer: (request) async => jsonResponse({}),
    );
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await tester.ensureVisible(find.text('open'));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('Order Placed asks when you will arrive only with a way to '
      'answer', (tester) async {
    Order placed({required int savesLeft}) => Order.fromJson({
      ..._order('o1'),
      'arrivalSavesLeft': savesLeft,
      'cancelUntil': DateTime.now()
          .add(const Duration(hours: 1))
          .toUtc()
          .toIso8601String(),
    });

    await _pump(
      tester,
      OrderConfirmationPage(orders: [placed(savesLeft: 0)], onDone: (_) {}),
      width: 360,
      scale: 1,
      answer: (request) async => jsonResponse({}),
    );
    expect(find.text('When will you arrive?'), findsNothing);

    await _pump(
      tester,
      OrderConfirmationPage(
        key: const ValueKey('second'),
        orders: [placed(savesLeft: 2)],
        onDone: (_) {},
      ),
      width: 360,
      scale: 1,
      answer: (request) async => jsonResponse({}),
    );
    expect(find.text('When will you arrive?'), findsOneWidget);
    expect(find.text('Set Arrival Time'), findsOneWidget);
  });

  testWidgets('My Orders error at 360 x2.0 never stops with the heading '
      'cut in half', (tester) async {
    await _pump(
      tester,
      const Scaffold(body: OrdersPage()),
      width: 360,
      height: 640,
      scale: 2,
      bottomPadding: 100,
      answer: (request) async => http.Response('', 200),
    );
    final heading = find.text('My Orders');
    if (heading.evaluate().isNotEmpty) {
      final title = tester.getRect(heading);
      expect(title.top >= 0 || title.bottom <= 0, isTrue);
    }
    expect(
      find.widgetWithText(FilledButton, 'Try Again').hitTestable(),
      findsOneWidget,
    );
  });

  test('times keep their AM and PM, and short last words stay joined', () {
    expect(
      keepTimes('Today, 8:30 AM - 10:30 AM'),
      'Today, 8:30\u00a0AM\u00a0- 10:30\u00a0AM',
    );
    expect(keepLastWords('Reason: Sold out'), 'Reason: Sold\u00a0out');
    expect(
      keepTimes('until Dec 22, 10:10 AM.'),
      'until Dec\u00a022, 10:10\u00a0AM.',
    );
    expect(
      keepLastWords('a long finalwordthatislong'),
      'a long finalwordthatislong',
    );
  });
}
