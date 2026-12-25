import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/listing.dart';
import 'package:savespoon/features/listings/presentation/pages/food_details_page.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/reports/data/report_repository.dart';
import 'package:savespoon/features/reports/domain/report_options.dart';
import 'package:savespoon/features/reports/presentation/widgets/report_sheet.dart';
import 'package:savespoon/features/seller_profile/presentation/pages/stall_page.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/vendor_pane.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_order_details_page.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;
import 'vendor_order_repository_test.dart' show groupJson, vendorOrderJson;

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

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

Map<String, dynamic> _listing({String? imageUrl}) => {
  '_id': 'l1',
  'title': 'Mee Tarik',
  'description': 'Hand-pulled noodles',
  'category': 'Noodles',
  'isHalal': true,
  'originalPrice': 9,
  'discountedPrice': 5,
  'quantityAvailable': 5,
  'soldCount': 0,
  'pickupStart': _inHours(1),
  'pickupEnd': _inHours(3),
  'allergens': const <String>[],
  'otherAllergens': const <String>[],
  'status': 'active',
  'stallName': 'Kafe Cendana',
  'imageUrl': ?imageUrl,
};

Map<String, dynamic> _vendor() => {
  'stallName': 'Kafe Cendana',
  'address': 'Arked Meranti, UTM Skudai',
  'phone': '012-345 6782',
  'photos': const <Object>[],
};

// Answers the report and everything the pages load, and keeps the reports.
class _Server {
  _Server({this.report, Map<String, dynamic>? listing})
    : listing = listing ?? _listing();

  // What Food Details loads.
  final Map<String, dynamic> listing;

  // The answer to POST /api/reports; a thank-you by default.
  http.Response Function()? report;
  final List<Map<String, dynamic>> reports = [];

  ApiClient get api => ApiClient(
    client: MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/api/reports') {
        reports.add(jsonDecode(request.body) as Map<String, dynamic>);
        return report?.call() ??
            jsonResponse({
              'message': "Listing report sent. Thanks, we'll look into it.",
            }, 201);
      }
      if (path == '/api/favourites/ids') {
        return jsonResponse({'listingIds': []});
      }
      if (path.endsWith('/stall')) {
        return jsonResponse({
          'vendor': _vendor(),
          'bestSellers': const <Object>[],
          'listings': [_listing()],
        });
      }
      if (path.endsWith('/vendor')) {
        return jsonResponse({
          'vendor': _vendor(),
          'otherListings': const <Object>[],
        });
      }
      if (path.startsWith('/api/reports/customer/')) {
        return jsonResponse({'name': 'Muhammad Hafiz bin Ahmad'});
      }
      if (path.startsWith('/api/orders/vendor/')) {
        return jsonResponse({
          'group': groupJson([vendorOrderJson(id: 'o1')], name: 'Hafiz'),
          'orderId': 'o1',
        });
      }
      if (path.startsWith('/api/orders/')) {
        return jsonResponse({'order': orderJson(id: 'o1')});
      }
      if (path.startsWith('/api/listings/')) {
        return jsonResponse({'listing': listing});
      }
      return jsonResponse({'error': 'Not found'}, 404);
    }),
  );
}

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(
  _Server server,
  Widget home, {
  double textScale = 1,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  final api = server.api;
  return MultiProvider(
    providers: [
      Provider<ReportRepository>(create: (_) => ReportRepository(api)),
      Provider<ListingRepository>(create: (_) => ListingRepository(api)),
      Provider<OrderRepository>(create: (_) => OrderRepository(api)),
      favouritesProvider((_) async => jsonResponse({'listingIds': []})),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      navigatorKey: navigatorKey,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: _AndroidText(textScale)),
        child: child!,
      ),
      home: home,
    ),
  );
}

// A page with a button that opens the sheet.
Future<_Server> _openSheet(
  WidgetTester tester, {
  List<ReportType> types = const [ReportType.listing],
  String? listingId = 'l1',
  String? orderId,
  String? subject = 'Mee Tarik · Kafe Cendana',
  http.Response Function()? report,
  Size size = const Size(800, 1600),
  double textScale = 1,
  GlobalKey<NavigatorState>? navigatorKey,
}) async {
  _setSize(tester, size);
  final server = _Server(report: report);
  await tester.pumpWidget(
    _app(
      server,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showReportSheet(
                context,
                types: types,
                listingId: listingId,
                orderId: orderId,
                subject: subject,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      textScale: textScale,
      navigatorKey: navigatorKey,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return server;
}

Finder _reason(String code) => find.byKey(ValueKey('report-reason-$code'));
final Finder _send = find.byKey(const ValueKey('report-send'));
final Finder _sheet = find.byType(ReportSheet);
const String _thanks = "Listing report sent. Thanks, we'll look into it.";

bool _sendEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_send).onPressed != null;

Future<void> _tapSend(WidgetTester tester) async {
  await tester.ensureVisible(_send);
  await tester.tap(_send);
  await tester.pumpAndSettle();
}

void main() {
  group('the report repository', () {
    test('sends the type, reason and target, with trimmed details', () async {
      final requests = <http.Request>[];
      final repository = ReportRepository(
        ApiClient(
          client: MockClient((request) async {
            requests.add(request);
            return jsonResponse({'message': 'Thanks.'}, 201);
          }),
        ),
      );

      final message = await repository.send(
        type: ReportType.listingPhoto,
        reason: ReportType.listingPhoto.reasons.first,
        listingId: 'l1',
        details: '  Not the dish.  ',
      );
      await repository.send(
        type: ReportType.user,
        reason: ReportType.user.reasons.first,
        orderId: 'o1',
        details: '   ',
      );

      expect(message, 'Thanks.');
      expect(requests.first.url.path, '/api/reports');
      expect(jsonDecode(requests.first.body), {
        'type': 'listing_photo',
        'reason': 'wrong_food',
        'listingId': 'l1',
        'details': 'Not the dish.',
      });
      expect(jsonDecode(requests.last.body), {
        'type': 'user',
        'reason': 'did_not_collect',
        'orderId': 'o1',
      });
    });

    test('every type ends with Other, and the codes match the backend', () {
      for (final type in ReportType.values) {
        expect(type.reasons.last.code, 'other');
        expect(type.reasons.last.needsDetails, isTrue);
      }
      expect(ReportType.values.map((type) => type.apiName), [
        'listing',
        'listing_photo',
        'vendor',
        'user',
      ]);
      expect(
        reportSubject('Mee Tarik', 'Kafe Cendana'),
        'Mee Tarik · Kafe Cendana',
      );
      expect(reportSubject(null, ' Kafe Cendana '), 'Kafe Cendana');
      expect(reportSubject(null, ''), isNull);
    });
  });

  group('the report sheet', () {
    testWidgets('Send waits for a reason, and Other needs details', (
      tester,
    ) async {
      final server = await _openSheet(tester);

      expect(find.text('Report Listing'), findsOneWidget);
      expect(find.text('Mee Tarik · Kafe Cendana'), findsOneWidget);
      expect(
        find.text(
          "Reports are anonymous: the stall won't be told who sent it. "
          'Only SaveSpoon admins can see reports.',
        ),
        findsOneWidget,
      );
      expect(find.text('What is wrong with this listing?'), findsOneWidget);
      expect(_sendEnabled(tester), isFalse);

      await tester.tap(_reason('other'));
      await tester.pump();
      expect(find.text('What happened?'), findsOneWidget);
      expect(find.text('Required'), findsOneWidget);
      expect(_sendEnabled(tester), isFalse);

      await tester.enterText(
        find.byKey(const ValueKey('report-details')),
        'Smelled off when I opened it.',
      );
      await tester.pump();
      expect(_sendEnabled(tester), isTrue);
      await _tapSend(tester);

      expect(server.reports.single, {
        'type': 'listing',
        'reason': 'other',
        'listingId': 'l1',
        'details': 'Smelled off when I opened it.',
      });
    });

    testWidgets('a sent report closes the sheet and thanks the reporter', (
      tester,
    ) async {
      await _openSheet(tester);
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);

      expect(_sheet, findsNothing);
      expect(
        find.text("Listing report sent. Thanks, we'll look into it."),
        findsOneWidget,
      );
      expect(
        FocusManager.instance.primaryFocus?.context?.widget,
        isNot(isA<EditableText>()),
      );
    });

    testWidgets('the thank-you closes by itself after a few seconds', (
      tester,
    ) async {
      await _openSheet(tester);
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);
      expect(find.text(_thanks), findsOneWidget);

      await tester.pump(reportSentDuration - const Duration(seconds: 1));
      expect(find.text(_thanks), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(_thanks), findsNothing);
    });

    testWidgets('the thank-you does not follow to the next page', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await _openSheet(tester, navigatorKey: navigator);
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);
      expect(find.text(_thanks), findsOneWidget);

      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('next page')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('next page'), findsOneWidget);
      expect(find.text(_thanks), findsNothing);
    });

    testWidgets('the thank-you goes when the reporting page is closed', (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        _app(
          _Server(),
          const Scaffold(body: Text('previous page')),
          navigatorKey: navigator,
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showReportSheet(
                  context,
                  types: const [ReportType.listing],
                  listingId: 'l1',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);
      expect(find.text(_thanks), findsOneWidget);

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('previous page'), findsOneWidget);
      expect(find.text(_thanks), findsNothing);
    });

    testWidgets('a repeat report closes the sheet with the server message', (
      tester,
    ) async {
      await _openSheet(
        tester,
        report: () => jsonResponse({
          'code': ReportCodes.alreadyReported,
          'error': "You've already reported this. We'll look into it.",
        }, 409),
      );
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);

      expect(_sheet, findsNothing);
      expect(
        find.text("You've already reported this. We'll look into it."),
        findsOneWidget,
      );
    });

    testWidgets('the daily limit stays in the sheet and stops Send', (
      tester,
    ) async {
      const limit =
          'You can only send 3 reports a day. You can send another in 4 hours.';
      await _openSheet(
        tester,
        report: () =>
            jsonResponse({'code': ReportCodes.limit, 'error': limit}, 429),
      );
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);

      expect(_sheet, findsOneWidget);
      expect(find.text(limit), findsOneWidget);
      expect(_sendEnabled(tester), isFalse);
      await tester.tap(_reason('not_as_described'));
      await tester.pump();
      expect(find.text(limit), findsOneWidget);
      expect(_sendEnabled(tester), isFalse);
    });

    testWidgets('a failed send shows the error and can be tried again', (
      tester,
    ) async {
      var fail = true;
      final server = await _openSheet(
        tester,
        report: () => fail
            ? jsonResponse({'error': 'Something went wrong.'}, 500)
            : jsonResponse({
                'message': "Listing report sent. Thanks, we'll look into it.",
              }, 201),
      );
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);

      expect(find.byKey(const ValueKey('report-error')), findsOneWidget);
      expect(_sendEnabled(tester), isTrue);

      fail = false;
      await _tapSend(tester);
      expect(_sheet, findsNothing);
      expect(server.reports, hasLength(2));
    });

    testWidgets('Send shows a spinner and locks the sheet while sending', (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final answer = Completer<http.Response>();
      final api = ApiClient(client: MockClient((request) => answer.future));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ReportSheet(
              types: const [ReportType.vendor],
              listingId: 'l1',
              repository: ReportRepository(api),
            ),
          ),
        ),
      );
      await tester.tap(_reason('closed_at_pickup'));
      await tester.pump();
      await tester.tap(_send);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(_sendEnabled(tester), isFalse);
      answer.complete(jsonResponse({'error': 'Something went wrong.'}, 500));
      await tester.pumpAndSettle();
      expect(_sendEnabled(tester), isTrue);
    });

    testWidgets('a choice of food or stall switches the reasons', (
      tester,
    ) async {
      final server = await _openSheet(
        tester,
        types: const [ReportType.listing, ReportType.vendor],
        listingId: null,
        orderId: 'o1',
      );

      expect(find.text('The Food'), findsOneWidget);
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await tester.tap(find.text('The Stall'));
      await tester.pumpAndSettle();

      expect(find.text('Report Stall'), findsOneWidget);
      expect(_reason('unsafe_food'), findsNothing);
      expect(_sendEnabled(tester), isFalse);
      await tester.tap(_reason('closed_at_pickup'));
      await tester.pump();
      await _tapSend(tester);

      expect(server.reports.single, {
        'type': 'vendor',
        'reason': 'closed_at_pickup',
        'orderId': 'o1',
      });
    });

    testWidgets('the sheet opens above the tab bar, on the root navigator', (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final root = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        _app(
          _Server(),
          Scaffold(
            // A tab's own navigator above a stand-in nav bar, like the shell.
            body: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => showReportSheet(
                        context,
                        types: const [ReportType.vendor],
                        listingId: 'l1',
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
            bottomNavigationBar: const SizedBox(
              key: ValueKey('nav-bar'),
              height: 80,
              child: Text('Tabs'),
            ),
          ),
          navigatorKey: root,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(Navigator.of(tester.element(_sheet)), root.currentState);
    });

    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        testWidgets('the sheet fits at width $width and x$scale', (
          tester,
        ) async {
          await _openSheet(
            tester,
            types: const [ReportType.listing, ReportType.vendor],
            subject:
                'Mee Tarik Hand-Pulled Noodles Special Bowl · '
                'Kafe Cendana Mamak Corner Arked Meranti Lama',
            report: () => jsonResponse({
              'code': ReportCodes.limit,
              'error': 'You can only send 3 reports a day. You can send another in 4 hours.',
            }, 429),
            size: Size(width, 760),
            textScale: scale,
          );
          await tester.tap(_reason('allergen_halal_wrong'));
          await tester.pump();
          await _tapSend(tester);
          await tester.tap(_reason('other'));
          await tester.pump();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(_send);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('the Report buttons', () {
    Future<_Server> openFoodDetails(
      WidgetTester tester, {
      String? image,
    }) async {
      _setSize(tester, const Size(800, 1600));
      final server = _Server(listing: _listing(imageUrl: image));
      await tester.pumpWidget(
        _app(
          server,
          FoodDetailsPage(
            listingId: 'l1',
            onAddToCart: (context, id, quantity) async => 'Added.',
            onOrdered: (context, orders) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets(
      'Food Details offers Report Listing, and no Report Photo without one',
      (tester) async {
        await openFoodDetails(tester);
        await tester.tap(find.byKey(const ValueKey('report-menu')));
        await tester.pumpAndSettle();
        expect(find.text('Report Listing'), findsOneWidget);
        expect(find.text('Report Photo'), findsNothing);
      },
    );

    testWidgets('Report Photo on Food Details sends the listing photo', (
      tester,
    ) async {
      final server = await openFoodDetails(tester, image: 'https://cdn/m.jpg');
      await tester.tap(find.byKey(const ValueKey('report-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report Photo'));
      await tester.pumpAndSettle();

      expect(find.text('What is wrong with this photo?'), findsOneWidget);
      expect(find.text('Mee Tarik · Kafe Cendana'), findsOneWidget);
      await tester.tap(_reason('wrong_food'));
      await tester.pump();
      await _tapSend(tester);
      expect(server.reports.single, {
        'type': 'listing_photo',
        'reason': 'wrong_food',
        'listingId': 'l1',
      });
    });

    testWidgets('the stall page reports the stall through its listing', (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final server = _Server();
      await tester.pumpWidget(
        _app(
          server,
          StallPage(listingId: 'l1', listing: Listing.fromJson(_listing())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report Stall'));
      await tester.pumpAndSettle();
      await tester.tap(_reason('fake_stall'));
      await tester.pump();
      await _tapSend(tester);

      expect(server.reports.single, {
        'type': 'vendor',
        'reason': 'fake_stall',
        'listingId': 'l1',
      });
    });

    testWidgets('the vendor pane has Report Stall once the stall has loaded', (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final server = _Server();
      await tester.pumpWidget(
        _app(
          server,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showVendorPane(
                    context,
                    listing: Listing.fromJson(_listing()),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final report = find.byKey(const ValueKey('pane-report-stall'));
      await tester.ensureVisible(report);
      await tester.pumpAndSettle();
      expect(find.text('Something wrong with this stall?'), findsOneWidget);
      expect(find.text('Report it'), findsOneWidget);
      expect(tester.getSize(report).height, greaterThanOrEqualTo(48));
      await tester.tap(report);
      await tester.pumpAndSettle();
      expect(find.text('Report Stall'), findsWidgets);
      expect(find.text('Kafe Cendana'), findsWidgets);
      await tester.tap(_reason('closed_at_pickup'));
      await tester.pump();
      await _tapSend(tester);

      expect(server.reports.single['type'], 'vendor');
      expect(server.reports.single['listingId'], 'l1');
      expect(
        find.descendant(
          of: find.byType(VendorPane),
          matching: find.text(_thanks),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(_thanks),
        ),
        findsOneWidget,
      );

      Navigator.of(tester.element(find.byType(VendorPane))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(VendorPane), findsNothing);
      expect(find.text(_thanks), findsNothing);
    });

    testWidgets('the stall page ends with the same report line', (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final server = _Server();
      await tester.pumpWidget(
        _app(
          server,
          StallPage(listingId: 'l1', listing: Listing.fromJson(_listing())),
        ),
      );
      await tester.pumpAndSettle();

      final report = find.byKey(const ValueKey('stall-report-stall'));
      await tester.scrollUntilVisible(
        report,
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('stall-page')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Something wrong with this stall?'), findsOneWidget);
      expect(tester.getSize(report).height, greaterThanOrEqualTo(48));
      // The ⋮ menu's Report Stall is still there too.
      expect(find.byKey(const ValueKey('report-menu')), findsOneWidget);
      await tester.tap(report);
      await tester.pumpAndSettle();
      await tester.tap(_reason('fake_stall'));
      await tester.pump();
      await _tapSend(tester);

      expect(server.reports.single, {
        'type': 'vendor',
        'reason': 'fake_stall',
        'listingId': 'l1',
      });
    });

    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        testWidgets('the report line fits in the pane and the stall page at '
            'width $width and x$scale', (tester) async {
          _setSize(tester, Size(width, 760));
          final listing = Listing.fromJson(_listing());
          await tester.pumpWidget(
            _app(
              _Server(),
              Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () =>
                          showVendorPane(context, listing: listing),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
              textScale: scale,
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          final paneLink = find.byKey(const ValueKey('pane-report-stall'));
          await tester.ensureVisible(paneLink);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(tester.getSize(paneLink).height, greaterThanOrEqualTo(48));

          // A fresh app, so the pane isn't left open over the stall page.
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            _app(
              _Server(),
              StallPage(listingId: 'l1', listing: listing),
              textScale: scale,
            ),
          );
          await tester.pumpAndSettle();
          final pageLink = find.byKey(const ValueKey('stall-report-stall'));
          await tester.scrollUntilVisible(
            pageLink,
            200,
            scrollable: find.descendant(
              of: find.byKey(const ValueKey('stall-page')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(tester.getSize(pageLink).height, greaterThanOrEqualTo(48));
        });
      }
    }

    testWidgets('Order Details reports the food or the stall from the order', (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final server = _Server();
      await tester.pumpWidget(
        _app(server, const OrderDetailsPage(orderId: 'o1')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('order-report')));
      await tester.pumpAndSettle();
      expect(find.text('The Food'), findsOneWidget);
      expect(find.text('The Stall'), findsOneWidget);
      await tester.tap(_reason('unsafe_food'));
      await tester.pump();
      await _tapSend(tester);

      expect(server.reports.single, {
        'type': 'listing',
        'reason': 'unsafe_food',
        'orderId': 'o1',
      });
    });

    testWidgets("a vendor reports the customer from their order", (
      tester,
    ) async {
      _setSize(tester, const Size(800, 1600));
      final server = _Server();
      await tester.pumpWidget(
        _app(server, const VendorOrderDetailsPage(orderId: 'o1')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('vendor-order-report')));
      await tester.pumpAndSettle();
      expect(find.text('Report Customer'), findsOneWidget);
      expect(find.byKey(const ValueKey('report-subject')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('report-subject'))).data,
        'Muhammad Hafiz bin Ahmad',
      );
      await tester.tap(_reason('did_not_collect'));
      await tester.pump();
      await _tapSend(tester);

      expect(server.reports.single, {
        'type': 'user',
        'reason': 'did_not_collect',
        'orderId': 'o1',
      });
    });
  });
}
