import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/verified_badge.dart';
import 'package:savespoon/core/widgets/auto_refresh.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/utils/external_links.dart';
import 'package:savespoon/core/widgets/load_error.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/listing.dart';
import 'package:savespoon/features/listings/presentation/pages/photo_view_page.dart';
import 'package:savespoon/features/listings/presentation/widgets/listing_card.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/seller_profile/domain/stall_details.dart';
import 'package:savespoon/features/seller_profile/domain/stall_photo.dart';
import 'package:savespoon/features/seller_profile/presentation/pages/stall_page.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/vendor_pane.dart';

import 'helpers.dart';

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

// Like Android 14+: small text grows by [top], and the growth fades out by 100 sp.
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

Map<String, dynamic> _listing(
  String id,
  String title, {
  int sold = 0,
  String stall = 'Kafe Cendana',
}) => {
  '_id': id,
  'title': title,
  'description': 'Fresh today',
  'category': 'Noodles',
  'isHalal': true,
  'originalPrice': 9,
  'discountedPrice': 5,
  'quantityAvailable': 5,
  'soldCount': sold,
  'pickupStart': _inHours(1),
  'pickupEnd': _inHours(3),
  'allergens': const ['gluten'],
  'otherAllergens': const <String>[],
  'status': 'active',
  'stallName': stall,
};

Map<String, dynamic> _photo(int n) => {
  'url': 'https://cdn/full-$n.jpg',
  'thumbUrl': 'https://cdn/thumb-$n.jpg',
};

Map<String, dynamic> _stall({
  String stall = 'Kafe Cendana',
  String? description = 'Mamak-style noodles and roti',
  List<Map<String, dynamic>>? photos,
  List<Map<String, dynamic>>? best,
  List<Map<String, dynamic>>? listings,
}) => {
  'vendor': {
    'stallName': stall,
    'description': ?description,
    'address': 'Arked Meranti, UTM Skudai',
    'phone': '012-345 6782',
    'location': const [103.6385, 1.559],
    'placeId': 'place-2',
    'photos': photos ?? [_photo(1), _photo(2)],
  },
  'bestSellers': best ?? [_listing('b1', 'Mee Goreng Mamak', sold: 4)],
  'listings':
      listings ??
      [
        _listing('m1', 'Mee Tarik'),
        _listing('b1', 'Mee Goreng Mamak', sold: 4),
        _listing('r1', 'Roti Jala (3 pcs) with Curry', sold: 1),
      ],
};

class _Server {
  _Server(this.respond);

  FutureOr<http.Response> Function(http.Request request) respond;
  final List<String> paths = [];

  ApiClient get api => ApiClient(
    client: MockClient((request) async {
      paths.add(request.url.path);
      return respond(request);
    }),
  );

  int get stallCalls => paths.where((path) => path.endsWith('/stall')).length;
}

class _Links {
  final List<Uri> opened = [];

  void install() {
    final previous = ExternalLinks.opener;
    ExternalLinks.opener = (uri) async {
      opened.add(uri);
      return true;
    };
    addTearDown(() => ExternalLinks.opener = previous);
  }
}

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

// A small app with the real stall route, a stand-in Food Details page, and a
// home page that opens the stall page or the vendor pane.
Future<_Server> _pump(
  WidgetTester tester,
  FutureOr<http.Response> Function(http.Request request) respond, {
  Size size = const Size(800, 1800),
  double textScale = 1,
  bool openPane = false,
}) async {
  _setSize(tester, size);
  final server = _Server(respond);
  final api = server.api;
  final opener = Listing.fromJson(_listing('m1', 'Mee Tarik'));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => openPane
                  ? showVendorPane(context, listing: opener)
                  : openStallPage(context, opener),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.stall,
        builder: (context, state) => StallPage(
          listingId: state.pathParameters['id']!,
          listing: state.extra as Listing?,
        ),
      ),
      GoRoute(
        path: AppRoutes.foodDetails,
        builder: (context, state) => Scaffold(
          appBar: AppBar(),
          body: Text('Food ${state.pathParameters['id']}'),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<ListingRepository>(create: (_) => ListingRepository(api)),
        Provider<OrderRepository>(create: (_) => OrderRepository(api)),
        favouritesProvider((_) async => jsonResponse({'listingIds': []})),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: _AndroidText(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return server;
}

http.Response _stallResponse(
  http.Request request, [
  Map<String, dynamic>? body,
]) {
  if (request.url.path.endsWith('/stall')) {
    return jsonResponse(body ?? _stall());
  }
  if (request.url.path.endsWith('/vendor')) {
    return jsonResponse({
      'vendor': (body ?? _stall())['vendor'],
      'otherListings': [_listing('b1', 'Mee Goreng Mamak', sold: 4)],
    });
  }
  return jsonResponse({'error': 'Not found'}, 404);
}

void main() {
  test('stall details read the stall, its photos, best sellers and items', () {
    final details = StallDetails.fromJson(_stall());
    expect(details.vendor.stallName, 'Kafe Cendana');
    expect(details.vendor.photos.map((photo) => photo.url), [
      'https://cdn/full-1.jpg',
      'https://cdn/full-2.jpg',
    ]);
    expect(details.bestSellers.single.title, 'Mee Goreng Mamak');
    expect(details.listings.map((item) => item.title), [
      'Mee Tarik',
      'Mee Goreng Mamak',
      'Roti Jala (3 pcs) with Curry',
    ]);
  });

  test('stall photos without a url are skipped', () {
    expect(
      StallPhoto.listFrom([
        {'thumbUrl': 'x'},
        _photo(1),
        'nope',
      ]).map((photo) => photo.url),
      ['https://cdn/full-1.jpg'],
    );
    expect(StallPhoto.listFrom(null), isEmpty);
  });

  testWidgets('the stall page shows photos, About, pickup info, best sellers '
      'and everything on sale', (tester) async {
    final links = _Links()..install();
    final server = await _pump(
      tester,
      _stallResponse,
      size: const Size(800, 2400),
    );

    expect(server.paths, contains('/api/listings/m1/stall'));
    expect(find.byKey(const ValueKey('stall-photos')), findsOneWidget);
    expect(find.byKey(const ValueKey('stall-name')), findsOneWidget);
    expect(find.text('Kafe Cendana'), findsOneWidget);
    expect(find.text('About This Stall'), findsOneWidget);
    expect(find.text('Mamak-style noodles and roti'), findsOneWidget);
    expect(find.text('Arked Meranti, UTM Skudai'), findsOneWidget);
    expect(find.text('012-345 6782'), findsOneWidget);
    expect(find.text('Best Sellers'), findsOneWidget);
    expect(find.text('On Sale Now (3)'), findsOneWidget);
    final grid = find.byKey(const ValueKey('stall-items'));
    expect(
      find.descendant(of: grid, matching: find.byType(ListingCard)),
      findsNWidgets(3),
    );

    await tester.tap(find.byKey(const ValueKey('stall-call')));
    await tester.pump();
    expect(links.opened.single.scheme, 'tel');
  });

  testWidgets('tapping an item opens Food Details and reloads the stall on '
      'return', (tester) async {
    final server = await _pump(tester, _stallResponse);
    final grid = find.byKey(const ValueKey('stall-items'));
    await tester.tap(
      find.descendant(of: grid, matching: find.text('Mee Tarik')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Food m1'), findsOneWidget);

    final before = server.stallCalls;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(server.stallCalls, before + 1);
  });

  test('two best sellers fill the row; three leave the third peeking in', () {
    const row = 360.0;
    expect(bestSellerWidth(row, 2), (row - 8) / 2);
    final width = bestSellerWidth(row, 3);
    final shownOfThird = row - (width * 2 + 8 * 2);
    expect(shownOfThird, greaterThan(30));
    expect(shownOfThird, lessThan(width / 2));
  });

  testWidgets('with 3 best sellers the third card is cut off at the edge, so '
      'the row looks swipeable', (tester) async {
    await _pump(
      tester,
      (request) => _stallResponse(
        request,
        _stall(
          best: [
            _listing('b1', 'Mee Goreng Mamak', sold: 4),
            _listing('b2', 'Roti Jala', sold: 2),
            _listing('b3', 'Teh Tarik', sold: 1),
          ],
        ),
      ),
      size: const Size(360, 1800),
    );
    final strip = find.byKey(const ValueKey('stall-best-sellers'));
    final cards = find.descendant(
      of: strip,
      matching: find.byType(ListingCard),
    );
    final third = tester.getRect(cards.at(2));
    final edge = tester.getRect(strip).right;
    expect(third.left, lessThan(edge));
    expect(third.right, greaterThan(edge));
    // Nothing past the fade: the list is clipped to the faded strip.
    final list = tester.widget<ListView>(
      find.descendant(of: strip, matching: find.byType(ListView)),
    );
    expect(list.clipBehavior, Clip.hardEdge);
    final fadeBox = tester.getRect(
      find.byKey(const ValueKey('stall-best-sellers-fade')),
    );
    expect(fadeBox.right, edge);

    // The right edge fades while there is more to swipe; after swiping to
    // the end the left edge fades instead.
    EdgeFade fade() => tester.widget<EdgeFade>(
      find.byKey(const ValueKey('stall-best-sellers-fade')),
    );
    expect((fade().before, fade().after), (0.0, 1.0));
    // A little scrolling only starts the left fade, so it eases in.
    list.controller!.jumpTo(12);
    await tester.pumpAndSettle();
    expect(fade().before, closeTo(12 / 32, 0.01));
    expect(fade().after, 1.0);
    await tester.drag(strip, const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect((fade().before, fade().after), (1.0, 0.0));
  });

  testWidgets('the stall page shows the stall\'s rating under its name', (
    tester,
  ) async {
    final rated = _stall();
    (rated['vendor'] as Map<String, dynamic>)
      ..['ratingAverage'] = 4.6
      ..['ratingCount'] = 12;
    await _pump(tester, (request) => _stallResponse(request, rated));
    expect(find.byKey(const ValueKey('stall-page-rating')), findsOneWidget);
    expect(find.textContaining('4.6 · 12 ratings'), findsOneWidget);
  });

  testWidgets('a stall with no ratings says so', (tester) async {
    await _pump(tester, _stallResponse);
    expect(find.textContaining('No ratings yet'), findsOneWidget);
  });

  testWidgets('tapping a stall photo shows it full screen', (tester) async {
    await _pump(tester, _stallResponse);
    await tester.tap(find.byKey(const ValueKey('stall-photos')));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoViewPage), findsOneWidget);
    expect(find.text('Kafe Cendana'), findsOneWidget);
  });

  testWidgets('a stall without photos, best sellers or items shows the '
      'placeholder and an empty note', (tester) async {
    await _pump(
      tester,
      (request) => _stallResponse(
        request,
        _stall(photos: [], best: [], listings: [], description: null),
      ),
    );
    expect(
      find.byKey(const ValueKey('stall-photo-placeholder')),
      findsOneWidget,
    );
    expect(find.text('About This Stall'), findsNothing);
    expect(find.text('Best Sellers'), findsNothing);
    expect(find.text('On Sale Now'), findsOneWidget);
    expect(find.byKey(const ValueKey('stall-empty')), findsOneWidget);
  });

  testWidgets('a stall that is gone says so', (tester) async {
    await _pump(
      tester,
      (request) =>
          jsonResponse({'error': 'This item is no longer available.'}, 404),
    );
    expect(find.byKey(const ValueKey('stall-gone')), findsOneWidget);
    expect(find.text(vendorGone), findsOneWidget);
    final page = tester.getRect(find.byKey(const ValueKey('stall-page')));
    expect(
      tester.getCenter(find.byKey(const ValueKey('stall-gone'))).dy,
      closeTo(page.center.dy, 1),
    );
    expect(find.byKey(const ValueKey('stall-photos')), findsNothing);
  });

  testWidgets('a failed load keeps what the listing knows and offers Try '
      'Again', (tester) async {
    var fail = true;
    final server = await _pump(
      tester,
      (request) => fail
          ? jsonResponse({'error': 'Something went wrong.'}, 500)
          : _stallResponse(request),
    );
    expect(find.byType(LoadError), findsOneWidget);
    expect(find.text('Kafe Cendana'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.byType(LoadError), findsNothing);
    expect(find.text('On Sale Now (3)'), findsOneWidget);
    expect(server.stallCalls, 2);
  });

  testWidgets('an open stall page picks up a new badge on its own', (
    tester,
  ) async {
    var verified = false;
    var down = false;
    final server = await _pump(tester, (request) {
      if (down) return jsonResponse({'error': 'Server asleep'}, 503);
      final body = _stall();
      (body['vendor'] as Map<String, dynamic>)['verified'] = verified;
      return _stallResponse(request, body);
    });
    expect(find.byType(VerifiedBadge), findsNothing);
    final calls = server.stallCalls;

    // An admin verifies the stall while the customer has it open.
    verified = true;
    await tester.pump(AutoRefresh.interval);
    await tester.pumpAndSettle();
    expect(server.stallCalls, calls + 1);
    expect(find.byType(VerifiedBadge), findsOneWidget);

    // A failed background reload keeps the page as it was, with no error.
    down = true;
    await tester.pump(AutoRefresh.interval);
    await tester.pumpAndSettle();
    expect(find.byType(VerifiedBadge), findsOneWidget);
    expect(find.text('Server asleep'), findsNothing);
    expect(find.byType(LoadError), findsNothing);
  });

  testWidgets('pull to refresh loads the stall again', (tester) async {
    final server = await _pump(tester, _stallResponse);
    await tester.timedDrag(
      find.byKey(const ValueKey('stall-name')),
      const Offset(0, 600),
      const Duration(milliseconds: 500),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(server.stallCalls, 2);
  });

  testWidgets('the vendor pane shows stall photos and opens the stall page '
      'from View Stall and View All', (tester) async {
    final server = await _pump(tester, _stallResponse, openPane: true);
    expect(
      find.byKey(const ValueKey('stall-photo-thumbnails')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('pane-view-stall')));
    await tester.pumpAndSettle();
    expect(find.byType(StallPage), findsOneWidget);
    expect(server.paths, contains('/api/listings/m1/stall'));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vendor-pane')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pane-view-all')));
    await tester.pumpAndSettle();
    expect(find.byType(StallPage), findsOneWidget);
  });

  testWidgets('a stall without photos shows no photo row in the pane', (
    tester,
  ) async {
    await _pump(
      tester,
      (request) => _stallResponse(request, _stall(photos: [])),
      openPane: true,
    );
    expect(find.byKey(const ValueKey('stall-photo-thumbnails')), findsNothing);
    expect(find.byKey(const ValueKey('pane-view-stall')), findsOneWidget);
  });

  for (final width in [320.0, 360.0, 411.0]) {
    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      testWidgets('the stall page fits at width $width and x$scale', (
        tester,
      ) async {
        final long = 'Kafe Cendana Mamak Corner Arked Meranti Lama ' * 2;
        await _pump(
          tester,
          (request) => _stallResponse(
            request,
            _stall(
              stall: long,
              description: 'Mamak-style noodles, roti and teh tarik. ' * 6,
              best: [
                _listing('b1', 'Mee Goreng Mamak Special Extra Pedas', sold: 4),
                _listing('b2', 'Roti Jala (3 pcs) with Chicken Curry', sold: 2),
              ],
              listings: [
                for (var i = 0; i < 5; i++)
                  _listing('m$i', 'Mee Tarik Hand-Pulled Noodles Bowl $i'),
              ],
            ),
          ),
          size: Size(width, 900),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(
          find.byKey(const ValueKey('stall-page')),
          const Offset(0, -3000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
