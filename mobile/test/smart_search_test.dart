import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/auth/presentation/providers/auth_provider.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/data/recent_searches.dart';
import 'package:savespoon/features/listings/data/saved_filters.dart';
import 'package:savespoon/features/listings/domain/search_filters.dart';
import 'package:savespoon/features/listings/presentation/pages/search_page.dart';
import 'package:savespoon/features/listings/presentation/widgets/understood_note.dart';
import 'package:savespoon/features/listings/presentation/providers/listing_changes.dart';

import 'helpers.dart';

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

Map<String, dynamic> _listing({
  String id = 'l1',
  String title = 'Roti Bakar',
  String stallName = 'Roti Bakar Kak Ina',
}) => {
  '_id': id,
  'title': title,
  'category': 'Snacks',
  'isHalal': true,
  'originalPrice': 4,
  'discountedPrice': 2,
  'quantityAvailable': 5,
  'pickupStart': _inHours(-1),
  'pickupEnd': _inHours(3),
  'allergens': const <String>[],
  'otherAllergens': const <String>[],
  'status': 'active',
  'stallName': stallName,
  'location': [103.6372, 1.5578],
};

class _NoRecent implements RecentSearchStore {
  @override
  Future<List<String>> read(String accountId) async => const [];

  @override
  Future<void> write(String accountId, List<String> searches) async {}
}

class _Server {
  Map<String, dynamic> understood = {
    'source': 'ai',
    'keyword': 'roti',
    'filters': {'halal': '1', 'avoid': 'egg', 'card': '1', 'sort': 'nearest'},
    'place': {
      'id': 'fc',
      'name': 'FC',
      'lat': 1.564,
      'lng': 103.638,
      'within': 500,
    },
    'nearMe': false,
    'needsLocation': false,
    'cantFilter': <String>[],
  };
  List<Map<String, dynamic>> stalls = const [];
  bool fail = false;
  bool noKeywordResults = false;
  bool noSmartResults = false;
  bool unreadable = false;
  Completer<void>? hold;
  final List<Uri> smart = [];
  final List<Uri> searches = [];

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (path.endsWith('/smart-search')) {
      smart.add(request.url);
      await hold?.future;
      if (fail) return jsonResponse({'error': 'Server is down'}, 500);
      return jsonResponse({
        'understood': unreadable ? null : understood,
        'listings': noSmartResults ? const [] : [_listing()],
        'hasMore': false,
        'otherStalls': const [],
        'stalls': stalls,
      });
    }
    if (path.endsWith('/search')) {
      searches.add(request.url);
      return jsonResponse({
        'listings': noKeywordResults ? const [] : [_listing()],
        'hasMore': false,
        'otherStalls': const [],
        'stalls': const [],
      });
    }
    if (path.contains('/stall') || path.endsWith('/vendor')) {
      return jsonResponse({'error': 'Not used here'}, 404);
    }
    return jsonResponse({'listings': []});
  }
}

Future<void> _pump(WidgetTester tester, _Server server) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) =>
            Scaffold(body: SearchPage(store: _NoRecent())),
      ),
      GoRoute(
        path: '/customer/stall/:id',
        builder: (context, state) =>
            Scaffold(body: Text('Stall of ${state.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        Provider<ListingRepository>(
          create: (_) =>
              ListingRepository(ApiClient(client: MockClient(server.handle))),
        ),
        ChangeNotifierProvider<ListingChanges>(create: (_) => ListingChanges()),
        favouritesProvider(server.handle),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _box => find.byKey(const ValueKey('search-box'));

Future<void> _submit(WidgetTester tester, String text) async {
  await tester.enterText(_box, text);
  await tester.pump(SearchPage.typingPause);
  await tester.pumpAndSettle();
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Future<void> _removeChip(WidgetTester tester, String key) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(ValueKey('active-filter-$key')),
      matching: find.byIcon(Icons.close),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(SessionSearchFilterStore.clear);

  testWidgets('typing keeps the keyword search; Search reads a sentence', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server);

    await _submit(tester, 'roti bakar');
    expect(server.smart, isEmpty, reason: 'two words stay a keyword search');

    await _submit(tester, 'halal roti near FC no egg by card');
    expect(server.smart, hasLength(1));
    expect(
      server.smart.single.queryParameters['q'],
      'halal roti near FC no egg by card',
    );
    expect(
      server.searches.every((url) => url.queryParameters['q'] != null),
      isTrue,
    );
  });

  testWidgets('a typed sentence with no results asks for the Search key', (
    tester,
  ) async {
    final server = _Server()..noKeywordResults = true;
    await _pump(tester, server);

    await tester.enterText(_box, 'roti from kak');
    await tester.pump(SearchPage.typingPause);
    await tester.pumpAndSettle();
    expect(
      find.text('Press Search to let SaveSpoon AI read your sentence.'),
      findsOneWidget,
    );

    await tester.enterText(_box, 'roti kak');
    await tester.pump(SearchPage.typingPause);
    await tester.pumpAndSettle();
    expect(
      find.text('Try another word, or check the spelling.'),
      findsOneWidget,
    );
  });

  testWidgets('a sentence read as just its words shows no AI note', (
    tester,
  ) async {
    final server = _Server()
      ..understood = {
        'source': 'ai',
        'keyword': 'aaaa bbbb cccc',
        'filters': <String, String>{},
      };
    await _pump(tester, server);

    await _submit(tester, 'aaaa bbbb cccc');

    expect(find.text('Roti Bakar'), findsOneWidget);
    expect(find.text('Understood by SaveSpoon AI'), findsNothing);
  });

  testWidgets('notes about what could not be used have an info icon', (
    tester,
  ) async {
    final server = _Server()
      ..understood = {
        'source': 'ai',
        'keyword': 'kuih',
        'filters': <String, String>{},
        'cantFilter': ['mango'],
      };
    await _pump(tester, server);

    await _submit(tester, 'kuih without mango please');

    final line = find.text(
      "Can't filter out mango yet, so check each item's allergens.",
    );
    expect(line, findsOneWidget);
    expect(
      find.descendant(
        of: find.ancestor(of: line, matching: find.byType(Row)).first,
        matching: find.byIcon(Icons.info_outline),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a sentence that finds nothing shows no AI note', (tester) async {
    final server = _Server()..noSmartResults = true;
    await _pump(tester, server);

    await _submit(tester, 'halal roti near FC no egg by card');

    expect(find.text('Understood by SaveSpoon AI'), findsNothing);
    expect(find.text('"roti"'), findsOneWidget);
    expect(find.textContaining('No results for'), findsOneWidget);
  });

  testWidgets('a turning sparkle shows while the AI reads the sentence', (
    tester,
  ) async {
    final server = _Server()..hold = Completer<void>();
    await _pump(tester, server);

    await tester.enterText(_box, 'halal roti near FC');
    await tester.pump(SearchPage.typingPause);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('SaveSpoon AI is reading your search…'),
      findsNothing,
      reason: 'a quick answer shows no sparkle',
    );
    await tester.pump(AiReading.showAfter);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('SaveSpoon AI is reading your search…'), findsOneWidget);
    expect(find.byType(RotationTransition), findsWidgets);

    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('SaveSpoon AI is reading your search…'), findsNothing);
    expect(find.text('Understood by SaveSpoon AI'), findsOneWidget);
  });

  testWidgets('what the sentence asked for shows as chips', (tester) async {
    final server = _Server();
    await _pump(tester, server);

    await _submit(tester, 'halal roti near FC no egg by card');

    expect(find.text('Understood by SaveSpoon AI'), findsOneWidget);
    expect(find.text('"roti"'), findsOneWidget);
    expect(find.text('Near FC'), findsOneWidget);
    expect(find.text('Halal Only'), findsOneWidget);
    expect(find.text('Avoid Egg'), findsOneWidget);
    expect(find.text('Takes Card'), findsOneWidget);
    expect(find.text('Nearest'), findsNothing);
    expect(find.text('Nearest to FC'), findsOneWidget);
    expect(find.text('Roti Bakar'), findsOneWidget);
  });

  testWidgets('changing a chip searches again with the keyword, not the AI', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server);
    await _submit(tester, 'halal roti near FC no egg by card');

    await _removeChip(tester, 'halal');
    final changed = server.searches.last.queryParameters;
    expect(changed['q'], 'roti');
    expect(changed['halal'], isNull);
    expect(changed['avoid'], 'egg');
    expect(changed['card'], '1');
    expect(changed['sort'], 'nearest');
    expect(changed['lat'], '1.564');
    expect(changed['lng'], '103.638');
    expect(changed['within'], '500');
    expect(server.smart, hasLength(1));

    await _removeChip(tester, 'sort');
    expect(find.text('Near FC'), findsNothing);
    expect(server.searches.last.queryParameters['lat'], isNull);
    expect(server.searches.last.queryParameters['within'], isNull);

    await _removeChip(tester, 'keyword');
    expect(find.text('"roti"'), findsNothing);
    expect(server.searches.last.queryParameters['q'], isNull);
    expect(server.searches.last.queryParameters['card'], '1');
  });

  testWidgets('changing the sentence takes its filters away', (tester) async {
    final server = _Server();
    await _pump(tester, server);
    await _submit(tester, 'halal roti near FC no egg by card');

    await tester.enterText(_box, 'halal roti near FC no egg');
    await tester.pump(SearchPage.typingPause);
    await tester.pumpAndSettle();

    expect(find.text('Halal Only'), findsNothing);
    expect(find.text('Understood by SaveSpoon AI'), findsNothing);
    expect(server.searches.last.queryParameters['halal'], isNull);

    await _submit(tester, 'halal roti near FC no egg by card');
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Takes Card'), findsNothing);
    expect(find.text('Browse by Category'), findsOneWidget);
  });

  testWidgets(
    'the word rules add no line, but what they could not filter is explained',
    (tester) async {
      final server = _Server()
        ..understood = {
          'source': 'rules',
          'keyword': 'rojak',
          'filters': <String, String>{},
          'place': null,
          'nearMe': false,
          'needsLocation': true,
          'cantFilter': ['mango'],
        };
      await _pump(tester, server);

      await _submit(tester, 'rojak near me without mango');

      expect(find.textContaining('Basic search'), findsNothing);
      expect(find.text('Understood by SaveSpoon AI'), findsNothing);
      expect(
        find.text(
          "Can't filter out mango yet, so check each item's allergens.",
        ),
        findsOneWidget,
      );
      expect(find.text('Turn on location to sort by nearest.'), findsOneWidget);
    },
  );

  testWidgets('when SaveSpoon AI fails, the words are searched with a note', (
    tester,
  ) async {
    final server = _Server()..fail = true;
    await _pump(tester, server);

    await _submit(tester, 'halal roti near FC');
    expect(find.text('Server is down'), findsNothing);
    expect(server.searches, isNotEmpty);
    expect(find.text('Roti Bakar'), findsOneWidget);
    expect(find.text(SearchPage.aiFallbackNote), findsOneWidget);

    server.fail = false;
    await _submit(tester, 'halal roti near FC');
    expect(find.text(SearchPage.aiFallbackNote), findsNothing);
    expect(find.text('Roti Bakar'), findsOneWidget);
  });

  testWidgets('an answer that cannot be read still searches the words', (
    tester,
  ) async {
    final server = _Server()..unreadable = true;
    await _pump(tester, server);

    await _submit(tester, 'roti from kak ina');

    expect(server.searches.last.queryParameters['q'], 'roti from kak ina');
    expect(find.text('Roti Bakar'), findsOneWidget);
  });

  testWidgets('the Stalls row shows named stalls and opens a stall page', (
    tester,
  ) async {
    final server = _Server()
      ..stalls = [
        {
          'stallName': 'Roti Bakar Kak Ina',
          'verified': true,
          'itemsOnSale': 3,
          'photoUrl': null,
          'listing': _listing(id: 's1'),
        },
        {
          'stallName': 'Kak Ina Kiosk',
          'verified': false,
          'itemsOnSale': 1,
          'listing': _listing(id: 's2', stallName: 'Kak Ina Kiosk'),
        },
      ];
    await _pump(tester, server);

    await _submit(tester, 'roti from kak ina');

    expect(find.text('Stalls'), findsOneWidget);
    expect(find.byKey(const ValueKey('stall-card-s1')), findsOneWidget);
    expect(find.text('3 items on sale'), findsOneWidget);
    expect(find.text('1 item on sale'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Stalls')).dy,
      lessThan(tester.getTopLeft(find.text('Nearest to FC')).dy),
    );

    await tester.tap(find.byKey(const ValueKey('stall-card-s2')));
    await tester.pumpAndSettle();
    expect(find.text('Stall of s2'), findsOneWidget);
  });

  testWidgets('Takes Card can be chosen in the filter sheet', (tester) async {
    final server = _Server();
    await _pump(tester, server);
    await _submit(tester, 'roti');

    await tester.tap(find.byKey(const ValueKey('filter-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-takes-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(server.searches.last.queryParameters['card'], '1');
    expect(find.text('Takes Card'), findsOneWidget);
  });

  test('filters read from a query keep only known values', () {
    final filters = SearchFilters.fromQuery({
      'category': 'Rice,Pizza',
      'halal': '1',
      'maxPrice': '3.50',
      'avoid': 'egg,mango',
      'card': '1',
      'sort': 'price_asc',
      'openNow': 'yes',
    });
    expect(filters.categories, {'Rice'});
    expect(filters.halalOnly, isTrue);
    expect(filters.maxPrice, 3.5);
    expect(filters.avoid, {'egg'});
    expect(filters.takesCard, isTrue);
    expect(filters.openNow, isFalse);
    expect(filters.sort, SearchSort.priceLowToHigh);
    expect(filters.toQuery()['card'], '1');
    expect(SearchFilters.fromQuery({'maxPrice': '25'}).maxPrice, isNull);
  });
}
