// Vendor Home, Sales History, Your Best Sellers and Previously Sold.
// Everything runs against a fake server; nothing reaches the shared database.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/auth/data/auth_repository.dart';
import 'package:savespoon/features/auth/domain/auth_user.dart';
import 'package:savespoon/features/auth/presentation/providers/auth_provider.dart';
import 'package:savespoon/features/home/presentation/pages/home_page.dart';
import 'package:savespoon/features/home/presentation/pages/vendor_home_page.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/presentation/pages/vendor_listing_page.dart';
import 'package:savespoon/features/notifications/data/notification_repository.dart';
import 'package:savespoon/features/notifications/data/push_platform.dart';
import 'package:savespoon/features/notifications/presentation/providers/notifications_controller.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/profile/data/profile_repository.dart';
import 'package:savespoon/features/sales/domain/sales_summary.dart';
import 'package:savespoon/features/sales/presentation/pages/sales_history_page.dart';
import 'package:savespoon/features/sales/presentation/widgets/sales_widgets.dart';
import 'package:savespoon/features/seller_profile/data/vendor_repository.dart';

import 'helpers.dart';

// Like Android 14+: small text grows by [top], and the growth fades out by
// 100 sp.
class _AndroidText extends TextScaler {
  const _AndroidText(this.top);

  final double top;

  @override
  double scale(double fontSize) {
    final fade = ((fontSize - 12) / 88).clamp(0.0, 1.0);
    return fontSize * (top + (1 - top) * fade);
  }

  @override
  double get textScaleFactor => top;
}

const _longName =
    'Muhammad Hafiz Aiman bin Ahmad Zulkarnain Syed Abdul Rahman Al-Haddad '
    'Tengku Ismail Iskandar Shahrin';

Map<String, dynamic> _summary({
  String stallName = 'Warung Pak Din',
  int itemsSold = 0,
  double sales = 0,
  int stockOffered = 0,
  int? soldShare,
  int orders = 0,
  int collected = 0,
  List<Map<String, dynamic>> bestSellers = const [],
}) => {
  'stallName': stallName,
  'itemsSold': itemsSold,
  'sales': sales,
  'stockOffered': stockOffered,
  'soldShare': soldShare,
  'orders': orders,
  'collected': collected,
  'bestSellers': bestSellers,
};

Map<String, dynamic> _seller(String name, int sold, {String? id}) => {
  'itemName': name,
  'sold': sold,
  'sales': sold * 4.5,
  'listingId': id,
};

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

Map<String, dynamic> _listing(String id, String title) => {
  '_id': id,
  'title': title,
  'category': 'Rice',
  'isHalal': true,
  'originalPrice': 8,
  'discountedPrice': 4.5,
  'quantityAvailable': 3,
  'soldCount': 2,
  'pickupStart': _inHours(-1),
  'pickupEnd': _inHours(2),
  'allergens': const <String>[],
  'otherAllergens': const <String>[],
  'status': 'active',
};

// A fake server; `sales` per period query, or a status code to fail with.
class _Server {
  _Server({
    Map<String, Object>? sales,
    this.name = 'Aisyah binti Rahman',
    this.previouslySold,
    this.listings = const [],
  }) : sales = sales ?? {};

  final Map<String, Object> sales;
  final String name;
  final Map<String, dynamic>? previouslySold;
  final List<Map<String, dynamic>> listings;
  final List<String> asked = [];

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    asked.add(request.url.toString().replaceFirst(request.url.origin, ''));
    if (path == '/api/auth/me') {
      return jsonResponse({
        'user': {
          '_id': 'u1',
          'name': name,
          'email': 'vendor@example.com',
          'role': 'vendor',
          'hasVendorProfile': true,
        },
      });
    }
    if (path == '/api/users/me') {
      return jsonResponse({
        'user': {
          '_id': 'u1',
          'name': name,
          'email': 'vendor@example.com',
          'role': 'vendor',
          'vendor': {
            'stallName': 'Warung Pak Din',
            'location': {
              'coordinates': [103.6, 1.5],
            },
          },
        },
      });
    }
    if (path == '/api/vendors/me') {
      return jsonResponse({
        'vendor': {'description': 'Rice and lauk'},
      });
    }
    if (path == '/api/listings/mine/sales') {
      final reply = sales[request.url.queryParameters['period']];
      if (reply is int) {
        return jsonResponse({'error': 'Could not load.'}, reply);
      }
      return jsonResponse(reply ?? _summary());
    }
    if (path == '/api/listings/mine') {
      return jsonResponse({'listings': listings});
    }
    if (path.endsWith('/sales')) {
      final previous = previouslySold;
      if (previous == null) return jsonResponse({'error': 'Nope.'}, 500);
      return jsonResponse({'previouslySold': previous});
    }
    if (path.startsWith('/api/listings/mine/')) {
      return jsonResponse({'listing': listings.first, 'pastSold': 5});
    }
    return jsonResponse({});
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Server server,
  Widget page, {
  Size size = const Size(411, 2400),
  TextScaler textScaler = TextScaler.noScaling,
  NotificationsController? controller,
  bool withProfiles = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final storage = FakeTokenStorage(
    token: 'saved',
    userJson: jsonEncode({
      '_id': 'u1',
      'name': server.name,
      'email': 'vendor@example.com',
      'role': 'vendor',
      'hasVendorProfile': true,
    }),
  );
  final api = ApiClient(
    client: MockClient(server.handle),
    tokenReader: storage.readToken,
  );
  final auth = AuthProvider()
    ..attach(AuthRepository(api: api, storage: storage), FakeGoogleAuth());
  await auth.restoreSession();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        Provider<VendorRepository>.value(value: VendorRepository(api)),
        Provider<ListingRepository>.value(value: ListingRepository(api)),
        if (withProfiles)
          Provider<ProfileRepository>.value(value: ProfileRepository(api)),
        ChangeNotifierProvider<NotificationsController?>.value(
          value: controller,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Scaffold(body: page),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// A label never breaks inside a word: its box is at least as wide as its
// longest word.
void _expectNoBrokenWord(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: finder, matching: find.byType(RichText)).first,
  );
  final text = paragraph.text.toPlainText();
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    final painter = TextPainter(
      text: TextSpan(text: word, style: paragraph.text.style),
      textDirection: TextDirection.ltr,
      textScaler: paragraph.textScaler,
    )..layout();
    expect(
      painter.width,
      lessThanOrEqualTo(paragraph.size.width + 0.5),
      reason: '"$word" of "$text" is broken',
    );
    painter.dispose();
  }
}

// Figures grow with the text instead of being scaled down to fit.
void _expectNotShrunk(WidgetTester tester, Finder finder) {
  expect(
    find.ancestor(of: finder, matching: find.byType(FittedBox)),
    findsNothing,
  );
}

String _figure(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

_Server _busyStall() => _Server(
  sales: {
    'today': _summary(itemsSold: 7, sales: 31.5, orders: 4, collected: 1),
    '30d': _summary(
      itemsSold: 214,
      sales: 963.5,
      stockOffered: 260,
      soldShare: 82,
      bestSellers: [
        _seller('Nasi Campur Set', 72, id: 'l1'),
        _seller('Mee Goreng Mamak', 54),
        _seller('Ayam Goreng Rice', 41, id: 'l3'),
        _seller('Kuih Box', 20, id: 'l4'),
      ],
    ),
    '7d': _summary(
      itemsSold: 60,
      sales: 270,
      stockOffered: 80,
      soldShare: 75,
      orders: 30,
      bestSellers: [
        for (var i = 1; i <= 5; i++) _seller('Item $i', 20 - i, id: 'l$i'),
      ],
    ),
  },
);

class _PushStream extends NoPush {
  _PushStream(this.controller);

  final StreamController<PushMessage> controller;

  @override
  Stream<PushMessage> get received => controller.stream;
}

Future<StreamController<PushMessage>> _withPushes(
  WidgetTester tester,
  _Server server, {
  Widget page = const VendorHomePage(),
}) async {
  final pushes = StreamController<PushMessage>.broadcast();
  addTearDown(pushes.close);
  final api = ApiClient(
    client: MockClient((_) async => jsonResponse({'count': 0})),
  );
  final controller = NotificationsController(
    platform: _PushStream(pushes),
    repository: NotificationRepository(api),
    orders: OrderRepository(api),
  );
  addTearDown(controller.dispose);
  await controller.signedIn('vendor');
  await _pump(tester, server, page, controller: controller);
  return pushes;
}

// The parts of a figure that are rolling now, as (old, new) pairs.
List<(String?, String?)> _rollingDigits(
  WidgetTester tester,
  String key, {
  bool rising = true,
}) {
  final figure = find.ancestor(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(RollingFigure),
  );
  final slots = find.descendant(of: figure, matching: find.byType(ClipRect));
  return [
    for (final slot in tester.widgetList<ClipRect>(slots))
      () {
        final texts = [
          for (final moving in tester.widgetList<FractionalTranslation>(
            find.descendant(
              of: find.byWidget(slot),
              matching: find.byType(FractionalTranslation),
            ),
          ))
            (
              moving.translation.dy,
              tester
                  .widget<Text>(
                    find.descendant(
                      of: find.byWidget(moving),
                      matching: find.byType(Text),
                    ),
                  )
                  .data!,
            ),
        ];
        String? old;
        String? fresh;
        for (final (dy, text) in texts) {
          final incoming = rising ? dy > 0 : dy < 0;
          if (incoming) {
            fresh = text;
          } else {
            old = text;
          }
        }
        return (old, fresh);
      }(),
  ];
}

// How far the incoming part of a roll still is from its place.
double _newDigitOffset(WidgetTester tester, String key) {
  final figure = find.ancestor(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(RollingFigure),
  );
  final moving = tester
      .widgetList<FractionalTranslation>(
        find.descendant(
          of: figure,
          matching: find.byType(FractionalTranslation),
        ),
      )
      .toList();
  return moving.last.translation.dy;
}

void main() {
  group('Vendor Home', () {
    testWidgets('HomePage shows Vendor Home for vendors', (tester) async {
      await _pump(tester, _busyStall(), const HomePage());
      expect(find.byType(VendorHomePage), findsOneWidget);
    });

    testWidgets('welcomes the vendor by first name, with the stall name', (
      tester,
    ) async {
      await _pump(tester, _Server(name: _longName), const VendorHomePage());

      final welcome = tester.widget<Text>(
        find.byKey(const ValueKey('welcome')),
      );
      expect(welcome.textSpan!.toPlainText(), 'Welcome back, Muhammad');
      expect(welcome.maxLines, isNull);
      expect(find.text('Warung Pak Din'), findsOneWidget);
      expect(find.textContaining('Al-Haddad'), findsNothing);
    });

    testWidgets('shows the stall\'s own rating under its name', (tester) async {
      await _pump(
        tester,
        _Server(
          sales: {
            'today': {..._summary(), 'ratingAverage': 4.6, 'ratingCount': 12},
            '30d': _summary(),
          },
        ),
        const VendorHomePage(),
      );
      expect(find.textContaining('4.6 · 12 ratings'), findsOneWidget);
    });

    testWidgets('a stall with few or no ratings says so', (tester) async {
      await _pump(
        tester,
        _Server(sales: {'today': _summary(), '30d': _summary()}),
        const VendorHomePage(),
      );
      expect(find.textContaining('No ratings yet'), findsOneWidget);
    });

    testWidgets("shows today's figures, the last 30 days and best sellers", (
      tester,
    ) async {
      final server = _busyStall();
      await _pump(tester, server, const VendorHomePage());

      expect(
        server.asked,
        containsAll([
          '/api/listings/mine/sales?period=today',
          '/api/listings/mine/sales?period=30d',
        ]),
      );
      expect(_figure(tester, 'figure-sales'), 'RM 31.50');
      expect(_figure(tester, 'figure-items-sold'), '7');
      expect(_figure(tester, 'figure-orders'), '4');
      expect(_figure(tester, 'figure-collected'), '1');
      expect(find.text('Total Orders'), findsOneWidget);
      expect(find.text('Includes orders not yet collected.'), findsOneWidget);
      expect(_figure(tester, 'month-sales'), 'RM 963.50');
      expect(_figure(tester, 'month-items-sold'), '214');
      expect(_figure(tester, 'month-sold-share'), '82%');
      // Top 3 only on Home.
      expect(find.text('Nasi Campur Set'), findsOneWidget);
      expect(find.text('Sold 41'), findsOneWidget);
      expect(find.text('Kuih Box'), findsNothing);
    });

    testWidgets('quick actions and links open their pages', (tester) async {
      final opened = <String>[];
      await _pump(
        tester,
        _busyStall(),
        VendorHomePage(
          onOpenOrders: (_) => opened.add('orders'),
          onOpenSalesHistory: (_, period) async =>
              opened.add('history ${period.query}'),
          onOpenListing: (_, id) async => opened.add('listing $id'),
          onScanPickup: (_) async => opened.add('scan'),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('todays-orders')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sales-history')));
      await tester.pumpAndSettle();
      // View All shows every best seller of the 30 days in Sales History.
      await tester.tap(find.byKey(const ValueKey('best-sellers-view-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('best-seller-1')));
      await tester.pumpAndSettle();
      // A deleted item has nothing to open.
      await tester.tap(find.byKey(const ValueKey('best-seller-2')));
      await tester.pumpAndSettle();

      // Scan QR is the third quick action, opening the scanner.
      await tester.tap(find.byKey(const ValueKey('home-scan-qr')));
      await tester.pumpAndSettle();

      expect(opened, [
        'orders',
        'history today',
        'history 30d',
        'listing l1',
        'scan',
      ]);
      expect(find.text('Scan QR'), findsOneWidget);
    });

    testWidgets("Today's Orders fades the page out, then switches tabs", (
      tester,
    ) async {
      final opened = <String>[];
      await _pump(
        tester,
        _busyStall(),
        VendorHomePage(onOpenOrders: (_) => opened.add('orders')),
      );

      await tester.tap(find.byKey(const ValueKey('todays-orders')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(find.byType(TabFadeThrough), findsOneWidget);
      expect(opened, isEmpty, reason: 'still covering the page');

      await tester.pump(TabFadeThrough.fadeIn);
      expect(opened, ['orders']);
      await tester.pumpAndSettle();
      expect(find.byType(TabFadeThrough), findsNothing);
      // Taps can't land on the page while it fades.
      expect(opened, ['orders']);
    });

    testWidgets("Today's Orders switches at once when animations are off", (
      tester,
    ) async {
      final opened = <String>[];
      await _pump(
        tester,
        _busyStall(),
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: VendorHomePage(onOpenOrders: (_) => opened.add('orders')),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('todays-orders')));
      await tester.pump();
      expect(opened, ['orders']);
      expect(find.byType(TabFadeThrough), findsNothing);
    });

    testWidgets('a stall with no sales yet says so', (tester) async {
      await _pump(tester, _Server(), const VendorHomePage());

      expect(_figure(tester, 'figure-sales'), 'RM 0.00');
      expect(_figure(tester, 'month-sold-share'), '-');
      expect(find.byKey(const ValueKey('best-sellers-empty')), findsOneWidget);
    });

    testWidgets('a failed load shows Try Again, which loads the figures', (
      tester,
    ) async {
      final server = _Server(sales: {'today': 500});
      await _pump(tester, server, const VendorHomePage());

      expect(find.text('Could not load.'), findsOneWidget);
      expect(find.text("Couldn't load your sales"), findsOneWidget);
      // No empty stall-name and rating lines are left under the welcome.
      expect(find.byKey(const ValueKey('stall-name')), findsNothing);
      expect(find.byKey(const ValueKey('vendor-home-rating')), findsNothing);
      // The shortcuts still work while the figures are missing.
      expect(find.byKey(const ValueKey('todays-orders')), findsOneWidget);

      server.sales['today'] = _summary(itemsSold: 3);
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-items-sold'), '3');
    });

    testWidgets('a failed load keeps the stall name under the welcome', (
      tester,
    ) async {
      await _pump(
        tester,
        _Server(sales: {'today': 500}),
        const VendorHomePage(),
        withProfiles: true,
      );
      expect(find.text("Couldn't load your sales"), findsOneWidget);
      expect(find.text('Warung Pak Din'), findsOneWidget);
      expect(find.byKey(const ValueKey('vendor-home-rating')), findsNothing);
    });

    testWidgets('a failed load never shows another account\'s stall name', (
      tester,
    ) async {
      final server = _Server();
      final api = ApiClient(client: MockClient(server.handle));
      final auth = AuthProvider()
        ..attach(
          AuthRepository(api: api, storage: FakeTokenStorage()),
          FakeGoogleAuth(),
        );
      final listings = ListingRepository(api);
      Future<void> open(String id) async {
        await auth.updateUser(
          AuthUser(
            id: id,
            name: 'Aisyah',
            email: '$id@example.com',
            role: 'vendor',
            hasVendorProfile: true,
          ),
        );
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              Provider<ListingRepository>.value(value: listings),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(body: VendorHomePage(key: UniqueKey())),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open('u1');
      expect(find.text('Warung Pak Din'), findsOneWidget);

      server.sales['today'] = 500;
      await open('u1');
      expect(find.text("Couldn't load your sales"), findsOneWidget);
      expect(find.text('Warung Pak Din'), findsOneWidget);

      await open('u2');
      expect(find.text("Couldn't load your sales"), findsOneWidget);
      expect(find.text('Warung Pak Din'), findsNothing);
    });

    testWidgets('an ended session closes Sales History instead of offering '
        'Try Again', (tester) async {
      tester.view.physicalSize = const Size(411, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = _Server(sales: {'today': 401});
      final storage = FakeTokenStorage(
        token: 'saved',
        userJson: jsonEncode({
          '_id': 'u1',
          'name': server.name,
          'email': 'vendor@example.com',
          'role': 'vendor',
          'hasVendorProfile': true,
        }),
      );
      final auth = AuthProvider();
      final api = ApiClient(
        client: MockClient(server.handle),
        tokenReader: storage.readToken,
        onUnauthorized: auth.handleSessionExpired,
      );
      auth.attach(AuthRepository(api: api, storage: storage), FakeGoogleAuth());
      await auth.restoreSession();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            Provider<ListingRepository>.value(value: ListingRepository(api)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SalesHistoryPage(),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(SalesHistoryPage), findsNothing);
      expect(find.text('Try Again'), findsNothing);
    });

    testWidgets('pulling down refreshes the figures', (tester) async {
      final server = _busyStall();
      await _pump(tester, server, const VendorHomePage());

      server.sales['today'] = _summary(itemsSold: 9);
      // A slow pull, as a finger does; a fast fling only scrolls.
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Quick Actions')),
      );
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-items-sold'), '9');
    });
  });

  group('Vendor Home live figures', () {
    Future<void> settleReload(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    testWidgets('a new order push rolls the figures up', (tester) async {
      final server = _busyStall();
      final pushes = await _withPushes(tester, server);
      final loads = server.asked.length;

      server.sales['today'] = _summary(
        itemsSold: 27,
        sales: 121.5,
        orders: 5,
        collected: 1,
      );
      pushes.add(
        const PushMessage(data: {'type': 'new_order', 'orderId': 'o2'}),
      );
      await settleReload(tester);
      expect(server.asked.length, loads + 2);

      await tester.pump(RollingFigure.duration ~/ 3);
      expect(_figure(tester, 'figure-items-sold'), '27');
      expect(_rollingDigits(tester, 'figure-items-sold'), [('7', '27')]);
      expect(_rollingDigits(tester, 'figure-orders'), [('4', '5')]);
      expect(
        _newDigitOffset(tester, 'figure-orders'),
        greaterThan(0),
        reason: 'a higher figure comes up from below',
      );

      await tester.pumpAndSettle();
      expect(_rollingDigits(tester, 'figure-items-sold'), isEmpty);
      expect(_figure(tester, 'figure-items-sold'), '27');
      expect(_figure(tester, 'figure-sales'), 'RM 121.50');
      expect(_figure(tester, 'figure-orders'), '5');
    });

    testWidgets('the shared start such as RM stays put while the rest rolls', (
      tester,
    ) async {
      final server = _busyStall();
      final pushes = await _withPushes(tester, server);

      server.sales['today'] = _summary(itemsSold: 8, sales: 36.5, orders: 5);
      pushes.add(
        const PushMessage(data: {'type': 'new_order', 'orderId': 'o2'}),
      );
      await settleReload(tester);
      await tester.pump(RollingFigure.duration ~/ 3);
      // RM 31.50 -> RM 36.50: "RM 3" stays, the rest rolls.
      expect(_rollingDigits(tester, 'figure-sales'), [('1.50', '6.50')]);
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.byKey(const ValueKey('figure-sales')),
            matching: find.byType(RollingFigure),
          ),
          matching: find.text('RM 3'),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-sales'), 'RM 36.50');
    });

    testWidgets('a cancel push rolls the figures back down', (tester) async {
      final server = _busyStall();
      final pushes = await _withPushes(tester, server);

      server.sales['today'] = _summary(itemsSold: 5, sales: 22.5, orders: 3);
      pushes.add(
        const PushMessage(data: {'type': 'order_cancelled', 'orderId': 'o1'}),
      );
      await settleReload(tester);
      await tester.pump(RollingFigure.duration ~/ 3);
      expect(_figure(tester, 'figure-orders'), '3');
      expect(_rollingDigits(tester, 'figure-orders', rising: false), [
        ('4', '3'),
      ]);
      expect(
        _newDigitOffset(tester, 'figure-orders'),
        lessThan(0),
        reason: 'a lower figure comes down from above',
      );

      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-items-sold'), '5');
      expect(_figure(tester, 'figure-sales'), 'RM 22.50');
      expect(_figure(tester, 'figure-orders'), '3');
    });

    testWidgets('the silent stall orders push reloads too', (tester) async {
      final server = _busyStall();
      final pushes = await _withPushes(tester, server);
      final loads = server.asked.length;

      pushes.add(const PushMessage(data: {'type': 'stall_orders_changed'}));
      await tester.pumpAndSettle();
      expect(server.asked.length, loads + 2);

      pushes.add(const PushMessage(data: {'type': 'stock_low'}));
      await tester.pumpAndSettle();
      expect(
        server.asked.length,
        loads + 2,
        reason: 'other pushes change nothing',
      );
    });

    testWidgets('coming back to Home rolls to figures changed meanwhile', (
      tester,
    ) async {
      final server = _busyStall();
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await _pump(
        tester,
        server,
        ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
          child: const VendorHomePage(),
        ),
      );

      // Another tab is open while an order is cancelled there.
      shown.value = false;
      await tester.pumpAndSettle();
      server.sales['today'] = _summary(itemsSold: 5, sales: 22.5, orders: 3);

      shown.value = true;
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      await tester.pump(RollingFigure.duration ~/ 3);
      expect(_rollingDigits(tester, 'figure-orders', rising: false), [
        ('4', '3'),
      ]);
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-items-sold'), '5');
      expect(_figure(tester, 'figure-orders'), '3');
    });

    testWidgets('figures change at once when animations are off', (
      tester,
    ) async {
      final server = _busyStall();
      final pushes = await _withPushes(tester, server);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();

      server.sales['today'] = _summary(itemsSold: 27);
      pushes.add(
        const PushMessage(data: {'type': 'new_order', 'orderId': 'o2'}),
      );
      await settleReload(tester);
      await tester.pump();
      expect(_figure(tester, 'figure-items-sold'), '27');
    });
  });

  group('Sales History', () {
    testWidgets('can open on 30 Days', (tester) async {
      final server = _busyStall();
      await _pump(
        tester,
        server,
        const SalesHistoryPage(initialPeriod: SalesPeriod.month),
      );
      expect(server.asked.last, '/api/listings/mine/sales?period=30d');
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('period-30d')))
            .selected,
        isTrue,
      );
    });

    testWidgets('big sales read RM 1.2M', (tester) async {
      final server = _Server(sales: {'today': _summary(sales: 1234567.89)});
      await _pump(tester, server, const SalesHistoryPage());
      expect(_figure(tester, 'figure-sales'), 'RM 1.2M');
    });

    testWidgets('switches between Today, 7 Days and 30 Days', (tester) async {
      final server = _busyStall();
      await _pump(tester, server, const SalesHistoryPage());

      expect(_figure(tester, 'figure-items-sold'), '7');
      expect(find.text('Nothing sold in this period yet.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('period-7d')));
      await tester.pumpAndSettle();
      expect(server.asked.last, '/api/listings/mine/sales?period=7d');
      expect(_figure(tester, 'figure-orders'), '30');
      expect(
        find.text('75% of the 80 items you offered sold.'),
        findsOneWidget,
      );
      // Most Popular shows 5.
      expect(find.text('Item 5'), findsOneWidget);
      expect(find.text('Last 7 days'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('period-30d')));
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-items-sold'), '214');
      expect(find.text('Kuih Box'), findsOneWidget);
    });

    testWidgets('switching periods rolls the totals to the new figures', (
      tester,
    ) async {
      await _pump(tester, _busyStall(), const SalesHistoryPage());
      expect(_figure(tester, 'figure-items-sold'), '7');

      await tester.tap(find.byKey(const ValueKey('period-7d')));
      await tester.pump();
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason: 'the last figures stay while the period loads',
      );

      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      await tester.pump(RollingFigure.duration ~/ 3);
      expect(_figure(tester, 'figure-items-sold'), '60');
      expect(_rollingDigits(tester, 'figure-items-sold'), [('7', '60')]);
      await tester.pumpAndSettle();
      expect(_rollingDigits(tester, 'figure-items-sold'), isEmpty);
      expect(
        find.text('75% of the 80 items you offered sold.'),
        findsOneWidget,
      );

      // From thousands back to hundreds: RM stays, the digits roll.
      await tester.tap(find.byKey(const ValueKey('period-30d')));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-sales'), 'RM 963.50');
      await tester.tap(find.byKey(const ValueKey('period-today')));
      await tester.pump();
      await tester.pump(RollingFigure.duration ~/ 3);
      expect(_figure(tester, 'figure-sales'), 'RM 31.50');
      expect(_rollingDigits(tester, 'figure-sales', rising: false), [
        ('963.50', '31.50'),
      ]);
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-items-sold'), '7');
      expect(find.text('Nothing was on sale in this period.'), findsOneWidget);
    });

    testWidgets(
      'Most Popular fades out, then resizes as the new items fade in',
      (tester) async {
        await _pump(tester, _busyStall(), const SalesHistoryPage());
        final card = find.byKey(const ValueKey('best-sellers'));
        final before = tester.getSize(card).height;

        await tester.tap(find.byKey(const ValueKey('period-7d')));
        for (var i = 0; i < 5; i++) {
          await tester.pump();
        }
        await tester.pump(SwapSection.fadeOut ~/ 2);
        expect(find.text('Nothing sold in this period yet.'), findsOneWidget);
        expect(find.text('Item 1'), findsNothing, reason: 'never both at once');
        expect(
          tester.getSize(card).height,
          before,
          reason: 'the old content fades where it is',
        );

        await tester.pump(SwapSection.fadeOut);
        await tester.pump(SwapSection.fadeIn ~/ 2);
        expect(find.text('Nothing sold in this period yet.'), findsNothing);
        expect(find.text('Item 1'), findsOneWidget);
        final growing = tester.getSize(card).height;

        await tester.pumpAndSettle();
        final after = tester.getSize(card).height;
        expect(growing, greaterThan(before), reason: 'no collapse first');
        expect(growing, lessThan(after));
        expect(find.text('Item 5'), findsOneWidget);
      },
    );

    testWidgets('a new order push rolls the period shown to new figures', (
      tester,
    ) async {
      final server = _busyStall();
      final pushes = await _withPushes(
        tester,
        server,
        page: const SalesHistoryPage(),
      );
      final loads = server.asked.length;

      server.sales['today'] = _summary(itemsSold: 8, sales: 36, orders: 5);
      pushes.add(
        const PushMessage(data: {'type': 'new_order', 'orderId': 'o2'}),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(server.asked.length, loads + 1);
      expect(server.asked.last, '/api/listings/mine/sales?period=today');
      await tester.pump(RollingFigure.duration ~/ 3);
      expect(_rollingDigits(tester, 'figure-orders'), [('4', '5')]);
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-items-sold'), '8');
    });

    testWidgets('the caption and the share line roll with the period', (
      tester,
    ) async {
      await _pump(tester, _busyStall(), const SalesHistoryPage());
      await tester.tap(find.byKey(const ValueKey('period-7d')));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      await tester.pump(RollingFigure.duration ~/ 3);
      Iterable<double> movingOffsets(String text) => tester
          .widgetList<FractionalTranslation>(
            find.ancestor(
              of: find.text(text),
              matching: find.byType(FractionalTranslation),
            ),
          )
          .map((moving) => moving.translation.dy)
          .where((dy) => dy != 0);
      expect(
        movingOffsets('75% of the 80 items you offered sold.').single,
        greaterThan(0),
        reason: 'a longer period rolls up from below',
      );
      expect(
        movingOffsets('Nothing was on sale in this period.').single,
        lessThan(0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(movingOffsets('Last 7 days'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('period-today')));
      await tester.pump();
      await tester.pump(RollingFigure.duration ~/ 3);
      expect(
        movingOffsets('Last 7 days').single,
        greaterThan(0),
        reason: 'a shorter period rolls down, the old caption leaving below',
      );
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsWidgets);
    });

    testWidgets('opens a popular item that still exists', (tester) async {
      final opened = <String>[];
      await _pump(
        tester,
        _busyStall(),
        SalesHistoryPage(onOpenListing: (_, id) async => opened.add(id)),
      );
      await tester.tap(find.byKey(const ValueKey('period-30d')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('best-seller-3')));
      await tester.pumpAndSettle();
      expect(opened, ['l3']);
    });

    testWidgets('every popular row looks tappable; a gone item says so', (
      tester,
    ) async {
      final opened = <String>[];
      await _pump(
        tester,
        _busyStall(),
        SalesHistoryPage(onOpenListing: (_, id) async => opened.add(id)),
      );
      await tester.tap(find.byKey(const ValueKey('period-30d')));
      await tester.pumpAndSettle();
      for (var rank = 1; rank <= 4; rank++) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('best-seller-$rank')),
            matching: find.byIcon(Icons.chevron_right),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(const ValueKey('best-seller-2')));
      await tester.pump();
      expect(find.text('This item is no longer listed.'), findsOneWidget);
      expect(opened, isEmpty);
    });

    testWidgets('a failed period shows Try Again', (tester) async {
      final server = _Server(sales: {'today': 500});
      await _pump(tester, server, const SalesHistoryPage());
      expect(find.text('Could not load.'), findsOneWidget);

      server.sales['today'] = _summary(orders: 2);
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(_figure(tester, 'figure-orders'), '2');
    });
  });

  group('Previously Sold', () {
    testWidgets('the listing page shows Previously Sold averages', (
      tester,
    ) async {
      final server = _Server(
        listings: [_listing('l1', 'Nasi Lemak')],
        previouslySold: {
          'rounds': 3,
          'averageSold': 7.3,
          'averageOffered': 10,
          'soldShare': 73,
        },
      );
      await _pump(
        tester,
        server,
        VendorListingPage(listingId: 'l1', onRelist: (_, _) async => null),
        // As in vendor_listing_test: the Stock row needs a wide test screen.
        size: const Size(1200, 2400),
      );

      expect(find.text('Previously Sold'), findsOneWidget);
      expect(find.text("7 to 8 sold each time it's listed"), findsOneWidget);
      expect(
        find.text('You usually put up about 10 items, and 73% of them sold.'),
        findsOneWidget,
      );
      // The source sits in an info bubble beside the headline.
      final info = tester.widget<Tooltip>(
        find.byKey(const ValueKey('previously-sold-info')),
      );
      expect(
        info.message,
        'Based on the last 3 times you listed this item (or one with the same '
        'name) in the past 30 days.',
      );
      expect(info.triggerMode, TooltipTriggerMode.tap);
      // At the right of the Previously Sold heading, level with it.
      final bubble = tester.getCenter(
        find.byKey(const ValueKey('previously-sold-info')),
      );
      final heading = tester.getCenter(find.text('Previously Sold'));
      expect(bubble.dy, moreOrLessEquals(heading.dy, epsilon: 1));
      expect(
        bubble.dx,
        greaterThan(tester.getRect(find.text('Previously Sold')).right),
      );
      expect(
        find.textContaining(RegExp(r'\bround', caseSensitive: false)),
        findsNothing,
        reason: 'no "round" wording',
      );
    });

    testWidgets('the bubble stays short with an 80-character name', (
      tester,
    ) async {
      final longTitle = ('Nasi Lemak Ayam Goreng ' * 4).substring(0, 80);
      expect(longTitle.length, 80, reason: 'the longest name allowed');
      final server = _Server(
        listings: [_listing('l1', longTitle)],
        previouslySold: {
          'rounds': 1,
          'averageSold': 4,
          'averageOffered': 5,
          'soldShare': 80,
        },
      );
      await _pump(
        tester,
        server,
        VendorListingPage(listingId: 'l1', onRelist: (_, _) async => null),
        size: const Size(1200, 2400),
      );
      final info = tester.widget<Tooltip>(
        find.byKey(const ValueKey('previously-sold-info')),
      );
      expect(
        info.message,
        'Based on the last time you listed this item (or one with the same '
        'name) in the past 30 days.',
      );
      expect(info.message, isNot(contains('Ayam Goreng')));
    });

    testWidgets('Previously Sold shows a range when an average is not whole', (
      tester,
    ) async {
      for (final (sold, offered, share, headline, detail) in [
        (
          5.5,
          6.0,
          92,
          "5 to 6 sold each time it's listed",
          'You usually put up about 6 items, and 92% of them sold.',
        ),
        (
          6.0,
          6.5,
          92,
          "About 6 sold each time it's listed",
          'You usually put up 6 to 7 items, and 92% of them sold.',
        ),
        (
          1.0,
          1.0,
          100,
          "About 1 sold each time it's listed",
          'You usually put up about 1 item, and 100% of them sold.',
        ),
        (
          0.1,
          10.0,
          0,
          "Less than 1 sold each time it's listed",
          'You usually put up about 10 items, and less than 1% of them sold.',
        ),
        (
          1.5,
          1.5,
          null,
          "1 to 2 sold each time it's listed",
          'You usually put up 1 to 2 items.',
        ),
      ]) {
        final server = _Server(
          listings: [_listing('l1', 'Nasi Lemak')],
          previouslySold: {
            'rounds': 2,
            'averageSold': sold,
            'averageOffered': offered,
            'soldShare': share,
          },
        );
        await _pump(
          tester,
          server,
          VendorListingPage(
            key: ValueKey(sold),
            listingId: 'l1',
            onRelist: (_, _) async => null,
          ),
          size: const Size(1200, 2400),
        );
        expect(find.text(headline), findsOneWidget);
        expect(find.text(detail), findsOneWidget);
      }
    });

    testWidgets('Previously Sold reads well for tiny and zero sales', (
      tester,
    ) async {
      for (final (average, text) in [
        (0.4, "Less than 1 sold each time it's listed"),
        (0.0, 'None sold the 1 other time it was listed'),
      ]) {
        final server = _Server(
          listings: [_listing('l1', 'Nasi Lemak')],
          previouslySold: {
            'rounds': 1,
            'averageSold': average,
            'averageOffered': 5,
            'soldShare': (average / 5 * 100).round(),
          },
        );
        await _pump(
          tester,
          server,
          VendorListingPage(
            key: ValueKey(average),
            listingId: 'l1',
            onRelist: (_, _) async => null,
          ),
          size: const Size(1200, 2400),
        );
        expect(find.text(text), findsOneWidget);
      }
    });

    testWidgets('the listing page says when an item has not sold before', (
      tester,
    ) async {
      final server = _Server(
        listings: [_listing('l1', 'Nasi Lemak')],
        previouslySold: {'rounds': 0, 'averageSold': 0, 'averageOffered': 0},
      );
      await _pump(
        tester,
        server,
        VendorListingPage(listingId: 'l1', onRelist: (_, _) async => null),
        // As in vendor_listing_test: the Stock row needs a wide test screen.
        size: const Size(1200, 2400),
      );
      expect(
        find.byKey(const ValueKey('previously-sold-none')),
        findsOneWidget,
      );
    });

    testWidgets('the listing page still works if Previously Sold fails', (
      tester,
    ) async {
      final server = _Server(listings: [_listing('l1', 'Nasi Lemak')]);
      await _pump(
        tester,
        server,
        VendorListingPage(listingId: 'l1', onRelist: (_, _) async => null),
        // As in vendor_listing_test: the Stock row needs a wide test screen.
        size: const Size(1200, 2400),
      );
      expect(find.text('Previously Sold'), findsNothing);
      expect(find.byKey(const ValueKey('total-sold')), findsOneWidget);
    });
  });

  test('sales money is compact from a thousand up, like Order Details', () {
    expect(salesMoneyLabel(0), 'RM 0.00');
    expect(salesMoneyLabel(999.5), 'RM 999.50');
    expect(salesMoneyLabel(1000), 'RM 1k');
    expect(salesMoneyLabel(1250), 'RM 1.3k');
    expect(salesMoneyLabel(100604.5), 'RM 101k');
    expect(salesMoneyLabel(999960), 'RM 1M');
    expect(salesMoneyLabel(3000000), 'RM 3M');
    expect(salesMoneyLabel(1234567.89), 'RM 1.2M');
    expect(salesMoneyLabel(1.5e9), 'RM 1.5B');
  });

  test('first names', () {
    expect(firstNameOf('  Aisyah   binti Rahman '), 'Aisyah');
    expect(firstNameOf('Siti'), 'Siti');
  });

  group('no overflow', () {
    final bigStall = _Server(
      name: _longName,
      sales: {
        'today': _summary(
          stallName:
              'Warung Nasi Campur dan Lauk-Pauk Pak Din Cawangan Kolej '
              'Tun Dr Ismail UTM',
          itemsSold: 9999,
          sales: 123456.78,
          orders: 9999,
          collected: 9999,
        ),
        '30d': _summary(
          itemsSold: 99999,
          sales: 1234567.89,
          soldShare: 100,
          bestSellers: [
            _seller(
              'Nasi Lemak Ayam Goreng Berempah dengan Sambal Sotong dan '
              'Telur Mata',
              9999,
              id: 'l1',
            ),
            _seller('Mee Goreng', 999),
            _seller('Kuih', 99, id: 'l3'),
          ],
        ),
      },
    );
    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        testWidgets('Vendor Home at $width x $scale', (tester) async {
          await _pump(
            tester,
            bigStall,
            const VendorHomePage(),
            size: Size(width, 3000),
            textScaler: _AndroidText(scale),
          );
          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('best-sellers')), findsOneWidget);
          // The test font is about twice as wide as the phone's, so words
          // are checked where the large-text layout gives them the room.
          final labelled = find
              .byKey(const ValueKey('quick-actions-labelled'))
              .evaluate()
              .isNotEmpty;
          if (scale == 1.5) {
            if (labelled) {
              for (final label in [
                "Today's Orders",
                'Sales History',
                'Scan QR',
              ]) {
                _expectNoBrokenWord(tester, find.text(label));
              }
            }
            _expectNoBrokenWord(tester, find.byKey(const ValueKey('welcome')));
          }
          // The three actions share one line as tiles, or each fills its
          // own row.
          final rects = [
            for (final key in [
              'todays-orders',
              'sales-history',
              'home-scan-qr',
            ])
              tester.getRect(find.byKey(ValueKey(key))),
          ];
          if (labelled) {
            expect({for (final r in rects) r.top}, hasLength(1));
          } else {
            expect({for (final r in rects) r.left}, hasLength(1));
            expect({for (final r in rects) r.width}, hasLength(1));
            for (final label in [
              "Today's Orders",
              'Sales History',
              'Scan QR',
            ]) {
              expect(find.text(label), findsOneWidget);
            }
          }
          _expectNotShrunk(tester, find.byKey(const ValueKey('figure-sales')));
          _expectNotShrunk(tester, find.byKey(const ValueKey('month-sales')));
        });

        testWidgets('Sales History at $width x $scale', (tester) async {
          await _pump(
            tester,
            bigStall,
            const SalesHistoryPage(),
            size: Size(width, 3000),
            textScaler: _AndroidText(scale),
          );
          // One line that scrolls sideways.
          final tops = {
            for (final period in ['today', '7d', '30d'])
              tester.getRect(find.byKey(ValueKey('period-$period'))).top,
          };
          expect(tops, hasLength(1));
          await tester.ensureVisible(find.byKey(const ValueKey('period-30d')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('period-30d')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (scale == 1.5) {
            for (final label in ['Items Sold', 'Total Orders', 'Collected']) {
              _expectNoBrokenWord(tester, find.text(label));
            }
          }
          _expectNotShrunk(tester, find.byKey(const ValueKey('figure-sales')));
        });
      }
    }
  });
}
