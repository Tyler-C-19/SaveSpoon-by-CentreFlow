// My Profile > Payment, with the default payment method and saved cards, on its
// own page. Stripe's sheet is faked and the server is a MockClient, so nothing
// reaches Stripe.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/features/auth/presentation/providers/auth_provider.dart';
import 'package:savespoon/features/home/presentation/widgets/role_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/payments/data/card_payments.dart';
import 'package:savespoon/features/payments/data/card_sheet.dart';
import 'package:savespoon/features/payments/data/payment_repository.dart';
import 'package:savespoon/features/payments/domain/payment.dart';
import 'package:savespoon/features/payments/presentation/card_checkout.dart';
import 'package:savespoon/features/auth/presentation/pages/splash_page.dart';
import 'package:savespoon/features/payments/presentation/pages/payment_settings_page.dart';
import 'package:savespoon/features/payments/presentation/widgets/payment_settings_section.dart';
import 'package:savespoon/main.dart';

import 'helpers.dart';

class _SetupSheet implements CardSheet {
  _SetupSheet(this.result);

  CardSheetResult result;
  final List<CardSetup> setups = [];

  @override
  Future<CardSheetResult> present(
    PaymentStart start, {
    bool pick = false,
  }) async => result;

  @override
  Future<CardSheetResult> presentSetup(CardSetup setup) async {
    setups.add(setup);
    return result;
  }

  @override
  Future<CardSheetResult> confirm() async => result;
}

Map<String, dynamic> _card(String id, {String last4 = '4242'}) => {
  'id': id,
  'brand': 'visa',
  'last4': last4,
  'expMonth': 4,
  'expYear': 2031,
};

// The saved-cards endpoints over a list the test can change.
// A saved card's name, shown as its logo and "•••• 4242", or
// in words where there's no logo or in the summary.
Finder _cardText(String title) => find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      (widget.data == title || widget.semanticsLabel == title),
);

class _CardServer {
  _CardServer(this.cards, {this.failList = false, this.listReply});

  final List<Map<String, dynamic>> cards;
  bool failList;
  // Answers the card list with this instead.
  http.Response? listReply;
  final List<http.Request> requests = [];

  ApiClient api() => ApiClient(
    client: MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (request.method == 'GET' && path == '/api/payments/cards') {
        if (failList) return jsonResponse({'error': 'Stripe is down'}, 502);
        if (listReply case final reply?) return reply;
        return jsonResponse({'cards': cards});
      }
      if (request.method == 'POST' && path == '/api/payments/cards/setup') {
        return jsonResponse({
          'setup': {
            'setupIntentId': 'seti_1',
            'clientSecret': 'seti_1_secret',
            'customerId': 'cus_1',
            'ephemeralKey': 'ek_1',
          },
        }, 201);
      }
      if (request.method == 'DELETE' &&
          path.startsWith('/api/payments/cards/')) {
        final id = path.split('/').last;
        cards.removeWhere((card) => card['id'] == id);
        return jsonResponse({'removed': id});
      }
      return jsonResponse({}, 404);
    }),
  );

  List<String> get calls => [
    for (final r in requests) '${r.method} ${r.url.path}',
  ];
}

Future<CardPayments> _pump(
  WidgetTester tester, {
  required _CardServer server,
  _SetupSheet? sheet,
  MemoryMethodStore? store,
  double width = 411,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final payments = CardPayments(
    sheet:
        sheet ?? _SetupSheet(const CardSheetResult(CardSheetOutcome.completed)),
    repository: PaymentRepository(server.api()),
    store: store ?? MemoryMethodStore(),
  );
  await payments.load();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 1400),
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: PaymentSettingsSection(payments: payments),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return payments;
}

void main() {
  group('default payment method', () {
    test('Last used starts on the last method; the others always start on '
        'theirs, and card falls back where it can\'t pay', () async {
      final payments = CardPayments(
        sheet: _SetupSheet(const CardSheetResult(CardSheetOutcome.completed)),
        repository: PaymentRepository(_CardServer([]).api()),
        store: MemoryMethodStore('card'),
      );
      await payments.load();
      expect(payments.defaultMethod, DefaultMethod.lastUsed);
      expect(payments.startMethod, PaymentMethod.card);

      await payments.setDefault(DefaultMethod.payAtPickup);
      expect(payments.startMethod, PaymentMethod.payAtPickup);

      await payments.remember(PaymentMethod.payAtPickup);
      await payments.setDefault(DefaultMethod.card);
      expect(payments.startMethod, PaymentMethod.card);
      expect(startingMethod(payments, cardOk: true), PaymentMethod.card);
      expect(
        startingMethod(payments, cardOk: false),
        PaymentMethod.payAtPickup,
      );
    });

    test('the choice is kept on the phone and read back on start', () async {
      final store = MemoryMethodStore();
      final api = PaymentRepository(_CardServer([]).api());
      final sheet = _SetupSheet(
        const CardSheetResult(CardSheetOutcome.completed),
      );
      await CardPayments(
        sheet: sheet,
        repository: api,
        store: store,
      ).setDefault(DefaultMethod.card);

      final again = CardPayments(sheet: sheet, repository: api, store: store);
      await again.load();
      expect(again.defaultMethod, DefaultMethod.card);
      expect(DefaultMethod.from('nonsense'), DefaultMethod.lastUsed);
    });

    testWidgets('the section offers the three choices and saves a tap', (
      tester,
    ) async {
      final payments = await _pump(
        tester,
        server: _CardServer([]),
        store: MemoryMethodStore('card'),
      );
      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Last Used'), findsOneWidget);
      expect(find.text('Pay at Pickup'), findsOneWidget);
      expect(find.text('Card Payment'), findsOneWidget);
      expect(find.textContaining('(Card Payment)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('default-pay_at_pickup')));
      await tester.pumpAndSettle();
      expect(payments.defaultMethod, DefaultMethod.payAtPickup);
    });
  });

  group('saved cards', () {
    test('a card reads as brand, last 4 and expiry', () {
      final card = SavedCard.fromJson(_card('pm_1'));
      expect(card.title, 'Visa •••• 4242');
      expect(card.expiry, 'Expires 04/31');
      expect(
        SavedCard.fromJson({'id': 'pm_2', 'brand': 'weird'}).title,
        'Card •••• ',
      );
    });

    testWidgets('lists the customer\'s cards', (tester) async {
      await _pump(
        tester,
        server: _CardServer([_card('pm_1'), _card('pm_2', last4: '1881')]),
      );
      expect(_cardText('Visa •••• 4242'), findsOneWidget);
      expect(_cardText('Visa •••• 1881'), findsOneWidget);
      expect(find.text('Expires 04/31'), findsNWidgets(2));
      expect(find.text(cardsNote), findsOneWidget);
    });

    testWidgets('with none, it says how to add one', (tester) async {
      await _pump(tester, server: _CardServer([]));
      expect(find.byKey(const ValueKey('no-saved-cards')), findsOneWidget);
    });

    testWidgets('Remove asks first, then removes only that card', (
      tester,
    ) async {
      final server = _CardServer([_card('pm_1'), _card('pm_2', last4: '1881')]);
      await _pump(tester, server: server);

      await tester.tap(find.byKey(const ValueKey('remove-card-pm_1')));
      await tester.pumpAndSettle();
      expect(find.text('Remove Visa ••••\u00A04242?'), findsOneWidget);
      await tester.tap(find.text('Keep Card'));
      await tester.pumpAndSettle();
      expect(server.calls, isNot(contains('DELETE /api/payments/cards/pm_1')));

      await tester.tap(find.byKey(const ValueKey('remove-card-pm_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-remove-card')));
      await tester.pumpAndSettle();
      expect(server.calls, contains('DELETE /api/payments/cards/pm_1'));
      expect(_cardText('Visa •••• 4242'), findsNothing);
      expect(_cardText('Visa •••• 1881'), findsOneWidget);
      expect(find.text(cardRemovedMessage), findsOneWidget);
    });

    testWidgets('Add Card opens the sheet in setup mode and shows the new '
        'card', (tester) async {
      final server = _CardServer([]);
      final sheet = _SetupSheet(
        const CardSheetResult(CardSheetOutcome.completed),
      );
      await _pump(tester, server: server, sheet: sheet);

      server.cards.add(_card('pm_new', last4: '0005'));
      await tester.tap(find.byKey(const ValueKey('add-card')));
      await tester.pumpAndSettle();

      expect(sheet.setups.single.clientSecret, 'seti_1_secret');
      expect(sheet.setups.single.customerId, 'cus_1');
      expect(server.calls, contains('POST /api/payments/cards/setup'));
      expect(_cardText('Visa •••• 0005'), findsOneWidget);
      expect(find.text(cardSavedMessage), findsOneWidget);
    });

    testWidgets('closing the setup sheet saves nothing and says nothing', (
      tester,
    ) async {
      await _pump(
        tester,
        server: _CardServer([]),
        sheet: _SetupSheet(const CardSheetResult(CardSheetOutcome.cancelled)),
      );
      await tester.tap(find.byKey(const ValueKey('add-card')));
      await tester.pumpAndSettle();
      expect(find.text(cardSavedMessage), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a refused card shows Stripe\'s message', (tester) async {
      await _pump(
        tester,
        server: _CardServer([]),
        sheet: _SetupSheet(
          const CardSheetResult(
            CardSheetOutcome.failed,
            message: 'Your card was declined.',
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('add-card')));
      await tester.pumpAndSettle();
      expect(
        find.text("Couldn't add the card. Your card was declined."),
        findsOneWidget,
      );
    });

    for (final (name, reply) in [
      ('an unreadable reply', http.Response('{not json', 200)),
      ('an empty reply', http.Response('', 200)),
      ('a 404', jsonResponse({'error': 'Not found.'}, 404)),
    ]) {
      testWidgets('$name says the cards could not load, not offline', (
        tester,
      ) async {
        await _pump(tester, server: _CardServer([], listReply: reply));
        expect(
          find.text("$cardsLoadFailed $cardsGenericReason"),
          findsOneWidget,
        );
        expect(find.text(cardsOfflineNote), findsNothing);
      });
    }

    testWidgets('a failed load offers Try Again', (tester) async {
      final server = _CardServer([_card('pm_1')], failList: true);
      await _pump(tester, server: server);
      expect(find.byKey(const ValueKey('cards-error')), findsOneWidget);
      // Add Card waits until the cards load; retry is on the row.
      expect(
        tester
            .widget<OutlinedButton>(
              find.ancestor(
                of: find.text('Add Card'),
                matching: find.byWidgetPredicate((w) => w is OutlinedButton),
              ),
            )
            .onPressed,
        isNull,
      );

      server.failList = false;
      await tester.tap(find.byKey(const ValueKey('cards-retry')));
      await tester.pumpAndSettle();
      expect(_cardText('Visa •••• 4242'), findsOneWidget);
    });
  });

  group('in My Profile', () {
    // The whole app, signed in as a customer, on the Profile tab.
    Future<void> openProfile(
      WidgetTester tester, {
      CardSheet? sheet,
      Completer<void>? holdCards,
    }) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final user = {...userJson, 'role': 'customer', 'phone': '012-3456789'};
      await tester.pumpWidget(
        SaveSpoonApp(
          storage: FakeTokenStorage(token: 'saved', userJson: jsonEncode(user)),
          cardSheet: sheet,
          googleAuth: FakeGoogleAuth(),
          positionSource: FakePositionSource(),
          httpClient: MockClient((request) async {
            final path = request.url.path;
            if (path == '/api/auth/me') return jsonResponse({'user': user});
            if (path == '/api/users/me') {
              return jsonResponse({
                'user': {...user, 'hasPassword': true},
              });
            }
            if (path == '/api/payments/cards') {
              await holdCards?.future;
              return jsonResponse({
                'cards': [_card('pm_1')],
              });
            }
            if (path == '/api/cart') {
              return jsonResponse({
                'cart': {'items': [], 'total': 0, 'warnings': []},
              });
            }
            if (path.startsWith('/api/listings') ||
                path == '/api/orders/again') {
              return jsonResponse({'listings': []});
            }
            if (path == '/api/favourites/ids') {
              return jsonResponse({'listingIds': []});
            }
            return jsonResponse({});
          }),
        ),
      );
      await tester.pump();
      await tester.pump(SplashPage.displayTime);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ProfileChip));
      await tester.pumpAndSettle();
    }

    testWidgets('logging out forgets the saved cards', (tester) async {
      await openProfile(
        tester,
        sheet: _SetupSheet(const CardSheetResult(CardSheetOutcome.completed)),
      );
      final page = tester.element(
        find.byKey(const ValueKey('payment-summary')),
      );
      final payments = page.read<CardPayments?>()!;
      expect(payments.savedCards, hasLength(1));

      await page.read<AuthProvider>().logout();
      await tester.pumpAndSettle();
      expect(payments.savedCards, isNull);
    });

    testWidgets('cards that arrive after logging out are not kept', (
      tester,
    ) async {
      final hold = Completer<void>();
      await openProfile(
        tester,
        sheet: _SetupSheet(const CardSheetResult(CardSheetOutcome.completed)),
        holdCards: hold,
      );
      final page = tester.element(
        find.byKey(const ValueKey('payment-summary')),
      );
      final payments = page.read<CardPayments?>()!;

      await page.read<AuthProvider>().logout();
      await tester.pumpAndSettle();
      hold.complete();
      await tester.pumpAndSettle();
      expect(payments.savedCards, isNull);
    });

    testWidgets('a customer sees a Payment summary; the pencil opens the '
        'Payment page', (tester) async {
      await openProfile(
        tester,
        sheet: _SetupSheet(const CardSheetResult(CardSheetOutcome.completed)),
      );
      expect(find.byKey(const ValueKey('payment-summary')), findsOneWidget);
      expect(find.byKey(const ValueKey('payment-settings')), findsNothing);
      expect(find.text('Last Used (Pay at Pickup)'), findsOneWidget);
      expect(_cardText('Visa •••• 4242'), findsOneWidget);
      // Each icon sits in the middle of its label and the value under it.
      final summary = find.byKey(const ValueKey('payment-summary'));
      for (final (icon, label, value) in [
        (
          Icons.payments_outlined,
          'Default Payment Method',
          find.text('Last Used (Pay at Pickup)'),
        ),
        (Icons.credit_card, 'Saved Cards', _cardText('Visa •••• 4242')),
      ]) {
        final mark = find.descendant(of: summary, matching: find.byIcon(icon));
        final words = find.descendant(of: summary, matching: find.text(label));
        expect(
          tester.getCenter(mark).dy,
          closeTo(
            (tester.getTopLeft(words).dy + tester.getBottomLeft(value).dy) / 2,
            0.6,
          ),
        );
      }

      await tester.tap(find.byKey(const ValueKey('edit-payment')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('payment-settings-page')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('payment-settings')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('default-pay_at_pickup')));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('payment-summary-starts')),
          matching: find.text('Pay at Pickup'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('without card payments in the app there is no Payment '
        'section', (tester) async {
      await openProfile(tester);
      expect(find.byKey(const ValueKey('payment-summary')), findsNothing);
    });
  });

  for (final width in const [320.0, 360.0, 411.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('the Payment section fits at $width x $scale', (
        tester,
      ) async {
        await _pump(
          tester,
          server: _CardServer([_card('pm_1'), _card('pm_2', last4: '1881')]),
          store: MemoryMethodStore('card'),
          width: width,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(_cardText('Visa •••• 1881'), findsOneWidget);
      });
    }
  }

  for (final width in const [320.0, 360.0, 411.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('the Payment summary and page fit at $width x '
          '$scale', (tester) async {
        tester.view.physicalSize = Size(width, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final payments = CardPayments(
          sheet: _SetupSheet(const CardSheetResult(CardSheetOutcome.completed)),
          repository: PaymentRepository(
            _CardServer([_card('pm_1'), _card('pm_2', last4: '1881')]).api(),
          ),
          store: MemoryMethodStore('card'),
        );
        await payments.load();
        Widget sized(Widget child) => Provider<CardPayments>.value(
          value: payments,
          child: MaterialApp(
            theme: AppTheme.light,
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 1400),
                textScaler: TextScaler.linear(scale),
              ),
              child: child,
            ),
          ),
        );
        await tester.pumpWidget(
          sized(
            Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: PaymentSummarySection(payments: payments),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Visa •••• 4242 +1 more'), findsOneWidget);
        expect(find.text('Last Used (Card Payment)'), findsOneWidget);

        await tester.pumpWidget(sized(const PaymentSettingsPage()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_cardText('Visa •••• 1881'), findsOneWidget);
      });
    }
  }

  testWidgets('saved cards loaded once show at once next time, '
      'then fade in fresh', (tester) async {
    tester.view.physicalSize = const Size(411, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _CardServer([_card('pm_1')]);
    final payments = CardPayments(
      sheet: _SetupSheet(const CardSheetResult(CardSheetOutcome.completed)),
      repository: PaymentRepository(server.api()),
      store: MemoryMethodStore('card'),
    );
    await payments.load();
    Widget app(Widget child) => Provider<CardPayments>.value(
      value: payments,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

    // First visit: Loading… then the card.
    await tester.pumpWidget(app(PaymentSummarySection(payments: payments)));
    expect(find.text('Loading…'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(_cardText('Visa •••• 4242'), findsOneWidget);
    expect(payments.savedCards, hasLength(1));

    // Next visit (and the Payment page): the card shows on the first frame.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(PaymentSummarySection(payments: payments)));
    expect(find.text('Loading…'), findsNothing);
    expect(_cardText('Visa •••• 4242'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(PaymentSettingsSection(payments: payments)));
    expect(_cardText('Visa •••• 4242'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // A failed refresh keeps the cards instead of an error.
    server.failList = true;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(PaymentSettingsSection(payments: payments)));
    await tester.pumpAndSettle();
    expect(_cardText('Visa •••• 4242'), findsOneWidget);
    expect(find.byKey(const ValueKey('cards-error')), findsNothing);
  });
}
