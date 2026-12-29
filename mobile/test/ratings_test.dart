import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/presentation/widgets/food_thumbnail.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/domain/order_bundle.dart';
import 'package:savespoon/features/orders/presentation/pages/bundle_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_route_page.dart';
import 'package:savespoon/features/orders/presentation/pages/orders_page.dart';
import 'package:savespoon/features/orders/presentation/widgets/stall_rating_box.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;

String _iso(Duration fromNow) =>
    DateTime.now().add(fromNow).toUtc().toIso8601String();

Map<String, dynamic> _collected(
  String id, {
  String item = 'Nasi Lemak',
  int? rating,
  Duration rateFor = const Duration(days: 2),
  String? checkoutId,
  String status = 'completed',
}) => {
  ...orderJson(
    id: id,
    status: status,
    pickupEnd: DateTime.now().subtract(const Duration(hours: 1)),
  ),
  'itemName': item,
  'listingId': 'l-$id',
  'createdAt': _iso(const Duration(hours: -3)),
  'checkoutId': ?checkoutId,
  'rating': ?rating,
  if (status == 'completed') 'completedAt': _iso(const Duration(hours: -2)),
  if (status == 'completed') 'rateUntil': _iso(rateFor),
};

// A fake server that keeps the orders and answers ratings like the real one:
// every collected order of the visit gets the stars.
class _Server {
  _Server(this.orders, {this.ratingError, this.hold});

  final List<Map<String, dynamic>> orders;
  final String? ratingError;
  // Keeps a rating unanswered until completed.
  final Completer<void>? hold;
  final List<http.Request> requests = [];

  List<int> get ratingsSent => [
    for (final request in requests)
      if (request.method == 'PUT')
        (jsonDecode(request.body) as Map<String, dynamic>)['stars'] as int,
  ];

  List<String> get ratedIds => [
    for (final request in requests)
      if (request.method == 'PUT') request.url.pathSegments[2],
  ];

  Map<String, dynamic> _bundle() => {
    'key': 'v1:c1',
    'stallName': 'Warung Pak Din',
    'checkoutId': orders.first['checkoutId'],
    'totalPrice': orders.fold<num>(
      0,
      (sum, o) => sum + (o['totalPrice'] as num),
    ),
    'orders': orders,
  };

  OrderRepository repository() => OrderRepository(
    ApiClient(
      client: MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        if (request.method == 'PUT' && path.endsWith('/rating')) {
          await hold?.future;
          final error = ratingError;
          if (error != null) {
            return jsonResponse({'code': 'RATING_CLOSED', 'error': error}, 409);
          }
          final stars =
              (jsonDecode(request.body) as Map<String, dynamic>)['stars'];
          for (final order in orders) {
            if (order['status'] == 'completed') order['rating'] = stars;
          }
          return jsonResponse({
            'rating': stars,
            'rateUntil': orders.first['rateUntil'],
          });
        }
        if (path == '/api/orders') {
          return jsonResponse({
            'bundles': [_bundle()],
            'hasMore': false,
          });
        }
        if (path.endsWith('/bundle')) {
          return jsonResponse({'bundle': _bundle()});
        }
        final id = request.url.pathSegments.last;
        return jsonResponse({
          'order': orders.firstWhere((order) => order['_id'] == id),
        });
      }),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  _Server server,
  Widget home, {
  Size size = const Size(800, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: server.repository(),
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openMyOrders(
  WidgetTester tester,
  _Server server, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: OrdersPage()),
      ),
      GoRoute(
        path: AppRoutes.orderDetails,
        builder: (context, state) => OrderRoutePage(
          orderId: state.pathParameters['id']!,
          initial: state.extra,
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: server.repository(),
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final _submit = find.byKey(const ValueKey('rating-submit'));

Future<void> _rate(WidgetTester tester, int star, {Finder? within}) async {
  await tester.tap(_star(star, within: within));
  await tester.pumpAndSettle();
  final submit = within == null
      ? _submit
      : find.descendant(of: within, matching: _submit);
  await tester.tap(submit);
  await tester.pumpAndSettle();
}

Finder _star(int star, {Finder? within}) {
  final finder = find.byKey(ValueKey('rating-star-$star'));
  return within == null
      ? finder
      : find.descendant(of: within, matching: finder);
}

void main() {
  group('Order Details', () {
    testWidgets('pick stars, then Submit: the rating is saved once', (
      tester,
    ) async {
      final server = _Server([_collected('o1')]);
      await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));

      expect(find.text('Rate Your Order'), findsOneWidget);
      expect(find.text('How was Warung Pak Din?'), findsOneWidget);
      expect(
        find.textContaining('then Submit Rating. You can rate until'),
        findsOneWidget,
      );
      // Submit Rating shows from the start, greyed until a star is picked.
      expect(tester.widget<FilledButton>(_submit).onPressed, isNull);

      await tester.tap(_star(2));
      await tester.pumpAndSettle();
      await tester.tap(_star(4));
      await tester.pumpAndSettle();
      expect(
        server.ratingsSent,
        isEmpty,
        reason: 'nothing saved before Submit',
      );
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));

      await tester.tap(_submit);
      await tester.pumpAndSettle();

      expect(server.ratingsSent, [4]);
      expect(server.ratedIds, ['o1']);
      expect(find.text('You rated Warung Pak Din 4 out of 5.'), findsOneWidget);
      expect(find.text('Thanks for your rating.'), findsOneWidget);
      expect(_submit, findsNothing);

      await tester.tap(_star(1), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(server.ratingsSent, [4], reason: 'a rating is final');
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    });

    testWidgets('the stars keep their size while a rating saves', (
      tester,
    ) async {
      final hold = Completer<void>();
      final server = _Server([_collected('o1')], hold: hold);
      await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));
      final row = find.byType(RatingStars);
      final before = tester.getSize(row);

      await tester.tap(_star(3));
      await tester.pumpAndSettle();
      await tester.tap(_submit);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.getSize(row), before);
      }
      hold.complete();
      await tester.pumpAndSettle();
      expect(tester.getSize(row), before);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.star_rounded).first).color,
        AppColors.primary,
      );
    });

    testWidgets('a changing message never shows two copies in the box', (
      tester,
    ) async {
      final server = _Server([_collected('o1')]);
      await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));
      await tester.tap(_star(4));
      await tester.pumpAndSettle();
      final box = find.byKey(const ValueKey('stall-rating-box'));
      final before = tester.getSize(box).height;

      await tester.tap(_submit);
      await tester.pump();
      double tallest = before;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        final height = tester.getSize(box).height;
        if (height > tallest) tallest = height;
      }
      await tester.pumpAndSettle();
      final after = tester.getSize(box).height;
      expect(tallest, lessThanOrEqualTo(before > after ? before : after));
    });

    testWidgets(
      'an order rated before shows its stars, locked, with no Submit',
      (tester) async {
        final server = _Server([_collected('o1', rating: 5)]);
        await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));

        expect(
          find.text('You rated Warung Pak Din 5 out of 5.'),
          findsOneWidget,
        );
        await tester.tap(_star(2), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(_submit, findsNothing);
        expect(server.ratingsSent, isEmpty);
      },
    );

    testWidgets('after 3 days a rating given stays', (tester) async {
      final server = _Server([
        _collected('o1', rating: 3, rateFor: const Duration(hours: -1)),
      ]);
      await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));
      expect(find.text('You rated Warung Pak Din 3 out of 5.'), findsOneWidget);
      expect(find.text('Thanks for your rating.'), findsOneWidget);
    });

    testWidgets('no rating box for an unrated order past its window', (
      tester,
    ) async {
      final server = _Server([
        _collected('o1', rateFor: const Duration(hours: -1)),
      ]);
      await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));
      expect(find.text('Rate Your Order'), findsNothing);
    });

    testWidgets('no rating box before the order is collected', (tester) async {
      for (final status in ['pending', 'confirmed', 'cancelled']) {
        final server = _Server([_collected('o1', status: status)]);
        await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));
        expect(find.text('Rate Your Order'), findsNothing, reason: status);
      }
    });

    testWidgets('a refused rating says why and keeps the stars picked', (
      tester,
    ) async {
      const error = "You've already rated this order.";
      final server = _Server([_collected('o1')], ratingError: error);
      await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));

      await tester.tap(_star(4));
      await tester.pumpAndSettle();
      await tester.tap(_submit);
      await tester.pumpAndSettle();

      expect(find.text("Couldn't save your rating. $error"), findsOneWidget);
      expect(find.text('How was Warung Pak Din?'), findsOneWidget);
      expect(_submit, findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    });

    testWidgets('the box folds in when the order is collected while open', (
      tester,
    ) async {
      final order = _collected('o1', status: 'confirmed')
        ..['pickupEnd'] = _iso(const Duration(hours: 1))
        ..['pickupCode'] = 'K7MQ4P';
      final server = _Server([order]);
      await _pump(tester, server, const OrderDetailsPage(orderId: 'o1'));
      expect(find.text('Rate Your Order'), findsNothing);

      order
        ..['status'] = 'completed'
        ..['completedAt'] = _iso(Duration.zero)
        ..['rateUntil'] = _iso(const Duration(days: 3))
        ..remove('pickupCode');
      final state = tester.state(find.byType(OrderDetailsPage));
      await (state as dynamic).autoRefresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final box = find.byKey(const ValueKey('stall-rating-box'));
      expect(box, findsOneWidget);
      final midway = tester.getSize(box).height;
      await tester.pumpAndSettle();
      expect(tester.getSize(box).height, greaterThanOrEqualTo(midway));
      expect(find.text('Rate Your Order'), findsOneWidget);
    });
  });

  group('Bundle Order Details', () {
    testWidgets('one rating covers the visit, sent for a collected item', (
      tester,
    ) async {
      final server = _Server([
        _collected('o1', checkoutId: 'c1', status: 'cancelled'),
        _collected('o2', item: 'Teh Tarik', checkoutId: 'c1'),
        _collected('o3', item: 'Kuih', checkoutId: 'c1'),
      ]);
      await _pump(tester, server, const BundleDetailsPage(orderId: 'o2'));

      expect(find.text('Rate Your Order'), findsOneWidget);
      await _rate(tester, 5);

      expect(server.ratingsSent, [5]);
      expect(server.ratedIds, ['o2']);
      expect(find.text('You rated Warung Pak Din 5 out of 5.'), findsOneWidget);
      expect(find.text('Rate Your Order'), findsOneWidget);
    });

    test('a bundle reads its rating from any collected item', () {
      final bundle = OrderBundle(
        key: 'k',
        stallName: 'Warung Pak Din',
        totalPrice: 8,
        orders: [
          Order.fromJson(
            _collected('o1', checkoutId: 'c1', status: 'cancelled'),
          ),
          Order.fromJson(
            _collected(
              'o2',
              checkoutId: 'c1',
              rating: 4,
              rateFor: const Duration(days: 1),
            ),
          ),
          Order.fromJson(_collected('o3', checkoutId: 'c1')),
        ],
      );
      expect(bundle.rating, 4);
      expect(bundle.rateOrder?.id, 'o2');
      expect(
        bundle.rateUntil,
        bundle.orders.last.rateUntil,
        reason: 'the latest deadline wins',
      );
    });
  });

  group('My Orders', () {
    testWidgets(
      'the Rate tab opens the stars over the page; Submit closes it',
      (tester) async {
        final server = _Server([_collected('o1')]);
        await _openMyOrders(tester, server);

        await tester.tap(find.byKey(const ValueKey('card-rate')));
        await tester.pumpAndSettle();
        final sheet = find.byKey(const ValueKey('rate-sheet-box'));
        expect(sheet, findsOneWidget);
        // The page stays in view under the sheet.
        expect(find.byType(OrdersPage), findsOneWidget);

        await _rate(tester, 5, within: sheet);
        expect(server.ratingsSent, [5]);
        expect(sheet, findsNothing);
        expect(find.byKey(const ValueKey('card-rate')), findsNothing);
        expect(find.text('5/5'), findsOneWidget);
      },
    );

    testWidgets('the sheet fits its content and shows Submit, greyed until a '
        'star is picked', (tester) async {
      final server = _Server([_collected('o1')]);
      await _openMyOrders(tester, server);
      await tester.tap(find.byKey(const ValueKey('card-rate')));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      expect(tester.getSize(sheet).height, lessThan(1600 / 2));
      final submit = find.descendant(of: sheet, matching: _submit);
      expect(submit, findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      await tester.tap(
        _star(3, within: find.byKey(const ValueKey('rate-sheet-box'))),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      expect(server.ratingsSent, isEmpty);
    });

    testWidgets('a ribbon on the photo asks for stars; the stars replace it', (
      tester,
    ) async {
      final server = _Server([_collected('o1')]);
      await _openMyOrders(tester, server);
      final card = find.byKey(const ValueKey('order-card-o1'));
      final ribbon = find.byKey(const ValueKey('card-rate'));
      final photo = find.descendant(
        of: card,
        matching: find.byType(FoodThumbnail),
      );
      expect(ribbon, findsOneWidget);
      expect(tester.getRect(photo).contains(tester.getCenter(ribbon)), isTrue);
      expect(
        tester.getRect(ribbon).right,
        lessThanOrEqualTo(tester.getRect(photo).right),
      );
      expect(find.byKey(const ValueKey('card-rating-value')), findsNothing);

      await tester.tap(ribbon);
      await tester.pumpAndSettle();
      await _rate(
        tester,
        4,
        within: find.byKey(const ValueKey('rate-sheet-box')),
      );
      expect(ribbon, findsNothing);
      expect(find.byKey(const ValueKey('card-rating-value')), findsOneWidget);
    });

    testWidgets('the Rate tab stays above the photo\'s placeholder icon', (
      tester,
    ) async {
      for (final scale in [1.0, 1.3]) {
        final server = _Server([_collected('o1')]);
        await _openMyOrders(tester, server, textScale: scale);
        final photo = find.descendant(
          of: find.byKey(const ValueKey('order-card-o1')),
          matching: find.byType(FoodThumbnail),
        );
        final placeholder = find.descendant(
          of: photo,
          matching: find.byType(Icon),
        );
        final tab = find.byKey(const ValueKey('card-rate'));
        expect(
          tester.getRect(tab).bottom,
          lessThanOrEqualTo(tester.getRect(placeholder).top),
          reason: 'text scale $scale',
        );
        expect(tester.getRect(tab).top, tester.getRect(photo).top);
      }
    });

    testWidgets('a rated card shows its stars and no Rate tab', (tester) async {
      final server = _Server([
        _collected('o1', rating: 4, rateFor: const Duration(hours: -1)),
      ]);
      await _openMyOrders(tester, server);

      expect(find.text('4/5'), findsOneWidget);
      expect(find.byKey(const ValueKey('card-rate')), findsNothing);
    });

    testWidgets('a bundle card has one rating row for the visit', (
      tester,
    ) async {
      final server = _Server([
        _collected('o1', checkoutId: 'c1'),
        _collected('o2', item: 'Teh Tarik', checkoutId: 'c1'),
      ]);
      await _openMyOrders(tester, server);

      expect(find.byKey(const ValueKey('card-rate')), findsOneWidget);
    });

    testWidgets('cards still to collect have no rating row', (tester) async {
      final server = _Server([_collected('o1', status: 'confirmed')]);
      await _openMyOrders(tester, server);
      expect(find.byKey(const ValueKey('card-rate')), findsNothing);
      expect(find.byKey(const ValueKey('card-rating-value')), findsNothing);
    });
  });

  test('showsStallRating: rated, or still open', () {
    final now = DateTime.now();
    final later = now.add(const Duration(hours: 1));
    final earlier = now.subtract(const Duration(hours: 1));
    expect(showsStallRating(rating: null, rateUntil: later, now: now), isTrue);
    expect(showsStallRating(rating: 3, rateUntil: earlier, now: now), isTrue);
    expect(
      showsStallRating(rating: null, rateUntil: earlier, now: now),
      isFalse,
    );
    expect(showsStallRating(rating: null, rateUntil: null, now: now), isFalse);
  });
}
