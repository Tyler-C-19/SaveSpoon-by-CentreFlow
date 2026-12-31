import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/pickup_times.dart';
import 'package:savespoon/features/listings/presentation/pages/add_listing_page.dart';

// Shared by the pickup day and repeat tests of the listing forms.
final DateTime morning = DateTime(2026, 11, 6, 10);
final DateTime lateNight = DateTime(2026, 11, 6, 23, 40);

Map<String, dynamic> listingJson({
  DateTime? start,
  DateTime? end,
  Map<String, dynamic>? repeat,
  int stock = 6,
}) => {
  '_id': 'l1',
  'title': 'Nasi Lemak',
  'category': 'Rice',
  'isHalal': true,
  'originalPrice': 8,
  'discountedPrice': 4.5,
  'quantityAvailable': stock,
  'soldCount': 4,
  'pickupStart': (start ?? DateTime(2026, 11, 6, 18)).toUtc().toIso8601String(),
  'pickupEnd': (end ?? DateTime(2026, 11, 6, 20)).toUtc().toIso8601String(),
  'allergens': <String>[],
  'otherAllergens': <String>[],
  'status': 'active',
  'repeat': ?repeat,
};

http.Response jsonReply(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

class SentRequest {
  SentRequest(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
}

// Records every request and answers with [listing] (or what was sent back for
// a new listing).
MockClient fakeListingServer(
  List<SentRequest> sent,
  Map<String, dynamic> listing, {
  int activeOrders = 0,
  bool repeatFails = false,
}) => MockClient((request) async {
  final body = request.body.isEmpty
      ? null
      : jsonDecode(request.body) as Map<String, dynamic>;
  sent.add(SentRequest(request.method, request.url.path, body));
  if (request.url.path == '/api/listings/mine') {
    return jsonReply({'listings': <Object>[]});
  }
  if (request.url.path.endsWith('/sales')) {
    return jsonReply({'previouslySold': <String, Object>{}});
  }
  if (request.method == 'GET') {
    return jsonReply({
      'listing': listing,
      'pastSold': 0,
      'activeOrderCount': activeOrders,
    });
  }
  if (request.method == 'PUT') {
    if (repeatFails) return jsonReply({'error': 'Server is busy.'}, 500);
    final repeat = body!['days'] is List && (body['days'] as List).isEmpty
        ? null
        : body;
    return jsonReply({
      'listing': {...listingJson(repeat: repeat)},
    });
  }
  return jsonReply({'listing': listing, 'pastSold': 0}, 201);
});

Future<List<Object?>> pumpRouted(
  WidgetTester tester,
  MockClient client,
  Widget Function() page, {
  Size size = const Size(1200, 3400),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = <Object?>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => results.add(await context.push('/page')),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
      GoRoute(path: '/page', builder: (context, state) => page()),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    Provider<ListingRepository>(
      create: (_) => ListingRepository(ApiClient(client: client)),
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return results;
}

Future<void> fillListingForm(WidgetTester tester) async {
  await tester.enterText(find.bySemanticsLabel('Item name'), 'Nasi Lemak');
  await tester.enterText(find.bySemanticsLabel('Original (RM)'), '8');
  await tester.enterText(
    find.bySemanticsLabel('Price after discount (RM)'),
    '4.50',
  );
  await tester.enterText(find.bySemanticsLabel('Stock'), '6');
  await tester.tap(find.text('Rice'));
  await tester.tap(find.text('Yes'));
  await tester.pumpAndSettle();
}

AddListingPage addListingPage(DateTime now) => AddListingPage(
  now: () => now,
  timePicker: (context, initial) async => initial,
);

PickupDay shownPickupDay(WidgetTester tester) => tester
    .widget<SegmentedButton<PickupDay>>(
      find.byKey(const ValueKey('pickup-day')),
    )
    .selected
    .single;

DateTime sentTime(SentRequest sent, String field) =>
    DateTime.parse(sent.body![field] as String).toLocal();
