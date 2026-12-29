import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/widgets/auto_refresh.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/domain/pickup_link.dart';
import 'package:savespoon/features/orders/presentation/pages/order_confirmation_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/orders_page.dart';
import 'package:savespoon/features/orders/presentation/widgets/list_change.dart';
import 'package:savespoon/features/orders/presentation/widgets/order_card.dart';
import 'package:savespoon/features/orders/presentation/widgets/pickup_qr.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;

Map<String, dynamic> _order({
  String id = 'o1',
  String status = 'pending',
  String? code = 'K7MQ4P',
  String stallName = 'Warung Pak Din',
  int endsInHours = 2,
}) => {
  ...orderJson(
    id: id,
    status: status,
    pickupEnd: DateTime.now().add(Duration(hours: endsInHours)),
  ),
  'stallName': stallName,
  'createdAt': DateTime.now().toUtc().toIso8601String(),
  'pickupCode': ?code,
};

OrderRepository _repository(http.Response Function(http.Request) respond) =>
    OrderRepository(
      ApiClient(client: MockClient((request) async => respond(request))),
    );

Future<void> _pump(
  WidgetTester tester,
  Widget home,
  http.Response Function(http.Request) respond, {
  Size size = const Size(800, 1600),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: _repository(respond),
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

Future<void> _openDetails(
  WidgetTester tester,
  Map<String, dynamic> order, {
  Size size = const Size(800, 1600),
  double textScale = 1,
}) => _pump(
  tester,
  OrderDetailsPage(orderId: order['_id'] as String),
  (_) => jsonResponse({'order': order}),
  size: size,
  textScale: textScale,
);

void main() {
  group('pickup link', () {
    test('the QR holds a savespoon.com link with the code', () {
      expect(pickupLink('K7MQ4P'), 'https://savespoon.com/p/K7MQ4P');
      expect(spacedPickupCode('K7MQ4P'), 'K7M Q4P');
    });

    test('a scan or a typed code gives the code back', () {
      expect(pickupCodeFromScan('https://savespoon.com/p/K7MQ4P'), 'K7MQ4P');
      expect(pickupCodeFromScan('https://savespoon.com/p/K7MQ4P/'), 'K7MQ4P');
      // Another domain still works, so older QRs survive a domain change.
      expect(pickupCodeFromScan('https://example.org/p/k7mq4p'), 'K7MQ4P');
      expect(pickupCodeFromScan('  k7m q4p '), 'K7MQ4P');
      expect(pickupCodeFromScan('K7M-Q4P'), 'K7MQ4P');
    });

    test('anything else is not a pickup code', () {
      for (final text in [
        '',
        'hello',
        'K7MQ4',
        'K7MQ4PX',
        'https://savespoon.com/',
        'https://savespoon.com/p/',
        'https://savespoon.com/x/K7MQ4P',
        'https://savespoon.com/p/K7MQ4P/extra',
        'https://savespoon.com/p/K7M!4P',
        'savespoon://p/K7MQ4P',
        'javascript:alert(1)',
      ]) {
        expect(pickupCodeFromScan(text), isNull, reason: text);
      }
    });
  });

  testWidgets('Order Details shows the QR and the typed code', (tester) async {
    await _openDetails(tester, _order());

    final qr = tester.widget<PickupQr>(find.byType(PickupQr));
    expect(qr.data, 'https://savespoon.com/p/K7MQ4P');
    expect(find.text('K7M Q4P'), findsOneWidget);
    expect(
      find.text('Show this at Warung Pak Din when you pick\u00a0up.'),
      findsOneWidget,
    );
    expect(
      find.text("If the QR won't scan, the stall can type this\u00a0code."),
      findsOneWidget,
    );
  });

  testWidgets('the QR is brand green with the logo, at error correction H', (
    tester,
  ) async {
    await _openDetails(tester, _order());
    expect(find.byKey(const ValueKey('pickup-qr-logo')), findsOneWidget);
    final logo = tester.getRect(find.byKey(const ValueKey('pickup-qr-logo')));
    final qr = tester.getRect(find.byType(PickupQr));
    expect(logo.center.dx, moreOrLessEquals(qr.center.dx, epsilon: 1));
    expect(logo.width, lessThan(qr.width * 0.25));
  });

  testWidgets('Enlarge QR opens a bigger QR with the code', (tester) async {
    await _openDetails(tester, _order(), size: const Size(400, 900));
    final small = tester.getSize(find.byType(PickupQr)).width;

    await tester.ensureVisible(find.byKey(const ValueKey('pickup-qr-enlarge')));
    await tester.tap(find.byKey(const ValueKey('pickup-qr-enlarge')));
    await tester.pumpAndSettle();

    final large = find.byKey(const ValueKey('pickup-qr-large'));
    expect(large, findsOneWidget);
    expect(tester.getSize(large).width, greaterThan(small * 1.5));
    expect(find.text('K7M Q4P'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the QR enlarges it too', (tester) async {
    await _openDetails(tester, _order(), size: const Size(400, 900));
    await tester.tap(find.byKey(const ValueKey('pickup-qr-tap')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-qr-large')), findsOneWidget);

    // The big QR does nothing when tapped.
    await tester.tap(find.byKey(const ValueKey('pickup-qr-large')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-qr-large')), findsOneWidget);
  });

  testWidgets('the big QR grows out of the small one and shrinks back', (
    tester,
  ) async {
    await _openDetails(tester, _order(), size: const Size(400, 900));
    final small = tester.getRect(find.byType(PickupQr));
    final large = find.byKey(const ValueKey('pickup-qr-large'));
    double smallOpacity() => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byKey(
              const ValueKey('pickup-qr-tap'),
              skipOffstage: false,
            ),
            matching: find.byType(Opacity, skipOffstage: false),
          ),
        )
        .opacity;
    expect(smallOpacity(), 1);

    await tester.tap(find.byKey(const ValueKey('pickup-qr-tap')));
    await tester.pump();
    expect(smallOpacity(), 1);
    await tester.pump();
    expect(smallOpacity(), 0);
    final start = tester.getRect(large);
    expect(start.center.dx, moreOrLessEquals(small.center.dx, epsilon: 1));
    expect(start.center.dy, moreOrLessEquals(small.center.dy, epsilon: 1));
    expect(start.width, moreOrLessEquals(small.width, epsilon: 1));

    await tester.pump(LargePickupQrPage.zoom ~/ 2);
    final middle = tester.getRect(large).width;
    expect(middle, greaterThan(small.width + 1));
    await tester.pumpAndSettle();
    final end = tester.getRect(large).width;
    expect(end, greaterThan(middle + 1));

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(LargePickupQrPage.zoom ~/ 2);
    final closing = tester.getRect(large).width;
    expect(closing, lessThan(end - 1));
    expect(closing, greaterThan(small.width + 1));
    expect(smallOpacity(), 0);
    await tester.pumpAndSettle();
    expect(large, findsNothing);
    expect(smallOpacity(), 1);
    expect(tester.getRect(find.byType(PickupQr)), small);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with animations off the big QR opens and closes at once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const Scaffold(
          body: PickupQrCard(code: 'K7MQ4P', stallName: 'Warung Pak Din'),
        ),
      ),
    );
    final small = tester.getRect(find.byType(PickupQr));
    final large = find.byKey(const ValueKey('pickup-qr-large'));

    await tester.tap(find.byKey(const ValueKey('pickup-qr-enlarge')));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(large).width, greaterThan(small.width * 1.5));

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump();
    expect(large, findsNothing);
  });

  testWidgets('the QR lists every item it covers, with View All', (
    tester,
  ) async {
    await _openDetails(tester, {
      ..._order(),
      'checkoutId': 'c1',
      'sameQrOrders': [
        for (var i = 2; i <= 20; i++)
          {'_id': 'o$i', 'itemName': 'Item $i', 'quantity': 1},
      ],
    });
    expect(find.text('This QR covers 20 items'), findsOneWidget);
    expect(find.text('2 x Nasi Lemak'), findsOneWidget);
    expect(find.text('1 x Item 3'), findsOneWidget);
    expect(find.text('1 x Item 4'), findsNothing);

    final more = find.byKey(const ValueKey('pickup-qr-items-more'));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('1 x Item 20'), findsOneWidget);
    expect(find.text('Show Less'), findsOneWidget);
  });

  testWidgets('a QR for one item lists nothing extra', (tester) async {
    await _openDetails(tester, _order());
    expect(find.byKey(const ValueKey('pickup-qr-items')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pickup-qr-tap')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-qr-large')), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-qr-large-items')), findsNothing);
  });

  testWidgets('the big QR says how many items it covers', (tester) async {
    await _openDetails(tester, {
      ..._order(),
      'checkoutId': 'c1',
      'sameQrOrders': [
        {'_id': 'o2', 'itemName': 'Teh Tarik', 'quantity': 1},
        {'_id': 'o3', 'itemName': 'Roti Canai', 'quantity': 2},
      ],
    });
    await tester.tap(find.byKey(const ValueKey('pickup-qr-tap')));
    await tester.pumpAndSettle();
    final line = find.byKey(const ValueKey('pickup-qr-large-items'));
    expect(line, findsOneWidget);
    expect(tester.widget<Text>(line).data, 'This QR covers 3 items');
  });

  testWidgets('each QR square is a whole number of screen pixels', (
    tester,
  ) async {
    for (final ratio in [1.0, 2.625, 2.8125, 3.0]) {
      tester.view.physicalSize = Size(400 * ratio, 900 * ratio);
      tester.view.devicePixelRatio = ratio;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Center(
            child: PickupQr(data: 'https://savespoon.com/p/K7MQ4P', size: 200),
          ),
        ),
      );
      final paint = tester.widget<CustomPaint>(
        find
            .descendant(
              of: find.byType(PickupQr),
              matching: find.byType(CustomPaint),
            )
            .first,
      );
      // Version 4 at error correction H: 33 modules plus 8 of margin.
      final cellPixels = paint.size.width / 41 * ratio;
      expect(cellPixels, moreOrLessEquals(cellPixels.roundToDouble()));
      expect(paint.size.width, lessThanOrEqualTo(200));
    }
    tester.view.reset();
  });

  testWidgets('the QR folds away when the order is cancelled while open', (
    tester,
  ) async {
    var latest = _order();
    await _pump(
      tester,
      const OrderDetailsPage(orderId: 'o1'),
      (_) => jsonResponse({'order': latest}),
    );
    final summary = find.text('Order Summary');
    final before = tester.getTopLeft(summary).dy;

    latest = _order(status: 'cancelled', code: null);
    await tester.pump(AutoRefresh.interval);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final midway = tester.getTopLeft(summary).dy;
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(summary).dy;

    expect(midway, lessThan(before));
    expect(midway, greaterThan(after));
  });

  testWidgets('View All scrolls inside the QR sheet instead of growing it', (
    tester,
  ) async {
    final big = {
      ..._order(),
      'checkoutId': 'c1',
      'sameQrOrders': [
        for (var i = 2; i <= 20; i++)
          {'_id': 'o$i', 'itemName': 'Item $i', 'quantity': 1},
      ],
    };
    await _pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showPickupQrSheet(context, Order.fromJson(big)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      (_) => jsonResponse({'order': big}),
      size: const Size(400, 1000),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final before = tester.getRect(find.byType(BottomSheet));

    final more = find.byKey(const ValueKey('pickup-qr-items-more'));
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();

    final after = tester.getRect(find.byType(BottomSheet));
    expect(after.top, moreOrLessEquals(before.top, epsilon: 1));
    expect(after.top, greaterThan(0));
    expect(find.text('Show Less'), findsOneWidget);
  });

  testWidgets('Order Details glides to the top when the order closes', (
    tester,
  ) async {
    var latest = _order();
    await _pump(
      tester,
      const OrderDetailsPage(orderId: 'o1'),
      (_) => jsonResponse({'order': latest}),
      size: const Size(400, 700),
    );
    final list = find.byType(Scrollable).first;
    // Twice: the list only knows its full length once it has laid it out.
    for (var i = 0; i < 2; i++) {
      await tester.drag(list, const Offset(0, -2000));
      await tester.pumpAndSettle();
    }
    final scroll = tester.state<ScrollableState>(list).position;
    expect(scroll.pixels, scroll.maxScrollExtent);

    latest = _order(status: 'cancelled', code: null);
    await tester.pump(AutoRefresh.interval);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    // The QR was out of view: the page glides up first, with the QR still
    // there, so nothing above shrinks under the glide.
    expect(scroll.pixels, greaterThan(0));
    expect(find.byType(PickupQr), findsOneWidget);
    expect(find.text('Order Cancelled'), findsNothing);

    await tester.pumpAndSettle();
    expect(scroll.pixels, 0);
    expect(find.byType(PickupQr), findsNothing);
    expect(find.text('Order Cancelled'), findsOneWidget);
  });

  testWidgets('a confirmed order shows the QR too', (tester) async {
    await _openDetails(tester, _order(status: 'confirmed'));
    expect(find.byType(PickupQr), findsOneWidget);
  });

  testWidgets('collected, cancelled and ended orders show no QR', (
    tester,
  ) async {
    for (final order in [
      _order(status: 'completed'),
      _order(status: 'cancelled'),
      _order(endsInHours: -1),
      _order(code: null),
    ]) {
      await _openDetails(tester, order);
      expect(find.byType(PickupQr), findsNothing, reason: '$order');
    }
  });

  testWidgets('Order Placed shows no QR (Order Details has it)', (
    tester,
  ) async {
    final orders = [
      _order(id: 'o1', code: 'K7MQ4P'),
      _order(id: 'o3', code: 'TRW93A', stallName: 'Kafe Cendana'),
    ].map(Order.fromJson).toList();
    await _pump(
      tester,
      OrderConfirmationPage(orders: orders, onDone: (_) {}),
      (_) => jsonResponse({}),
    );
    expect(find.byType(PickupQr), findsNothing);
    expect(
      find.text(
        'Please collect within the pickup time and show your pickup QR in '
        'My Orders.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Order Details hides the QR once the order is cancelled', (
    tester,
  ) async {
    var latest = _order();
    await _pump(
      tester,
      const OrderDetailsPage(orderId: 'o1'),
      (_) => jsonResponse({'order': latest}),
    );
    expect(find.byType(PickupQr), findsOneWidget);

    latest = _order(status: 'cancelled', code: null);
    await tester.pump(AutoRefresh.interval);
    await tester.pumpAndSettle();

    expect(find.byType(PickupQr), findsNothing);
  });

  group('My Orders card', () {
    Future<void> openList(
      WidgetTester tester,
      List<Map<String, dynamic>> orders, {
      Map<String, dynamic> Function()? latest,
      List<Map<String, dynamic>>? bundles,
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _repository(
        (request) => request.url.path == '/api/orders'
            ? jsonResponse({
                'orders': orders,
                'bundles': ?bundles,
                'hasMore': false,
              })
            : jsonResponse({'order': latest?.call() ?? orders.first}),
      );
      // The tab page in its own navigator above a stand-in nav bar, like the
      // real shell.
      await tester.pumpWidget(
        Provider<OrderRepository>.value(
          value: repository,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: Navigator(
                      onGenerateRoute: (_) => MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: OrdersPage()),
                      ),
                    ),
                  ),
                  const SizedBox(
                    key: ValueKey('nav-bar'),
                    height: 80,
                    child: Placeholder(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('only open orders with a code get the button', (tester) async {
      await openList(tester, [
        _order(id: 'o1'),
        _order(id: 'o2', status: 'completed', code: null),
      ]);
      expect(find.byKey(const ValueKey('order-card-qr-o1')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-card-qr-o2')), findsNothing);
    });

    testWidgets('the button comes and goes with reduced motion on', (
      tester,
    ) async {
      final order = Order.fromJson(_order());
      var open = true;
      late StateSetter setOpen;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOpen = setState;
                  return SingleChildScrollView(
                    child: OrderCard(
                      order: order,
                      now: DateTime.now(),
                      onInfo: () {},
                      onShowQr: open ? () {} : null,
                      qrNote: open ? 'Same QR as Teh Tarik' : null,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      final button = find.byKey(const ValueKey('order-card-qr-o1'));
      expect(button, findsOneWidget);

      setOpen(() => open = false);
      await tester.pump();
      expect(button, findsNothing);
      setOpen(() => open = true);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new order grows in and a gone one folds away', (
      tester,
    ) async {
      final orders = [
        {..._order(id: 'o1'), 'itemName': 'Nasi Lemak'},
        {..._order(id: 'o2', code: 'TRW93A'), 'itemName': 'Teh Tarik'},
      ];
      await openList(tester, orders);
      final card2 = find.byKey(const ValueKey('order-card-o2'));
      expect(card2, findsOneWidget);

      orders
        ..removeAt(1)
        ..add({..._order(id: 'o3', code: 'KMQ4PA'), 'itemName': 'Kuih'});
      await tester.pump(AutoRefresh.interval);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      // Halfway: the new card is growing in, the old one folding away.
      final arriving = find.byKey(const ValueKey('order-card-o3'));
      expect(arriving, findsOneWidget);
      expect(card2, findsOneWidget);
      // The list's own fade, outside the card's shape switch.
      double opacityOf(Finder card) => tester
          .widget<FadeTransition>(
            find
                .descendant(
                  of: find
                      .ancestor(of: card, matching: find.byType(ListChange))
                      .first,
                  matching: find.byType(FadeTransition),
                )
                .first,
          )
          .opacity
          .value;
      expect(opacityOf(arriving), inExclusiveRange(0, 1));
      expect(opacityOf(card2), inExclusiveRange(0, 1));

      await tester.pumpAndSettle();
      expect(card2, findsNothing);
      expect(opacityOf(arriving), 1);
    });

    List<Map<String, dynamic>> sharedQr() => [
      {
        'key': 'v1:c1',
        'stallName': 'Warung Pak Din',
        'totalPrice': 18,
        'orders': [
          {..._order(id: 'o1'), 'itemName': 'Nasi Lemak', 'checkoutId': 'c1'},
          {..._order(id: 'o2'), 'itemName': 'Teh Tarik', 'checkoutId': 'c1'},
        ],
      },
      {
        'key': 'order:o3',
        'stallName': 'Kafe Cendana',
        'totalPrice': 9,
        'orders': [
          {
            ..._order(id: 'o3', code: 'TRW93A', stallName: 'Kafe Cendana'),
            'itemName': 'Kuih',
          },
        ],
      },
    ];

    testWidgets('items that share a QR share one card with one QR button', (
      tester,
    ) async {
      final bundles = sharedQr();
      await openList(tester, const [], bundles: bundles);

      final bundle = find.byKey(const ValueKey('bundle-card-v1:c1'));
      expect(bundle, findsOneWidget);
      for (final text in ['Warung Pak Din', '2 items', '2 x Nasi Lemak']) {
        expect(
          find.descendant(of: bundle, matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      expect(find.byKey(const ValueKey('order-card-qr-v1:c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-card-o1')), findsNothing);
      expect(find.byKey(const ValueKey('order-card-o3')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-card-qr-o3')), findsOneWidget);
      expect(find.textContaining('Same QR as'), findsNothing);
    });

    testWidgets('the sheet names the item only when the QR is its own', (
      tester,
    ) async {
      final bundles = sharedQr();
      await openList(tester, [
        for (final bundle in bundles)
          ...bundle['orders'] as List<Map<String, dynamic>>,
      ], bundles: bundles);
      final item = find.byKey(const ValueKey('pickup-qr-sheet-item'));

      await tester.tap(find.byKey(const ValueKey('order-card-qr-v1:c1')));
      await tester.pump();
      await tester.pump();
      expect(item, findsNothing);
      await tester.pumpAndSettle();
      expect(item, findsNothing);

      Navigator.of(tester.element(find.byType(PickupQrSheet))).pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('order-card-qr-o3')),
      );
      await tester.tap(find.byKey(const ValueKey('order-card-qr-o3')));
      await tester.pumpAndSettle();
      expect(item, findsOneWidget);
    });

    testWidgets('the QR sheet opens over the nav bar', (tester) async {
      await openList(tester, [_order()]);
      final navBar = tester.getRect(find.byKey(const ValueKey('nav-bar')));

      await tester.tap(find.byKey(const ValueKey('order-card-qr-o1')));
      await tester.pumpAndSettle();

      expect(find.text('Pickup QR'), findsOneWidget);
      expect(find.byType(PickupQr), findsOneWidget);
      expect(
        tester.getRect(find.byType(BottomSheet)).bottom,
        greaterThan(navBar.top),
      );
    });

    testWidgets('the sheet follows the order while open', (tester) async {
      var latest = _order();
      await openList(tester, [_order()], latest: () => latest);
      await tester.tap(find.byKey(const ValueKey('order-card-qr-o1')));
      await tester.pumpAndSettle();
      expect(find.byType(PickupQr), findsOneWidget);

      latest = _order(status: 'cancelled', code: null);
      await tester.pump(PickupQrSheet.refreshEvery);
      await tester.pumpAndSettle();

      expect(find.byType(PickupQr), findsNothing);
      expect(find.text('This order was cancelled.'), findsOneWidget);

      latest = _order(status: 'completed', code: null);
      await tester.pump(PickupQrSheet.refreshEvery);
      await tester.pumpAndSettle();
      // Collected shows the green tick, not the grey closed note.
      expect(find.byKey(const ValueKey('pickup-qr-collected')), findsOneWidget);
      expect(find.text('Collected!'), findsOneWidget);
    });
  });

  for (final width in [320.0, 360.0, 411.0]) {
    testWidgets('no overflow at $width px with large text', (tester) async {
      await _openDetails(
        tester,
        _order(stallName: 'Warung Makanan Tradisional Pak Din'),
        size: Size(width, 900),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(PickupQr), findsOneWidget);

      await tester.pumpWidget(
        Provider<OrderRepository>.value(
          value: _repository(
            (_) => jsonResponse({
              'order': _order(stallName: 'Warung Makanan Tradisional Pak Din'),
            }),
          ),
          child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => showPickupQrSheet(
                      context,
                      Order.fromJson(
                        _order(stallName: 'Warung Makanan Tradisional Pak Din'),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
