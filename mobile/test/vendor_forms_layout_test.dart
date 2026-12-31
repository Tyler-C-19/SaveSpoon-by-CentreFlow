import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/auth/domain/auth_user.dart';
import 'package:savespoon/features/auth/presentation/providers/auth_provider.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/pickup_times.dart';
import 'package:savespoon/features/listings/presentation/pages/add_listing_page.dart';
import 'package:savespoon/features/listings/presentation/pages/vendor_listings_page.dart';
import 'package:savespoon/features/sales/domain/sales_summary.dart';
import 'package:savespoon/features/sales/presentation/widgets/sales_widgets.dart';
import 'package:savespoon/features/seller_profile/data/vendor_repository.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/profile_banner.dart';

import 'listing_form_helpers.dart';

Future<void> _pumpAt(
  WidgetTester tester,
  Widget page, {
  double width = 411,
  double height = 2400,
  double scale = 1,
  http.Client? client,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<ListingRepository>(
      create: (_) => ListingRepository(
        ApiClient(client: client ?? fakeListingServer([], listingJson())),
      ),
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Session extends AuthProvider {
  bool ended = false;

  @override
  AuthStatus get status =>
      ended ? AuthStatus.unauthenticated : AuthStatus.authenticated;

  @override
  AuthUser? get user => ended
      ? null
      : AuthUser.fromJson(const {
          '_id': 'v1',
          'name': 'Pak Din',
          'email': 'vendor@example.com',
          'role': 'vendor',
        });
}

void main() {
  group('Add a Listing', () {
    testWidgets('SaveSpoon AI with no item name shows the error under the '
        'name, scrolled into view', (tester) async {
      await _pumpAt(tester, AddListingPage(now: () => morning), height: 800);
      await tester.ensureVisible(find.text('SaveSpoon AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SaveSpoon AI'));
      await tester.pumpAndSettle();
      final error = find.descendant(
        of: find.byType(InputDecorator).first,
        matching: find.text('Item name must be 2 to 50 characters.'),
      );
      expect(error, findsOneWidget);
      final rect = tester.getRect(error);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(800));
    });
  });

  group('Listings tab', () {
    testWidgets('a failed load keeps Try Again above the nav bar at 360 x2.0', (
      tester,
    ) async {
      await _pumpAt(
        tester,
        Scaffold(
          extendBody: true,
          body: const VendorListingsPage(),
          bottomNavigationBar: const SizedBox(
            key: ValueKey('nav'),
            height: 100,
          ),
        ),
        width: 360,
        height: 640,
        scale: 2,
        client: MockClient(
          (_) async => http.Response(
            '{bad',
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      final retry = tester.getRect(find.text('Try Again'));
      final nav = tester.getRect(find.byKey(const ValueKey('nav')));
      expect(retry.bottom, lessThanOrEqualTo(nav.top));
      expect(tester.takeException(), isNull);
    });
  });

  group('sales figures', () {
    testWidgets('counts get separators and a short amount is read in full', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpAt(
        tester,
        Scaffold(
          body: SalesFigureGrid(
            figures: periodFigures(
              const SalesSummary(
                period: SalesPeriod.month,
                sales: 1286505,
                itemsSold: 12840,
              ),
            ),
          ),
        ),
      );
      expect(find.text('12,840'), findsOneWidget);
      expect(find.text('RM 1.3M'), findsOneWidget);
      expect(find.bySemanticsLabel('RM 1,286,505.00'), findsOneWidget);
      handle.dispose();
    });
  });

  group('after the second check', () {
    MockClient saveFails(int status) => MockClient((request) async {
      if (request.method == 'GET') {
        return jsonReply({'listings': <Object>[]});
      }
      return jsonReply({'error': 'Nope.'}, status);
    });

    Future<void> fillAndSave(WidgetTester tester) async {
      await tester.enterText(find.bySemanticsLabel('Item name'), 'Nasi Lemak');
      await tester.enterText(find.bySemanticsLabel('Original (RM)'), '8');
      await tester.enterText(
        find.bySemanticsLabel('Price after discount (RM)'),
        '4.50',
      );
      await tester.enterText(find.bySemanticsLabel('Stock'), '6');
      await tester.tap(find.text('Rice'));
      await tester.tap(find.text('Yes'));
      await tester.ensureVisible(find.text('Save Listing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Listing'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'a server failure on Save shows the slim strip with Try Again',
      (tester) async {
        await _pumpAt(
          tester,
          AddListingPage(now: () => morning),
          client: saveFails(500),
        );
        await fillAndSave(tester);
        expect(find.byTooltip('Try Again'), findsOneWidget);
        expect(find.textContaining('Nope.'), findsOneWidget);
      },
    );

    testWidgets('what was typed comes back after the session ends on Save', (
      tester,
    ) async {
      await _pumpAt(
        tester,
        AddListingPage(now: () => morning),
        client: saveFails(401),
      );
      await tester.ensureVisible(find.text('Tomorrow'));
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      await fillAndSave(tester);
      await tester.pumpWidget(const SizedBox());
      await _pumpAt(tester, AddListingPage(now: () => morning));
      Set<Object?> day() => tester
          .widget<SegmentedButton<PickupDay>>(
            find.byType(SegmentedButton<PickupDay>),
          )
          .selected;
      expect(day(), {PickupDay.tomorrow});
      expect(find.byKey(const ValueKey('kept-draft-note')), findsOneWidget);
      expect(find.text('Nasi Lemak'), findsOneWidget);
      await tester.tap(find.text('Start Over'));
      await tester.pumpAndSettle();
      expect(find.text('Nasi Lemak'), findsNothing);
      expect(day(), {PickupDay.today});
    });

    testWidgets('what was typed comes back when the session ends before Save, '
        'but not after leaving', (tester) async {
      final session = _Session();
      addTearDown(session.dispose);
      Future<void> open() => _pumpAt(
        tester,
        ChangeNotifierProvider<AuthProvider>.value(
          value: session,
          child: AddListingPage(now: () => morning),
        ),
      );
      final note = find.byKey(const ValueKey('kept-draft-note'));

      await open();
      await tester.enterText(find.bySemanticsLabel('Item name'), 'Kuih Seri');
      await tester.pumpWidget(const SizedBox());
      await open();
      expect(note, findsNothing);

      await tester.enterText(find.bySemanticsLabel('Item name'), 'Kuih Seri');
      await tester.ensureVisible(find.byKey(const ValueKey('repeat-switch')));
      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pumpAndSettle();
      session.ended = true;
      await tester.pumpWidget(const SizedBox());
      session.ended = false;
      await open();
      expect(note, findsOneWidget);
      expect(find.text('Kuih Seri'), findsOneWidget);
      final repeat = find.byKey(const ValueKey('repeat-switch'));
      expect(tester.widget<Switch>(repeat).value, isTrue);
    });

    testWidgets('tapping the description banner opens its form', (
      tester,
    ) async {
      await tester.pumpWidget(
        Provider<VendorRepository>(
          create: (_) => VendorRepository(
            ApiClient(
              client: MockClient(
                (_) async => jsonReply({
                  'vendor': {'description': ''},
                }),
              ),
            ),
          ),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ProfileBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Dismiss'), findsOneWidget);
      await tester.tap(find.textContaining('Add a description'));
      await tester.pumpAndSettle();
      expect(find.text('Stall Description'), findsOneWidget);
    });
  });
}
