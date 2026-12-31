import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/presentation/widgets/food_thumbnail.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/domain/order_bundle.dart';
import 'package:savespoon/features/orders/presentation/pages/bundle_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_route_page.dart';
import 'package:savespoon/features/orders/presentation/widgets/bundle_card.dart';
import 'package:savespoon/features/orders/presentation/widgets/pickup_qr.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;

// Items bought together share one pickup time.
final _pickupEnd = DateTime.now().add(const Duration(hours: 2));

Map<String, dynamic> _item(
  String id,
  String name, {
  String status = 'pending',
  int quantity = 1,
  double total = 4,
  bool cancellable = true,
  String? code = 'K7MQ4P',
  String? paymentMethod,
  String? paymentStatus,
  String? cancelledBy,
  String? cancelReason,
}) {
  final open = status == 'pending' || status == 'confirmed';
  return {
    ...orderJson(id: id, status: status, pickupEnd: _pickupEnd),
    'itemName': name,
    'quantity': quantity,
    'totalPrice': total,
    'checkoutId': 'c1',
    'listingId': 'l-$id',
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    if (open) 'pickupCode': ?code,
    if (open && cancellable)
      'cancelUntil': DateTime.now()
          .add(const Duration(minutes: 30))
          .toUtc()
          .toIso8601String(),
    'paymentMethod': ?paymentMethod,
    'paymentStatus': ?paymentStatus,
    'cancelledBy': ?cancelledBy,
    'cancelReason': ?cancelReason,
  };
}

Map<String, dynamic> _bundle(
  List<Map<String, dynamic>> orders, {
  String stallName = 'Warung Pak Din',
}) => {
  'key': 'v1:c1',
  'stallName': stallName,
  'checkoutId': 'c1',
  'totalPrice': orders.fold<num>(0, (sum, o) => sum + (o['totalPrice'] as num)),
  'orders': [
    for (final order in orders) {...order, 'stallName': stallName},
  ],
};

OrderBundle _parse(Map<String, dynamic> json) => OrderBundle.fromJson(json);

class _Server {
  _Server(this.bundle);

  Map<String, dynamic> bundle;
  final List<http.Request> requests = [];

  OrderRepository repository() => OrderRepository(
    ApiClient(
      client: MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        if (path.endsWith('/bundle')) return jsonResponse({'bundle': bundle});
        if (path.endsWith('/cancel')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final id = path.split('/')[3];
          final all = body['wholeBundle'] == true;
          final cancelled = [
            for (final order in bundle['orders'] as List)
              if (all || (order as Map)['_id'] == id)
                {...order as Map<String, dynamic>, 'status': 'cancelled'},
          ];
          return jsonResponse({'cancelled': cancelled, 'skipped': []});
        }
        final id = path.split('/').last;
        final orders = (bundle['orders'] as List).cast<Map<String, dynamic>>();
        final order = orders.firstWhere(
          (order) => order['_id'] == id,
          orElse: () => orders.first,
        );
        return jsonResponse({'order': order});
      }),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget home,
  _Server server, {
  Size size = const Size(800, 1600),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: server.repository(),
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

void main() {
  group('bundle status', () {
    final now = DateTime.now();

    test('an item still to collect sets the status', () {
      final bundle = _parse(
        _bundle([
          _item('o1', 'Nasi Lemak', status: 'cancelled'),
          _item('o2', 'Teh Tarik', status: 'confirmed'),
          _item('o3', 'Kuih'),
        ]),
      );
      expect(bundle.stageAt(now), OrderStage.pending);
      expect(bundle.lead.id, 'o2');
      expect(bundle.cancelledCount, 1);
    });

    test('collected beats cancelled; all cancelled is cancelled', () {
      expect(
        _parse(
          _bundle([
            _item('o1', 'Nasi Lemak', status: 'cancelled'),
            _item('o2', 'Teh Tarik', status: 'completed'),
          ]),
        ).stageAt(now),
        OrderStage.completed,
      );
      expect(
        _parse(
          _bundle([
            _item('o1', 'Nasi Lemak', status: 'cancelled'),
            _item('o2', 'Teh Tarik', status: 'cancelled'),
          ]),
        ).stageAt(now),
        OrderStage.cancelled,
      );
    });

    test('a card bundle shows Paid while any item is paid', () {
      final bundle = _parse(
        _bundle([
          _item(
            'o1',
            'Nasi Lemak',
            status: 'cancelled',
            paymentMethod: 'card',
            paymentStatus: 'refund_pending',
          ),
          _item(
            'o2',
            'Teh Tarik',
            paymentMethod: 'card',
            paymentStatus: 'paid',
          ),
        ]),
      );
      expect(bundle.paymentOrder.id, 'o2');
      expect(bundle.paymentOrder.paymentLabelText, 'Paid');
    });

    test('a server without bundles reads each order as its own card', () {
      final page = OrderBundle.single(Order.fromJson(_item('o1', 'Kuih')));
      expect(page.isBundle, isFalse);
      expect(page.key, 'order:o1');
    });
  });

  group('bundle card', () {
    Future<void> showCard(
      WidgetTester tester,
      OrderBundle bundle, {
      Size size = const Size(400, 900),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: BundleCard(
                bundle: bundle,
                now: DateTime.now(),
                onInfo: () {},
                onShowQr: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('names the stall, the items and the total once', (
      tester,
    ) async {
      await showCard(
        tester,
        _parse(
          _bundle([
            _item('o1', 'Nasi Lemak', total: 4),
            _item(
              'o2',
              'Teh Tarik',
              quantity: 2,
              total: 2,
              status: 'cancelled',
            ),
            _item('o3', 'Kuih', total: 1.5),
          ]),
        ),
      );
      for (final text in [
        'Warung Pak Din',
        '3 items',
        '1 x Nasi Lemak',
        '2 x Teh Tarik · Cancelled',
        '…\u00a01\u00a0more',
        'Pending',
        'RM 7.50',
        'Show Pickup QR',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    testWidgets('a cancelled bundle greys its photo', (tester) async {
      await showCard(
        tester,
        _parse(
          _bundle([
            _item('o1', 'Nasi Lemak', status: 'cancelled'),
            _item('o2', 'Teh Tarik', status: 'cancelled'),
          ]),
        ),
      );
      expect(
        tester.widget<FoodThumbnail>(find.byType(FoodThumbnail)).available,
        isFalse,
      );
    });

    testWidgets('a bundle paid by card shows the card line once', (
      tester,
    ) async {
      await showCard(
        tester,
        _parse(
          _bundle([
            _item(
              'o1',
              'Nasi Lemak',
              paymentMethod: 'card',
              paymentStatus: 'paid',
            ),
            _item(
              'o2',
              'Teh Tarik',
              paymentMethod: 'card',
              paymentStatus: 'paid',
            ),
          ]),
        ),
      );
      expect(find.byKey(const ValueKey('order-payment')), findsOneWidget);
    });

    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('no overflow at $width px, text x$scale', (tester) async {
          await showCard(
            tester,
            _parse(
              _bundle([
                _item('o1', 'Nasi Lemak Ayam Berempah Istimewa ' * 2),
                _item('o2', 'Teh Tarik Kurang Manis Ais', quantity: 999),
                _item('o3', 'Kuih'),
              ], stallName: 'Warung Pak Din Selera Kampung Arked Meranti'),
            ),
            size: Size(width, 1400),
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('bundle page', () {
    testWidgets('the total counts only the items that are not cancelled', (
      tester,
    ) async {
      final server = _Server(
        _bundle([
          _item('o1', 'Nasi Lemak'),
          _item('o2', 'Teh Tarik', status: 'cancelled'),
        ]),
      );
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);

      expect(find.text('Total (1 item)'), findsOneWidget);
    });

    Map<String, dynamic> twoOpen() => _bundle([
      _item('o1', 'Nasi Lemak'),
      _item('o2', 'Teh Tarik', quantity: 2, total: 2),
    ]);

    String shownName(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('order-details-name')))
        .textSpan!
        .toPlainText();

    Future<void> swipe(WidgetTester tester) async {
      await tester.drag(
        find.byKey(const ValueKey('bundle-photos')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('looks like Order Details, with photos that swipe', (
      tester,
    ) async {
      final server = _Server(twoOpen());
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);

      expect(find.byType(PickupQr), findsOneWidget);
      expect(find.byKey(const ValueKey('bundle-page-dots')), findsOneWidget);
      expect(find.byKey(const ValueKey('stall-name-link')), findsOneWidget);
      expect(find.byKey(const ValueKey('stall-name-icon')), findsOneWidget);
      expect(find.text('Order Details'), findsOneWidget);
      expect(shownName(tester), 'Nasi Lemak +\u00a01\u00a0more');
      // The Order Summary lists the whole bundle.
      for (final id in ['o1', 'o2']) {
        expect(find.byKey(ValueKey('bundle-summary-$id')), findsOneWidget);
      }
      expect(find.text('Total (2 items)'), findsOneWidget);
      expect(find.text('RM 6.00'), findsOneWidget);
      expect(find.byKey(const ValueKey('bundle-cancel-o1')), findsOneWidget);
      expect(find.byKey(const ValueKey('bundle-cancel-o2')), findsOneWidget);
      expect(find.text('Cancel All 2 Items'), findsOneWidget);

      await swipe(tester);

      expect(shownName(tester), 'Teh Tarik +\u00a01\u00a0more');
      // Tapping an item in the Order Summary swipes back to it.
      await tester.ensureVisible(
        find.byKey(const ValueKey('bundle-summary-o1')),
      );
      await tester.tap(find.byKey(const ValueKey('bundle-summary-o1')));
      await tester.pumpAndSettle();
      expect(shownName(tester), 'Nasi Lemak +\u00a01\u00a0more');
      expect(find.byType(PickupQr), findsOneWidget);
      expect(find.text('RM 6.00'), findsOneWidget);
      expect(
        server.requests.map((request) => request.url.path),
        contains('/api/orders/o1/bundle'),
      );
    });

    testWidgets('with one item left, the QR names it like a single order', (
      tester,
    ) async {
      final server = _Server(
        _bundle([
          _item('o1', 'Nasi Lemak', status: 'cancelled'),
          _item('o2', 'Teh Tarik', quantity: 2, total: 2),
        ]),
      );
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);

      expect(find.byKey(const ValueKey('bundle-qr-single')), findsOneWidget);
      expect(
        find.text('This QR is for Teh Tarik · Quantity:\u00a02'),
        findsOneWidget,
      );
      expect(find.textContaining('This QR covers'), findsNothing);
    });

    testWidgets('with two items open, the QR card lists them instead', (
      tester,
    ) async {
      final server = _Server(twoOpen());
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);

      expect(find.byKey(const ValueKey('bundle-qr-single')), findsNothing);
      expect(find.textContaining('This QR covers'), findsOneWidget);
    });

    testWidgets('the dots and the summary highlight follow the swipe', (
      tester,
    ) async {
      final server = _Server(twoOpen());
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);
      final highlight = find.byKey(const ValueKey('bundle-summary-highlight'));
      double highlightTop() => tester.getTopLeft(highlight).dy;
      double rowTop(String id) =>
          tester.getTopLeft(find.byKey(ValueKey('bundle-summary-$id'))).dy;
      List<double> dotWidths() => [
        for (final dot in tester.widgetList<Container>(
          find.descendant(
            of: find.byKey(const ValueKey('bundle-page-dots')),
            matching: find.byType(Container),
          ),
        ))
          dot.constraints?.maxWidth ?? 0,
      ];

      expect(highlightTop(), moreOrLessEquals(rowTop('o1'), epsilon: 0.5));
      expect(dotWidths(), [18, 7]);

      // Halfway through a swipe both move part of the way.
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('bundle-photos'))),
      );
      // Past the drag slop first, then part of the way.
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-300, 0));
      await tester.pump();
      final widths = dotWidths();
      expect(widths[0], inExclusiveRange(7, 18));
      expect(widths[1], inExclusiveRange(7, 18));
      expect(highlightTop(), greaterThan(rowTop('o1')));
      expect(highlightTop(), lessThan(rowTop('o2')));
      // Let go before halfway: both slide back with the photo.
      await gesture.up();
      await tester.pumpAndSettle();
      expect(highlightTop(), moreOrLessEquals(rowTop('o1'), epsilon: 0.5));
      expect(dotWidths(), [18, 7]);

      await tester.drag(
        find.byKey(const ValueKey('bundle-photos')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();

      expect(highlightTop(), moreOrLessEquals(rowTop('o2'), epsilon: 0.5));
      expect(dotWidths(), [7, 18]);
    });

    testWidgets('swiping onto a cancelled item folds the old box away', (
      tester,
    ) async {
      final server = _Server(
        _bundle([
          _item('o1', 'Nasi Lemak'),
          _item('o2', 'Teh Tarik', status: 'cancelled', cancelledBy: 'vendor'),
        ]),
      );
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);

      await tester.drag(
        find.byKey(const ValueKey('bundle-photos')),
        const Offset(-500, 0),
      );
      // The pickup details fold away while the cancelled box folds in.
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        final boxes =
            find
                .byKey(const ValueKey('order-cancelled-box'))
                .evaluate()
                .length +
            find.byKey(const ValueKey('pickup-details')).evaluate().length;
        expect(boxes, inInclusiveRange(1, 2));
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-cancelled-box')), findsOneWidget);
      expect(find.byKey(const ValueKey('pickup-details')), findsNothing);
    });

    testWidgets('between two cancelled items one box keeps its shape', (
      tester,
    ) async {
      final server = _Server(
        _bundle([
          _item(
            'o1',
            'Nasi Lemak',
            status: 'cancelled',
            cancelledBy: 'vendor',
            cancelReason: 'sold_out',
          ),
          _item(
            'o2',
            'Teh Tarik',
            status: 'cancelled',
            cancelledBy: 'customer',
          ),
        ]),
      );
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);
      final box = find.byKey(const ValueKey('order-cancelled-box'));
      final withReason = tester.getSize(box).height;
      expect(find.text('Reason: Sold\u00a0out'), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('bundle-photos')),
        const Offset(-500, 0),
      );
      var between = false;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(box, findsOneWidget);
        final height = tester.getSize(box).height;
        if (height < withReason - 1) between = true;
      }
      await tester.pumpAndSettle();
      final without = tester.getSize(box).height;

      expect(without, lessThan(withReason));
      expect(between, isTrue, reason: 'the box shrinks over time');
      expect(find.text('You cancelled this\u00a0order'), findsOneWidget);
      expect(find.text('Reason: Sold\u00a0out'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a tap\'s swipe caught by a finger keeps name and photo together',
      (tester) async {
        final server = _Server(
          _bundle([
            _item('o1', 'Nasi Lemak'),
            _item('o2', 'Teh Tarik'),
            _item('o3', 'Kuih Lapis'),
          ]),
        );
        await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);
        final photos = find.byKey(const ValueKey('bundle-photos'));

        // Tap the last line, then grab the photos halfway through the swipe
        // and drag back the other way.
        await tester.ensureVisible(
          find.byKey(const ValueKey('bundle-summary-o3')),
        );
        await tester.tap(find.byKey(const ValueKey('bundle-summary-o3')));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.ensureVisible(photos);
        await tester.drag(photos, const Offset(400, 0));
        await tester.pumpAndSettle();

        final controller = tester.widget<PageView>(photos).controller!;
        final index = controller.page!.round();
        final visible = find.byKey(
          ValueKey('bundle-photo-${['o1', 'o2', 'o3'][index]}'),
        );
        expect(visible, findsOneWidget);
        expect(
          shownName(tester),
          startsWith(['Nasi Lemak', 'Teh Tarik', 'Kuih Lapis'][index]),
        );
      },
    );

    testWidgets('a line tapped with the photos scrolled away swipes them too', (
      tester,
    ) async {
      final server = _Server(
        _bundle([
          _item('o1', 'Nasi Lemak'),
          _item('o2', 'Teh Tarik'),
          _item('o3', 'Kuih Lapis'),
        ]),
      );
      await _pump(
        tester,
        const BundleDetailsPage(orderId: 'o1'),
        server,
        size: const Size(400, 700),
      );
      final photos = find.byKey(const ValueKey('bundle-photos'));

      // Scroll far enough down that the photos leave the screen.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('bundle-summary-o3')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bundle-summary-o3')));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      final controller = tester.widget<PageView>(photos).controller!;
      expect(controller.page!.round(), 2);
      expect(find.byKey(const ValueKey('bundle-photo-o3')), findsOneWidget);
      expect(shownName(tester), startsWith('Kuih Lapis'));
    });

    testWidgets('with a long name, Cancel sits under the price', (
      tester,
    ) async {
      final server = _Server(
        _bundle([
          _item('o1', 'Nasi Lemak Ayam Berempah Istimewa Dengan Sambal ' * 2),
          _item('o2', 'Teh Tarik'),
        ]),
      );
      await _pump(
        tester,
        const BundleDetailsPage(orderId: 'o1'),
        server,
        size: const Size(360, 1600),
      );
      final line = find.byKey(const ValueKey('bundle-summary-o1'));
      final price = find.descendant(of: line, matching: find.text('RM 4.00'));
      final cancel = find.byKey(const ValueKey('bundle-cancel-o1'));
      final detail = find.descendant(
        of: line,
        matching: find.byKey(const ValueKey('bundle-summary-detail')),
      );

      expect(
        tester.getRect(cancel).top,
        greaterThan(tester.getRect(price).bottom),
      );
      expect(
        tester.getRect(cancel).right,
        moreOrLessEquals(tester.getRect(price).right, epsilon: 1),
      );
      expect(
        tester.getRect(cancel).center.dy,
        moreOrLessEquals(tester.getRect(detail).center.dy, epsilon: 10),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pickup time that changes line count glides', (tester) async {
      final later = DateTime.now().add(const Duration(hours: 5));
      final server = _Server(
        _bundle([
          _item('o1', 'Kuih'),
          {
            ..._item('o2', 'Nasi Lemak Ayam Berempah Istimewa Dengan Sambal'),
            'pickupStart': later.toUtc().toIso8601String(),
            'pickupEnd': later
                .add(const Duration(hours: 1))
                .toUtc()
                .toIso8601String(),
          },
        ]),
      );
      await _pump(
        tester,
        const BundleDetailsPage(orderId: 'o1'),
        server,
        size: const Size(360, 1600),
      );
      final card = find
          .ancestor(
            of: find.text('Pickup Details'),
            matching: find.byType(Container),
          )
          .first;
      final short = tester.getSize(card).height;

      await tester.drag(
        find.byKey(const ValueKey('bundle-photos')),
        const Offset(-500, 0),
      );
      final heights = <double>[];
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        heights.add(tester.getSize(card).height);
      }
      await tester.pumpAndSettle();
      final tall = tester.getSize(card).height;

      expect(tall, greaterThan(short));
      expect(
        heights.where((h) => h > short + 1 && h < tall - 1),
        isNotEmpty,
        reason: 'the card grows through in-between heights',
      );
      expect(find.byKey(const ValueKey('bundle-pickup-time')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a link opens on its own item', (tester) async {
      final server = _Server(twoOpen());
      await _pump(tester, const OrderRoutePage(orderId: 'o2'), server);

      expect(find.byType(BundleDetailsPage), findsOneWidget);
      expect(shownName(tester), 'Teh Tarik +\u00a01\u00a0more');
    });

    testWidgets('an item\'s own Cancel cancels only that item', (tester) async {
      final server = _Server(twoOpen());
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);
      await swipe(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey('bundle-cancel-o2')),
      );
      await tester.tap(find.byKey(const ValueKey('bundle-cancel-o2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel Order'));
      await tester.pumpAndSettle();

      final cancel = server.requests.singleWhere(
        (request) => request.url.path.endsWith('/cancel'),
      );
      expect(cancel.url.path, '/api/orders/o2/cancel');
      expect(jsonDecode(cancel.body)['wholeBundle'], isNull);
      // Order Cancelled says what is still to collect.
      expect(
        find.byKey(const ValueKey('order-cancelled-still-open')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Your Nasi Lemak from Warung Pak Din is still waiting for pickup, '
          'with the same pickup QR.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Cancel All cancels the bundle, not the whole checkout', (
      tester,
    ) async {
      final server = _Server(twoOpen());
      await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);

      await tester.ensureVisible(
        find.byKey(const ValueKey('bundle-cancel-all')),
      );
      await tester.tap(find.byKey(const ValueKey('bundle-cancel-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel All 2 Orders'));
      await tester.pumpAndSettle();

      final cancel = server.requests.singleWhere(
        (request) => request.url.path.endsWith('/cancel'),
      );
      final body = jsonDecode(cancel.body) as Map<String, dynamic>;
      expect(body['wholeBundle'], isTrue);
      expect(body['wholeCheckout'], isFalse);
    });

    testWidgets(
      'a cancelled item shows the cancelled box like a single order',
      (tester) async {
        final server = _Server(
          _bundle([
            _item(
              'o1',
              'Nasi Lemak',
              paymentMethod: 'card',
              paymentStatus: 'paid',
            ),
            _item(
              'o2',
              'Teh Tarik',
              status: 'cancelled',
              cancelledBy: 'vendor',
              cancelReason: 'sold_out',
              paymentMethod: 'card',
              paymentStatus: 'refund_pending',
            ),
          ]),
        );
        await _pump(tester, const BundleDetailsPage(orderId: 'o1'), server);
        expect(find.byKey(const ValueKey('order-cancelled-box')), findsNothing);
        expect(find.byKey(const ValueKey('bundle-cancel-o1')), findsOneWidget);
        // One item left to cancel: no Cancel All.
        expect(find.byKey(const ValueKey('bundle-cancel-all')), findsNothing);

        await swipe(tester);

        expect(
          find.byKey(const ValueKey('order-cancelled-box')),
          findsOneWidget,
        );
        expect(find.text('Cancelled by the\u00a0stall'), findsOneWidget);
        expect(find.text('Reason: Sold\u00a0out'), findsOneWidget);
        expect(
          find.text('RM 4.50 each · Cancelled · Refund Pending'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('bundle-cancel-o2')), findsNothing);
      },
    );

    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('no overflow at $width px, text x$scale', (tester) async {
          final server = _Server(
            _bundle([
              _item(
                'o1',
                'Nasi Lemak Ayam Berempah Istimewa ' * 2,
                paymentMethod: 'card',
                paymentStatus: 'paid',
              ),
              _item(
                'o2',
                'Teh Tarik',
                quantity: 999,
                total: 1250,
                status: 'cancelled',
                cancelledBy: 'admin',
              ),
            ], stallName: 'Warung Pak Din Selera Kampung Arked Meranti'),
          );
          await _pump(
            tester,
            const BundleDetailsPage(orderId: 'o1'),
            server,
            size: Size(width, 800),
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('opening an order from a link', () {
    testWidgets('a bundle opens the bundle page', (tester) async {
      final server = _Server(
        _bundle([_item('o1', 'Nasi Lemak'), _item('o2', 'Teh Tarik')]),
      );
      await _pump(tester, const OrderRoutePage(orderId: 'o2'), server);

      expect(find.byType(BundleDetailsPage), findsOneWidget);
      expect(find.byType(OrderDetailsPage), findsNothing);
    });

    testWidgets('an order alone opens its own details', (tester) async {
      final server = _Server(_bundle([_item('o1', 'Nasi Lemak')]));
      await _pump(tester, const OrderRoutePage(orderId: 'o1'), server);

      expect(find.byType(OrderDetailsPage), findsOneWidget);
      expect(find.byType(BundleDetailsPage), findsNothing);
    });
  });

  testWidgets('a bundle that times out shows why with Try Again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = OrderRepository(
      ApiClient(
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 80));
          return jsonResponse({});
        }),
      ),
    );
    await tester.pumpWidget(
      Provider<OrderRepository>.value(
        value: repository,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const BundleDetailsPage(orderId: 'o1'),
        ),
      ),
    );
    expect(find.text('Order Details'), findsOneWidget);
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const ValueKey('bundle-load-error')), findsOneWidget);
    expect(find.text(ServerMessages.timeout), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    // The same title while loading, on error and once loaded.
    expect(find.text('Order Details'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 90));
  });
}
