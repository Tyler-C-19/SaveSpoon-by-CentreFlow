import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter_android/google_maps_flutter_android.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/listing.dart';
import 'package:savespoon/features/listings/presentation/pages/customer_home_page.dart';
import 'package:savespoon/features/listings/presentation/providers/listing_changes.dart';
import 'package:savespoon/features/listings/presentation/widgets/favourite_button.dart';
import 'package:savespoon/features/listings/presentation/widgets/listing_card.dart';
import 'package:savespoon/features/listings/presentation/widgets/listing_image.dart';
import 'package:savespoon/features/listings/presentation/widgets/quick_add_button.dart';
import 'package:savespoon/features/listings/presentation/widgets/running_out_strip.dart';
import 'package:savespoon/features/listings/presentation/widgets/for_you_info_sheet.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/profile/data/profile_repository.dart';
import 'package:savespoon/features/auth/presentation/widgets/terms_links.dart';
import 'package:savespoon/features/profile/presentation/pages/food_prefs_page.dart';
import 'package:savespoon/features/seller_profile/domain/geo_point.dart';

import 'helpers.dart';

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

Map<String, dynamic> _listing({
  String id = 'l1',
  String title = 'Nasi Lemak',
  int stock = 10,
  String status = 'active',
  int endsInHours = 3,
  String? createdAt,
}) => {
  '_id': id,
  'createdAt': ?createdAt,
  'title': title,
  'category': 'Rice',
  'isHalal': true,
  'originalPrice': 8,
  'discountedPrice': 4.5,
  'quantityAvailable': stock,
  'pickupStart': _inHours(endsInHours - 2),
  'pickupEnd': _inHours(endsInHours),
  'allergens': const <String>[],
  'otherAllergens': const <String>[],
  'status': status,
  'stallName': 'Warung Pak Din',
};

Future<void> _pump(
  WidgetTester tester,
  MockClientHandler onRequest, {
  Size size = const Size(800, 1600),
  MockClientHandler? onOrderAgain,
  MockClientHandler? onRecommendations,
  bool withProfiles = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  onRequest = withNoFavourites(onRequest);
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async {
      if (request.url.path == '/api/orders/again') {
        return onOrderAgain == null
            ? jsonResponse({'listings': []})
            : onOrderAgain(request);
      }
      if (request.url.path == '/api/listings/recommendations' &&
          onRecommendations != null) {
        return onRecommendations(request);
      }
      return onRequest(request);
    }),
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<ListingRepository>(create: (_) => ListingRepository(api)),
        Provider<OrderRepository>(create: (_) => OrderRepository(api)),
        if (withProfiles)
          Provider<ProfileRepository>(create: (_) => ProfileRepository(api)),
        ChangeNotifierProvider<ListingChanges>(create: (_) => ListingChanges()),
        favouritesProvider(onRequest),
      ],
      child: withProfiles
          ? MaterialApp.router(
              theme: AppTheme.light,
              routerConfig: GoRouter(
                routes: [
                  GoRoute(
                    path: '/',
                    builder: (context, state) =>
                        const Scaffold(body: CustomerHomePage(name: 'Aina')),
                  ),
                  GoRoute(
                    path: AppRoutes.customerProfileFoodPrefs,
                    builder: (context, state) => const FoodPrefsPage(),
                  ),
                ],
              ),
            )
          : MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(body: CustomerHomePage(name: 'Aina')),
            ),
    ),
  );
}

MockClientHandler _server({
  List<Map<String, dynamic>> listings = const [],
  List<Map<String, dynamic>> runningOut = const [],
  List<Map<String, dynamic>> favourites = const [],
  List<String> favouriteIds = const [],
}) => (request) async {
  if (request.url.path.endsWith('/running-out')) {
    return jsonResponse({'listings': runningOut});
  }
  if (request.url.path.endsWith('/favourites')) {
    return jsonResponse({'listings': favourites});
  }
  if (request.url.path.endsWith('/favourites/ids')) {
    return jsonResponse({'listingIds': favouriteIds});
  }
  return jsonResponse({'listings': listings, 'hasMore': false});
};

class _CountingMaps extends GoogleMapsFlutterAndroid {
  int warmUps = 0;

  @override
  Future<void> warmup() async => warmUps++;
}

_CountingMaps _countMapWarmUps() {
  final before = GoogleMapsFlutterPlatform.instance;
  final maps = _CountingMaps();
  GoogleMapsFlutterPlatform.instance = maps;
  addTearDown(() => GoogleMapsFlutterPlatform.instance = before);
  return maps;
}

void main() {
  testWidgets('Home gets the map ready once, after it has settled', (
    tester,
  ) async {
    final maps = _countMapWarmUps();
    await _pump(tester, _server(listings: [_listing()]));
    await tester.pump(const Duration(seconds: 1));
    expect(maps.warmUps, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(maps.warmUps, 1);
    await tester.pump(const Duration(seconds: 10));
    expect(maps.warmUps, 1);
  });

  testWidgets('getting the map ready waits while Home is scrolling', (
    tester,
  ) async {
    final maps = _countMapWarmUps();
    await _pump(
      tester,
      _server(
        listings: [
          for (var i = 0; i < 20; i++) _listing(id: 'l$i', title: 'Food $i'),
        ],
      ),
      size: const Size(360, 700),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    final finger = await tester.startGesture(const Offset(180, 500));
    await finger.moveBy(const Offset(0, -100));
    await tester.pump(const Duration(seconds: 1));
    expect(maps.warmUps, 0);
    await finger.up();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(maps.warmUps, 1);
  });

  testWidgets('leaving Home early never starts the map', (tester) async {
    final maps = _countMapWarmUps();
    await _pump(tester, _server(listings: [_listing()]));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    expect(maps.warmUps, 0);
  });

  testWidgets('Home downloads card photos before they are scrolled to', (
    tester,
  ) async {
    final asked = <String>[];
    final before = listingPhotoProvider;
    listingPhotoProvider = (url) {
      asked.add(url);
      return before(url);
    };
    addTearDown(() => listingPhotoProvider = before);
    await _pump(
      tester,
      _server(
        listings: [
          for (var i = 0; i < 20; i++)
            {
              ..._listing(id: 'l$i', title: 'Food $i'),
              'imageThumbUrl': 'https://photos.test/$i.jpg',
            },
        ],
      ),
      size: const Size(360, 700),
    );
    await tester.pumpAndSettle();
    expect(find.text('Food 19'), findsNothing);
    expect(asked, contains('https://photos.test/19.jpg'));
  });

  testWidgets('cards below stay when a strip above them appears', (
    tester,
  ) async {
    var again = <Map<String, dynamic>>[];
    await _pump(
      tester,
      _server(listings: [_listing()]),
      onOrderAgain: (_) async => jsonResponse({'listings': again}),
    );
    await tester.pumpAndSettle();
    final card = tester.element(find.text('Nasi Lemak'));
    again = [_listing(id: 'l2', title: 'Mee Rebus')];
    unawaited(
      tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Order Again'), findsOneWidget);
    expect(tester.element(find.text('Nasi Lemak')), same(card));
  });

  testWidgets('shows the greeting and listings in the order received', (
    tester,
  ) async {
    await _pump(
      tester,
      _server(
        listings: [
          _listing(id: 'a', title: 'Newest'),
          _listing(id: 'b', title: 'Older'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome back, Aina'), findsOneWidget);
    expect(
      find.text("Grab affordable meals before they're gone!"),
      findsOneWidget,
    );
    expect(find.text("What's New"), findsOneWidget);
    expect(find.text('From Warung Pak Din'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Newest')).dx,
      lessThan(tester.getTopLeft(find.text('Older')).dx),
    );
  });

  testWidgets('a long name moves to the next line whole', (tester) async {
    Future<void> pumpName(String name, double width) => tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ListingRepository>(
            create: (_) =>
                ListingRepository(ApiClient(client: MockClient(_server()))),
          ),
          Provider<OrderRepository>(
            create: (_) =>
                OrderRepository(ApiClient(client: MockClient(_server()))),
          ),
          ChangeNotifierProvider<ListingChanges>(
            create: (_) => ListingChanges(),
          ),
          favouritesProvider(_server()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: CustomerHomePage(name: name),
              ),
            ),
          ),
        ),
      ),
    );

    await pumpName('Aina', 800);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back, Aina'), findsOneWidget);

    // Only the first name, which wraps under the greeting when long.
    await pumpName('Nur Aisyah binti Rahman', 800);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back, Nur'), findsOneWidget);

    await pumpName('Muhammadabdulrahmanshahrizalhakim bin Ismail', 400);
    await tester.pumpAndSettle();
    expect(
      find.text('Welcome back,\nMuhammadabdulrahmanshahrizalhakim'),
      findsOneWidget,
    );
  });

  testWidgets('shows placeholders while loading', (tester) async {
    await _pump(tester, _server());

    expect(find.byKey(const ValueKey('listing-placeholder')), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('listing-placeholder')), findsNothing);
  });

  testWidgets('shows a message when nothing is available', (tester) async {
    await _pump(tester, _server());
    await tester.pumpAndSettle();

    expect(find.text('No food available right now'), findsOneWidget);
    expect(find.text('Running Out Soon'), findsNothing);
  });

  testWidgets('never shows closed or out-of-stock listings', (tester) async {
    await _pump(
      tester,
      _server(
        listings: [
          _listing(id: 'a', title: 'Open'),
          _listing(id: 'b', title: 'Closed', endsInHours: -1),
          _listing(id: 'c', title: 'Empty', stock: 0),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Closed'), findsNothing);
    expect(find.text('Empty'), findsNothing);
    expect(find.textContaining('Unlisted'), findsNothing);
  });

  testWidgets('shows an error and tries again', (tester) async {
    var fail = true;
    await _pump(tester, (request) async {
      if (request.url.path.endsWith('/running-out')) {
        return jsonResponse({'listings': []});
      }
      if (fail) return jsonResponse({'error': 'Server is down'}, 500);
      return jsonResponse({
        'listings': [_listing()],
        'hasMore': false,
      });
    });
    await tester.pumpAndSettle();

    expect(find.text('Server is down'), findsOneWidget);
    expect(find.text("Couldn't load food"), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();

    expect(find.text('Server is down'), findsNothing);
    expect(find.text('Nasi Lemak'), findsOneWidget);
  });

  testWidgets('a failed strip does not hide the listings', (tester) async {
    await _pump(tester, (request) async {
      if (request.url.path.endsWith('/running-out')) {
        return jsonResponse({'error': 'Failed'}, 500);
      }
      return jsonResponse({
        'listings': [_listing()],
        'hasMore': false,
      });
    });
    await tester.pumpAndSettle();

    expect(find.text('Nasi Lemak'), findsOneWidget);
    expect(find.text('Running Out Soon'), findsNothing);
  });

  testWidgets('pull to refresh fetches the listings again', (tester) async {
    var title = 'Before';
    await _pump(tester, (request) async {
      if (request.url.path.endsWith('/running-out')) {
        return jsonResponse({'listings': []});
      }
      return jsonResponse({
        'listings': [_listing(title: title)],
        'hasMore': false,
      });
    });
    await tester.pumpAndSettle();

    title = 'After';
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 500),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.text('After'), findsOneWidget);
    expect(find.text('Before'), findsNothing);
  });

  testWidgets('a failed refresh keeps the listings on screen', (tester) async {
    var fail = false;
    await _pump(tester, (request) async {
      if (fail) return jsonResponse({'error': 'Server is down'}, 500);
      if (request.url.path.endsWith('/running-out')) {
        return jsonResponse({'listings': []});
      }
      return jsonResponse({
        'listings': [_listing()],
        'hasMore': false,
      });
    });
    await tester.pumpAndSettle();

    fail = true;
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 500),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.text('Nasi Lemak'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-refresh-failed')),
        matching: find.textContaining('Server is down'),
      ),
      findsOneWidget,
    );

    fail = false;
    await tester.tap(find.byKey(const ValueKey('home-refresh-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-refresh-failed')), findsNothing);
  });

  group('paging', () {
    List<Map<String, dynamic>> pageOf(int page, {int count = 20}) => [
      for (var i = 0; i < count; i++)
        _listing(id: 'p$page-$i', title: 'Page $page item $i'),
    ];

    testWidgets('fetches the next page on scroll without repeats', (
      tester,
    ) async {
      final pages = <String>[];
      await _pump(tester, (request) async {
        if (request.url.path.endsWith('/running-out')) {
          return jsonResponse({'listings': []});
        }
        final page = request.url.queryParameters['page']!;
        pages.add(page);
        return jsonResponse({
          'listings': [
            if (page == '2') _listing(id: 'p1-0', title: 'Repeat'),
            ...pageOf(int.parse(page), count: page == '1' ? 20 : 1),
          ],
          'hasMore': page == '1',
        });
      }, size: const Size(800, 800));
      await tester.pumpAndSettle();
      expect(pages, ['1']);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(pages, ['1', '2']);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(pages, ['1', '2'], reason: 'no further pages');
      expect(find.text('Page 2 item 0'), findsOneWidget);
      expect(find.text('Repeat'), findsNothing);
    });

    testWidgets('a failed page offers a retry and keeps the list', (
      tester,
    ) async {
      var fail = true;
      await _pump(tester, (request) async {
        if (request.url.path.endsWith('/running-out')) {
          return jsonResponse({'listings': []});
        }
        final page = request.url.queryParameters['page']!;
        if (page == '2' && fail) {
          return jsonResponse({'error': 'Server is down'}, 500);
        }
        return jsonResponse({
          'listings': pageOf(int.parse(page), count: page == '1' ? 20 : 1),
          'hasMore': page == '1',
        });
      }, size: const Size(800, 800));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(find.text('Server is down'), findsOneWidget);

      fail = false;
      await tester.ensureVisible(find.text('Try Again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Server is down'), findsNothing);
      expect(find.text('Page 2 item 0'), findsOneWidget);
    });
  });

  group('low stock', () {
    testWidgets('the ribbon shows at 5 and not at 6', (tester) async {
      await _pump(
        tester,
        _server(
          listings: [
            _listing(id: 'a', stock: 5),
            _listing(id: 'b', stock: 6),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Only 5 left!'), findsOneWidget);
      expect(find.text('Only 6 left!'), findsNothing);
    });

    testWidgets('customers see no stock line', (tester) async {
      await _pump(
        tester,
        _server(
          listings: [
            _listing(id: 'a', stock: 5),
            _listing(id: 'b', stock: 6),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('in stock'), findsNothing);
    });

    testWidgets('Running Out Soon shows the listings from the server', (
      tester,
    ) async {
      await _pump(
        tester,
        _server(
          listings: [_listing(id: 'a', title: 'Grid item')],
          runningOut: [_listing(id: 'b', title: 'Strip item', stock: 2)],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Running Out Soon'), findsOneWidget);
      expect(find.text('Strip item'), findsOneWidget);
      expect(find.text('Only 2 left!'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Only 2 left!')).dy,
        lessThan(tester.getTopLeft(find.text('Strip item')).dy),
        reason: 'the image area sits above the text',
      );
      final cards = find.byType(ListingCard);
      expect(cards, findsNWidgets(2));
      expect(find.byType(RunningOutStrip), findsOneWidget);
      expect(tester.getSize(cards.first), tester.getSize(cards.last));
      expect(
        tester.getTopLeft(find.text('Running Out Soon')).dy,
        lessThan(tester.getTopLeft(find.text("What's New")).dy),
      );
    });
  });

  group('Order Again', () {
    testWidgets('sits between Running Out Soon and What\'s New', (
      tester,
    ) async {
      await _pump(
        tester,
        _server(
          listings: [_listing(id: 'a', title: 'Grid item')],
          runningOut: [_listing(id: 'b', title: 'Strip item', stock: 2)],
        ),
        onOrderAgain: (_) async => jsonResponse({
          'listings': [
            _listing(id: 'c', title: 'Ordered before'),
            _listing(id: 'd', title: 'Pickup over', endsInHours: 0),
          ],
        }),
      );
      await tester.pumpAndSettle();

      final strip = find.byKey(const ValueKey('order-again-strip'));
      expect(find.text('Order Again'), findsOneWidget);
      expect(
        find.descendant(of: strip, matching: find.text('Ordered before')),
        findsOneWidget,
      );
      expect(find.text('Pickup over'), findsNothing);
      final top = tester.getTopLeft(find.text('Order Again')).dy;
      expect(
        tester.getTopLeft(find.text('Running Out Soon')).dy,
        lessThan(top),
      );
      expect(top, lessThan(tester.getTopLeft(find.text("What's New")).dy));
    });

    testWidgets('every Home strip and card can show the stall', (tester) async {
      await _pump(
        tester,
        _server(
          listings: [_listing(id: 'a', title: 'Grid item')],
          runningOut: [_listing(id: 'b', title: 'Strip item', stock: 2)],
        ),
        onOrderAgain: (_) async => jsonResponse({
          'listings': [_listing(id: 'c', title: 'Ordered before')],
        }),
      );
      await tester.pumpAndSettle();

      final strips = tester.widgetList<RunningOutStrip>(
        find.byType(RunningOutStrip),
      );
      expect(strips, hasLength(2));
      for (final strip in strips) {
        expect(strip.onShowVendor, isNotNull);
        expect(strip.onPressDown, isNotNull);
      }
      for (final card in tester.widgetList<ListingCard>(
        find.byType(ListingCard),
      )) {
        expect(card.onShowVendor, isNotNull);
      }
    });

    testWidgets('cards have the heart and quick add', (tester) async {
      await _pump(
        tester,
        _server(
          listings: [_listing(id: 'a', title: 'Grid item')],
        ),
        onOrderAgain: (_) async => jsonResponse({
          'listings': [_listing(id: 'c', title: 'Ordered before')],
        }),
      );
      await tester.pumpAndSettle();

      final strip = find.byKey(const ValueKey('order-again-strip'));
      expect(
        find.descendant(of: strip, matching: find.byType(ListingActions)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: strip, matching: find.byType(FavouriteButton)),
        findsOneWidget,
      );
    });

    testWidgets('is hidden when nothing qualifies or the request fails', (
      tester,
    ) async {
      await _pump(
        tester,
        _server(
          listings: [_listing(id: 'a', title: 'Grid item')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Order Again'), findsNothing);

      await _pump(
        tester,
        _server(
          listings: [_listing(id: 'a', title: 'Grid item')],
        ),
        onOrderAgain: (_) async =>
            jsonResponse({'error': 'Something went wrong.'}, 500),
      );
      await tester.pumpAndSettle();
      expect(find.text('Order Again'), findsNothing);
      expect(find.text('Grid item'), findsOneWidget);
    });
  });

  group('For You and Others Saved These Today', () {
    Map<String, dynamic> picked(String id, String title) =>
        _listing(id: id, title: title);
    Map<String, dynamic> saved(String id, String title, int count) => {
      ..._listing(id: id, title: title),
      'savedToday': count,
    };

    Future<void> pumpPicked(
      WidgetTester tester,
      MockClientHandler onRecommendations,
    ) async {
      await _pump(
        tester,
        _server(
          listings: [_listing(id: 'a', title: 'Grid item')],
          runningOut: [_listing(id: 'b', title: 'Strip item', stock: 2)],
        ),
        onRecommendations: onRecommendations,
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'For You leads Home and Others Saved These Today follows Running '
      'Out Soon, each with its line',
      (tester) async {
        await pumpPicked(
          tester,
          (_) async => jsonResponse({
            'forYou': [
              picked('f1', 'Picked one'),
              _listing(id: 'f2', title: 'Pickup over', endsInHours: 0),
            ],
            'savedMostToday': [
              saved('s1', 'Saved one', 12),
              saved('s2', 'Saved two', 5),
              saved('s3', 'Saved three', 3),
            ],
          }),
        );

        expect(find.text('For You'), findsOneWidget);
        expect(find.text('Others Saved These Today'), findsOneWidget);
        final forYouStrip = find.byKey(const ValueKey('for-you-strip'));
        expect(
          find.descendant(of: forYouStrip, matching: find.text('Picked one')),
          findsOneWidget,
        );
        expect(find.text('Pickup over'), findsNothing);
        expect(find.textContaining('saved today'), findsNothing);

        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        expect(top('Welcome back, Aina'), lessThan(top('For You')));
        expect(top('For You'), lessThan(top('Running Out Soon')));
        expect(
          top('Running Out Soon'),
          lessThan(top('Others Saved These Today')),
        );
        expect(top('Others Saved These Today'), lessThan(top("What's New")));
      },
    );

    testWidgets('the cards can open the stall and have the heart', (
      tester,
    ) async {
      await pumpPicked(
        tester,
        (_) async => jsonResponse({
          'forYou': [picked('f1', 'Picked one')],
          'savedMostToday': [],
        }),
      );

      final strip = find.byKey(const ValueKey('for-you-strip'));
      final shown = tester.widget<RunningOutStrip>(
        find.descendant(of: strip, matching: find.byType(RunningOutStrip)),
      );
      expect(shown.onShowVendor, isNotNull);
      expect(
        find.descendant(of: strip, matching: find.byType(FavouriteButton)),
        findsOneWidget,
      );
    });

    testWidgets('both are hidden when empty or when the request fails', (
      tester,
    ) async {
      await pumpPicked(
        tester,
        (_) async => jsonResponse({'forYou': [], 'savedMostToday': []}),
      );
      expect(find.text('For You'), findsNothing);
      expect(find.text('Others Saved These Today'), findsNothing);

      await pumpPicked(
        tester,
        (_) async => jsonResponse({'error': 'Something went wrong.'}, 500),
      );
      expect(find.text('For You'), findsNothing);
      expect(find.text('Others Saved These Today'), findsNothing);
      expect(find.text('Grid item'), findsOneWidget);
      expect(find.text('Running Out Soon'), findsOneWidget);
    });

    testWidgets('the strip folds open when food arrives on refresh', (
      tester,
    ) async {
      var forYou = <Map<String, dynamic>>[];
      await pumpPicked(
        tester,
        (_) async => jsonResponse({'forYou': forYou, 'savedMostToday': []}),
      );
      expect(find.text('For You'), findsNothing);

      forYou = [picked('f1', 'Picked one')];
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 400),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SizeTransition), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.text('For You'), findsOneWidget);
      expect(find.text('Picked one'), findsOneWidget);
    });

    testWidgets('the info icon says how For You picks food, over the nav bar', (
      tester,
    ) async {
      await pumpPicked(
        tester,
        (_) async => jsonResponse({
          'forYou': [picked('f1', 'Picked one')],
          'savedMostToday': [],
        }),
      );

      await tester.tap(find.byKey(const ValueKey('for-you-info')));
      await tester.pumpAndSettle();
      final sheet = tester.element(find.byType(ForYouInfoSheet));
      expect(Navigator.of(sheet), Navigator.of(sheet, rootNavigator: true));
      expect(find.text('Why These?'), findsOneWidget);
      final curated = find.byKey(const ValueKey('for-you-curated'));
      expect(
        find.descendant(of: curated, matching: find.byIcon(Icons.auto_awesome)),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(forYouCurated), findsOneWidget);
      expect(find.text(forYouExplained), findsOneWidget);
      expect(find.text(forYouAiNote), findsOneWidget);
      expect(find.byKey(const ValueKey('for-you-edit-prefs')), findsNothing);
      expect(
        tester
            .getSize(
              find.descendant(
                of: find.byKey(const ValueKey('for-you-info')),
                matching: find.byIcon(Icons.info_outline),
              ),
            )
            .width,
        20,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('for-you-info'))).width,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('Why These? links to the Privacy Policy', (tester) async {
      final opened = <Uri>[];
      final original = openWebPage;
      openWebPage = (uri) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => openWebPage = original);
      await pumpPicked(
        tester,
        (_) async => jsonResponse({
          'forYou': [picked('f1', 'Picked one')],
          'savedMostToday': [],
        }),
      );

      await tester.tap(find.byKey(const ValueKey('for-you-info')));
      await tester.pumpAndSettle();
      expect(find.text('Read our '), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('for-you-privacy')),
          matching: find.text('Privacy Policy'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('for-you-privacy')));
      await tester.pump();
      expect(opened, [privacyUri]);
    });

    testWidgets('Edit Food Preferences saves and loads For You again', (
      tester,
    ) async {
      var loads = 0;
      final saves = <Map<String, dynamic>>[];
      await _pump(
        tester,
        (request) async {
          final path = request.url.path;
          if (path == '/api/users/me') {
            return jsonResponse({
              'user': {
                '_id': 'u1',
                'name': 'Aina',
                'email': 'aina@example.com',
                'role': 'customer',
                'foodPrefs': {
                  'halalOnly': false,
                  'avoid': ['milk'],
                },
              },
            });
          }
          if (path == '/api/users/me/food-preferences') {
            saves.add(jsonDecode(request.body) as Map<String, dynamic>);
            return jsonResponse({'foodPrefs': saves.last});
          }
          return _server(
            listings: [_listing(id: 'a', title: 'Grid item')],
          )(request);
        },
        withProfiles: true,
        onRecommendations: (_) async {
          loads++;
          return jsonResponse({
            'forYou': [picked('f1', 'Picked one')],
            'savedMostToday': [],
          });
        },
      );
      await tester.pumpAndSettle();
      expect(loads, 1);

      await tester.tap(find.byKey(const ValueKey('for-you-info')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('for-you-edit-prefs')));
      await tester.pumpAndSettle();

      expect(find.byType(FoodPrefsPage), findsOneWidget);
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const ValueKey('food-prefs-avoid-milk')),
            )
            .selected,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('food-prefs-halal')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('food-prefs-save')));
      await tester.pumpAndSettle();

      expect(saves.single, {
        'halalOnly': true,
        'avoid': ['milk'],
      });
      expect(find.byType(FoodPrefsPage), findsNothing);
      expect(loads, 2);
    });

    test('the repository sends a known location, rounded', () async {
      final requests = <http.Request>[];
      final repository = ListingRepository(
        ApiClient(
          client: MockClient((request) async {
            requests.add(request);
            return jsonResponse({
              'forYou': [picked('f1', 'Picked one')],
              'savedMostToday': [saved('s1', 'Saved one', 4)],
            });
          }),
        ),
      );

      final found = await repository.fetchRecommendations(
        near: const GeoPoint(1.55912, 103.63849),
      );
      expect(requests.single.url.path, '/api/listings/recommendations');
      expect(requests.single.url.queryParameters, {
        'lat': '1.559',
        'lng': '103.638',
      });
      expect(found.forYou.single.id, 'f1');
      expect(found.savedMostToday.single.id, 's1');

      await repository.fetchRecommendations();
      expect(requests.last.url.hasQuery, isFalse);
    });
  });

  group('ListingCard', () {
    Future<void> pumpCard(
      WidgetTester tester,
      Map<String, dynamic> json, {
      bool showBadges = false,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ListingCard(
              listing: Listing.fromJson(json),
              showBadges: showBadges,
            ),
          ),
        ),
      ),
    );

    testWidgets('a vendor sees no low-stock ribbon', (tester) async {
      await pumpCard(tester, _listing(stock: 2));

      expect(find.text('Only 2 left!'), findsNothing);
      expect(find.text('2 in stock'), findsOneWidget);
      expect(find.textContaining('Unlisted'), findsNothing);
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets('unlisted cards say why and are greyed out', (tester) async {
      for (final (json, label) in [
        (_listing(endsInHours: -1), 'Unlisted - Pickup Ended'),
        (_listing(stock: 0), 'Unlisted - No Stock'),
        (_listing(status: 'sold_out'), 'Unlisted - No Stock'),
        (_listing(status: 'cancelled'), 'Unlisted'),
      ]) {
        await pumpCard(tester, json);
        expect(find.text(label), findsOneWidget);
        expect(find.byType(Opacity), findsOneWidget);
        expect(
          find.descendant(of: find.byType(Opacity), matching: find.text(label)),
          findsNothing,
          reason: 'the ribbon stays at full strength',
        );
      }
    });

    testWidgets('an unlisted label replaces any ribbon', (tester) async {
      await pumpCard(
        tester,
        _listing(stock: 2, endsInHours: -1),
        showBadges: true,
      );

      expect(find.text('Unlisted - Pickup Ended'), findsOneWidget);
      expect(find.text('Only 2 left!'), findsNothing);
    });

    testWidgets('only customers see the saving, and nobody sees a halal tag', (
      tester,
    ) async {
      await pumpCard(tester, _listing());
      expect(find.text('Save 44%'), findsNothing);
      expect(find.text('Halal'), findsNothing);

      await pumpCard(tester, _listing(), showBadges: true);
      expect(find.text('Save 44%'), findsOneWidget);
      expect(find.text('Halal'), findsNothing);
    });

    testWidgets('non-halal listings show a pill unless unlisted', (
      tester,
    ) async {
      final nonHalal = {..._listing(), 'isHalal': false};

      for (final showBadges in [false, true]) {
        await pumpCard(tester, nonHalal, showBadges: showBadges);
        expect(find.text('Non-Halal'), findsOneWidget);
      }

      await pumpCard(tester, _listing());
      expect(find.text('Non-Halal'), findsNothing);

      await pumpCard(tester, {...nonHalal, 'quantityAvailable': 0});
      expect(find.text('Non-Halal'), findsNothing);
    });

    testWidgets('the ribbon and the Non-Halal pill line up', (tester) async {
      await pumpCard(tester, {
        ..._listing(createdAt: _inHours(0)),
        'isHalal': false,
      }, showBadges: true);

      Rect boxAround(String text) => tester.getRect(
        find
            .ancestor(of: find.text(text), matching: find.byType(DecoratedBox))
            .first,
      );

      expect(boxAround('Non-Halal').top, boxAround('New').top);
      expect(boxAround('Non-Halal').height, boxAround('New').height);
    });

    testWidgets('the New ribbon has a white fill', (tester) async {
      await pumpCard(
        tester,
        _listing(createdAt: _inHours(0)),
        showBadges: true,
      );

      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(of: find.text('New'), matching: find.byType(DecoratedBox))
            .first,
      );
      expect((box.decoration as BoxDecoration).color, const Color(0xFFFFFFFF));
    });

    testWidgets('image areas match with or without a low-stock ribbon', (
      tester,
    ) async {
      double imageHeight() => tester
          .getSize(
            find.descendant(
              of: find.byType(ListingCard),
              matching: find.byType(Stack),
            ),
          )
          .height;

      await pumpCard(tester, _listing(stock: 5), showBadges: true);
      final lowStock = imageHeight();

      await pumpCard(tester, _listing(stock: 6), showBadges: true);
      expect(imageHeight(), lowStock);
    });

    testWidgets('a card cannot be tapped yet', (tester) async {
      await pumpCard(tester, _listing());

      expect(
        find.descendant(
          of: find.byType(ListingCard),
          matching: find.byType(InkWell),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(ListingCard),
          matching: find.byType(GestureDetector),
        ),
        findsNothing,
      );
    });
  });

  group('badges', () {
    final now = DateTime(2026, 11, 6, 12);

    Listing make({
      int stock = 10,
      Duration closesIn = const Duration(hours: 3),
      Duration? addedAgo,
    }) => Listing(
      id: 'l1',
      title: 'Nasi',
      originalPrice: 8,
      discountedPrice: 4,
      quantityAvailable: stock,
      pickupStart: now,
      pickupEnd: now.add(closesIn),
      allergens: const [],
      otherAllergens: const [],
      status: 'active',
      createdAt: addedAgo == null ? null : now.subtract(addedAgo),
    );

    test('low stock comes first', () {
      final listing = make(
        stock: 5,
        closesIn: const Duration(minutes: 30),
        addedAgo: Duration.zero,
      );
      expect(listing.badgeAt(now), ListingBadge.lowStock);
    });

    test('ending soon comes next, up to one hour before closing', () {
      expect(
        make(
          closesIn: const Duration(hours: 1),
          addedAgo: Duration.zero,
        ).badgeAt(now),
        ListingBadge.endingSoon,
      );
      expect(make(closesIn: const Duration(minutes: 61)).badgeAt(now), isNull);
    });

    test('new lasts for one hour after adding', () {
      expect(
        make(addedAgo: const Duration(hours: 1)).badgeAt(now),
        ListingBadge.isNew,
      );
      expect(make(addedAgo: const Duration(minutes: 61)).badgeAt(now), isNull);
    });

    test('unavailable listings get no badge', () {
      expect(make(stock: 0).badgeAt(now), isNull);
      expect(make(closesIn: Duration.zero).badgeAt(now), isNull);
    });
  });

  test('the server response is parsed with the stall name', () async {
    final repository = ListingRepository(
      ApiClient(
        client: MockClient(
          (_) async => http.Response('{"listings":[],"hasMore":true}', 200),
        ),
      ),
    );

    final page = await repository.fetchAvailable(page: 2);
    expect(page.hasMore, isTrue);
    expect(Listing.fromJson(_listing()).stallName, 'Warung Pak Din');
  });

  group('large text and narrow screens', () {
    Future<void> pumpHome(
      WidgetTester tester,
      double width,
      double scale,
      MockClientHandler onRequest,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester, onRequest, size: Size(width, 1600));
      await tester.pumpAndSettle();
    }

    testWidgets('an unreadable reply shows an error with Try Again', (
      tester,
    ) async {
      await pumpHome(
        tester,
        360,
        1.0,
        (request) async => http.Response('', 200),
      );
      expect(find.byKey(const ValueKey('home-error')), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('Home shows itself while Your Favourites is still loading', (
      tester,
    ) async {
      final never = Completer<http.Response>();
      tester.view.physicalSize = const Size(360, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = ApiClient(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/favourites')) return never.future;
          if (request.url.path.endsWith('/favourites/ids')) {
            return jsonResponse({'listingIds': []});
          }
          if (request.url.path == '/api/orders/again') {
            return jsonResponse({'listings': []});
          }
          return jsonResponse({'error': 'Server is down'}, 500);
        }),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ListingRepository>(create: (_) => ListingRepository(api)),
            Provider<OrderRepository>(create: (_) => OrderRepository(api)),
            ChangeNotifierProvider<ListingChanges>(
              create: (_) => ListingChanges(),
            ),
            favouritesProvider((request) async => never.future),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: CustomerHomePage(name: 'Aina')),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final fade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.text('Server is down'),
              matching: find.byType(FadeTransition),
            )
            .last,
      );
      expect(fade.opacity.value, 1);
      expect(find.text('Try Again'), findsOneWidget);
      never.complete(jsonResponse({'listings': []}));
      await tester.pumpAndSettle();
    });

    for (final (width, scale) in const [
      (320.0, 1.0),
      (360.0, 1.3),
      (360.0, 1.5),
    ]) {
      testWidgets('Why These? scrolls and keeps its button at $width x$scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showForYouInfo(context, canEditPrefs: true),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('for-you-edit-prefs')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('for-you-info-scroll')),
          findsOneWidget,
        );
      });
    }
  });

  group('no food at large text', () {
    testWidgets('a first load that never answers ends in an error with '
        'Try Again, even while timed refreshes run', (tester) async {
      await _pump(tester, (request) async {
        if (request.url.path == '/api/listings') {
          await Future<void>.delayed(const Duration(seconds: 90));
        }
        return jsonResponse({'listings': []});
      });
      for (var second = 0; second < 80; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.byKey(const ValueKey('home-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('listing-placeholder')), findsNothing);
      expect(find.text('Try Again'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });

    for (final (width, height, scale) in const [
      (320.0, 640.0, 1.0),
      (360.0, 640.0, 1.5),
      (360.0, 640.0, 2.0),
      (411.0, 914.0, 2.0),
    ]) {
      for (final failing in [false, true]) {
        testWidgets(
          '${failing ? 'the error' : 'the empty state'} and its '
          'button are reachable, with no section heading, at $width x$scale',
          (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await _pump(
              tester,
              (request) async => request.url.path == '/api/listings' && failing
                  ? jsonResponse({'error': 'Server down'}, 500)
                  : jsonResponse({'listings': []}),
              size: Size(width, height),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.text("What's New"), findsNothing);
            final button = find.text(failing ? 'Try Again' : 'Check Again');
            // Test text is wider than a phone's font, so the button may need
            // a scroll here; it is always reachable and never cut.
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            expect(button.hitTestable(), findsOneWidget);
          },
        );
      }
    }
  });
}
