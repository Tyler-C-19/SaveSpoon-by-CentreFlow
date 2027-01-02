// Paying by card in the app. Stripe's sheet is faked, so nothing
// reaches Stripe, and the server is a MockClient.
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
import 'package:savespoon/features/cart/data/cart_repository.dart';
import 'package:savespoon/features/cart/presentation/pages/cart_page.dart';
import 'package:savespoon/features/cart/presentation/providers/cart_provider.dart';
import 'package:savespoon/features/cart/presentation/widgets/checkout_bar.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/presentation/pages/food_details_page.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/presentation/widgets/confirm_order_dialog.dart';
import 'package:savespoon/features/payments/data/card_payments.dart';
import 'package:savespoon/features/payments/data/card_sheet.dart';
import 'package:savespoon/features/payments/data/payment_repository.dart';
import 'package:savespoon/features/payments/domain/payment.dart';
import 'package:savespoon/features/payments/presentation/card_checkout.dart';
import 'package:savespoon/features/payments/presentation/pages/payment_processing_page.dart';
import 'package:savespoon/features/payments/presentation/widgets/info_bubble.dart';
import 'package:savespoon/features/payments/presentation/widgets/payment_method_picker.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/vendor_details_card.dart';

import 'helpers.dart';

// The order dialog's button reads Place Order for both methods, so the tests
// read the chosen method from the picker.
final Finder placeOrderButton = find.byKey(const ValueKey('confirm-order'));

PaymentMethod chosenMethod(WidgetTester tester) => tester
    .widget<PaymentMethodPicker>(find.byType(PaymentMethodPicker))
    .selected;

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

Map<String, dynamic> _order({
  String status = 'pending',
  String paymentStatus = 'paid',
}) => {
  '_id': 'o1',
  'itemName': 'Nasi Lemak',
  'stallName': 'Warung Pak Din',
  'quantity': 2,
  'totalPrice': 9,
  'pickupStart': _inHours(1),
  'pickupEnd': _inHours(3),
  'status': status,
  'paymentMethod': 'card',
  'paymentStatus': paymentStatus,
};

const _start = PaymentStart(
  intentId: 'pi_test1',
  clientSecret: 'pi_test1_secret_abc',
  amount: 9,
);

class _FakeSheet implements CardSheet {
  _FakeSheet(this.result);

  CardSheetResult result;
  // What charging the chosen card gives (the sheet only picks it).
  CardSheetResult charge = const CardSheetResult(CardSheetOutcome.completed);
  final List<PaymentStart> shown = [];
  int charged = 0;

  @override
  Future<CardSheetResult> present(
    PaymentStart start, {
    bool pick = false,
  }) async {
    shown.add(start);
    return result;
  }

  @override
  Future<CardSheetResult> confirm() async {
    charged++;
    return charge;
  }

  @override
  Future<CardSheetResult> presentSetup(CardSetup setup) async => result;
}

// The server's payment answers, in turn; the last one repeats.
class _Server {
  _Server({
    this.statuses = const ['paid'],
    this.cancelStatus = 'payment_failed',
  });

  final List<String> statuses;
  final String cancelStatus;
  final List<http.Request> requests = [];
  int _asked = 0;

  ApiClient api({http.Response Function(http.Request request)? other}) =>
      ApiClient(
        client: MockClient((request) async {
          requests.add(request);
          final path = request.url.path;
          if (path.endsWith('/cancel')) {
            return jsonResponse({
              'status': cancelStatus,
              'orders': [
                _order(
                  status: cancelStatus == 'paid' ? 'pending' : 'cancelled',
                  paymentStatus: cancelStatus,
                ),
              ],
            });
          }
          if (path.startsWith('/api/payments/')) {
            final status = statuses[_asked.clamp(0, statuses.length - 1)];
            _asked++;
            return jsonResponse({
              'status': status,
              'orders': [
                _order(
                  status: status == 'paid' ? 'pending' : 'awaiting_payment',
                  paymentStatus: status,
                ),
              ],
            });
          }
          return other?.call(request) ?? jsonResponse({}, 404);
        }),
      );

  List<String> get paths => [for (final r in requests) r.url.path];
}

CardPayments _payments(_FakeSheet sheet, ApiClient api) => CardPayments(
  sheet: sheet,
  repository: PaymentRepository(api),
  waitFor: const Duration(milliseconds: 50),
  askEvery: const Duration(milliseconds: 5),
);

void main() {
  setUp(() => ProcessingOverlay.showing.value = 0);

  testWidgets('Change shows the newly picked card at once', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server(statuses: ['awaiting_payment']);
    final sheet = _PickSheet();
    final payments =
        CardPayments(sheet: sheet, repository: PaymentRepository(server.api()))
          ..savedCards = const [
            SavedCard(id: 'pm_1', brand: 'visa', last4: '4242'),
            SavedCard(id: 'pm_2', brand: 'mastercard', last4: '4444'),
          ];
    final start = PaymentStart(
      intentId: 'pi_test1',
      clientSecret: 'pi_test1_secret_abc',
      amount: 9,
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                payByCard(context, payments, start, onPaid: (_) {}),
            child: const Text('pay'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pay'));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(find.text('••••\u00a04242'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('card-change')));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(sheet.picks, 1);
    // The card picked in the sheet shows at once.
    expect(find.text('••••\u00a04444'), findsOneWidget);
    expect(find.text('••••\u00a04242'), findsNothing);
    expect(find.byKey(const ValueKey('card-brand-mastercard')), findsOneWidget);
    // Close it again: Cancel Payment, then Back.
    await tester.tap(find.byKey(const ValueKey('card-cancel')));
    await _pumpFor(tester, const Duration(seconds: 1));
    await tester.tap(find.byKey(const ValueKey('payment-failed-back')));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(ProcessingOverlay.showing.value, 0);
  });

  group("Stripe's card picture error", () {
    const pictureError = CardSheetResult(
      CardSheetOutcome.failed,
      message:
          'Failed to process payment option image: Already resumed, but '
          'proposed with update',
    );
    const chosen = CardSheetResult(
      CardSheetOutcome.completed,
      card: ChosenCard(label: '•••• 4242'),
    );

    test('is tried again without opening the sheet twice', () async {
      var opened = 0;
      var again = 0;
      final result = await retryCardPicture(
        () async {
          opened++;
          return pictureError;
        },
        again: () async {
          again++;
          return chosen;
        },
      );
      expect(result.outcome, CardSheetOutcome.completed);
      expect(result.card?.last4, '4242');
      expect(opened, 1);
      expect(again, 1);
    });

    test('that keeps failing is a plain failure, not a refused card', () async {
      var again = 0;
      final result = await retryCardPicture(
        () async => pictureError,
        again: () async {
          again++;
          return pictureError;
        },
      );
      expect(again, 2, reason: 'three tries in all');
      expect(result.outcome, CardSheetOutcome.failed);
      expect(result.message, isNull);
    });

    test("a refused card is not tried again", () async {
      var again = 0;
      const refused = CardSheetResult(
        CardSheetOutcome.failed,
        message: 'Your card was declined.',
      );
      final result = await retryCardPicture(
        () async => refused,
        again: () async {
          again++;
          return chosen;
        },
      );
      expect(again, 0);
      expect(result.message, 'Your card was declined.');
    });
  });

  group('card matching', () {
    test("a card's last 4 are found whatever follows them", () {
      expect(const ChosenCard(label: '···· 4242‎').last4, '4242');
      expect(const ChosenCard(label: 'Visa ending in 4444.').last4, '4444');
      expect(const ChosenCard(label: 'Card').last4, isNull);
    });

    test('with SaveSpoon unreachable when Pay is tapped, the payment is '
        'cancelled before the card is charged', () async {
      final sheet = _FakeSheet(
        const CardSheetResult(
          CardSheetOutcome.completed,
          card: ChosenCard(label: '•••• 4242'),
        ),
      );
      final api = ApiClient(
        client: MockClient(
          (request) async => throw http.ClientException('down'),
        ),
      );
      final result = await _payments(
        sheet,
        api,
      ).pay(_start, onCardChosen: (card) async => true);
      expect(sheet.charged, 0, reason: 'never charged');
      expect(result.outcome, CardPaymentOutcome.cancelled);
      expect(result.serverDown, isTrue);
      expect(result.message, serverDownCancelled);
    });
  });

  group('only Visa, Mastercard and UnionPay', () {
    test(
      'a brand Stripe refuses is never charged, even if Pay comes back',
      () async {
        final sheet = _FakeSheet(
          const CardSheetResult(
            CardSheetOutcome.completed,
            card: ChosenCard(label: 'American Express •••• 0005'),
          ),
        );
        final seen = <String?>[];
        final result =
            await _payments(
              sheet,
              _Server(statuses: ['awaiting_payment']).api(),
            ).pay(
              _start,
              onCardChosen: (card) async {
                seen.add(card.brand);
                // Pay the first time, then Cancel Payment.
                return seen.length == 1 ? true : null;
              },
            );
        expect(seen, [
          'amex',
          'amex',
        ], reason: 'back to the sheet, not charged');
        expect(sheet.charged, 0);
        expect(result.outcome, CardPaymentOutcome.cancelled);
      },
    );

    test('the accepted brands', () {
      expect(acceptedCardBrands, {'visa', 'mastercard', 'unionpay'});
      for (final brand in ['amex', 'discover', 'jcb', 'diners']) {
        expect(cardBrandRefused(brand), isTrue, reason: brand);
      }
      for (final brand in ['visa', 'mastercard', 'unionpay', 'card', null]) {
        expect(cardBrandRefused(brand), isFalse, reason: '$brand');
      }
    });
  });

  testWidgets('Cancel Payment says you cancelled and offers only Back, '
      'and the card shows its brand logo', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server(statuses: ['awaiting_payment']);
    final sheet = _FakeSheet(
      const CardSheetResult(
        CardSheetOutcome.completed,
        card: ChosenCard(label: '•••• 4242'),
      ),
    );
    final payments = CardPayments(
      sheet: sheet,
      repository: PaymentRepository(server.api()),
    )..savedCards = const [SavedCard(id: 'pm_1', brand: 'visa', last4: '4242')];
    final start = PaymentStart(
      intentId: 'pi_test1',
      clientSecret: 'pi_test1_secret_abc',
      amount: 9,
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                payByCard(context, payments, start, onPaid: (_) {}),
            child: const Text('pay'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pay'));
    await _pumpFor(tester, const Duration(seconds: 1));
    // The saved card's brand gives the logo; only the digits beside it.
    expect(find.byKey(const ValueKey('card-brand-visa')), findsOneWidget);
    expect(find.text('••••\u00a04242'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('card-cancel')));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(find.text(paymentCancelledTitle), findsNWidgets(2));
    expect(find.text(customerCancelledReason), findsOneWidget);
    expect(find.textContaining('Payment attempts exceeded'), findsNothing);
    expect(find.textContaining('more time'), findsNothing);
    expect(
      find.byKey(const ValueKey('payment-failed-try-again')),
      findsNothing,
    );
    expect(find.text('Back'), findsOneWidget);
    expect(sheet.charged, 0, reason: 'nothing charged');
    await tester.tap(find.byKey(const ValueKey('payment-failed-back')));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(server.paths, contains('/api/payments/pi_test1/cancel'));
  });

  group('the sheet picks the card, the app charges it', () {
    test('a refused card comes back at once, still held, with Stripe\'s '
        'words', () async {
      final server = _Server(statuses: ['awaiting_payment']);
      final sheet =
          _FakeSheet(const CardSheetResult(CardSheetOutcome.completed))
            ..charge = const CardSheetResult(
              CardSheetOutcome.failed,
              message: 'Your card was declined.',
            );
      var chosen = 0;
      final result = await _payments(sheet, server.api()).pay(
        _start,
        onCardChosen: (card) async {
          chosen++;
          return true;
        },
      );
      expect(chosen, 1);
      expect(sheet.charged, 1);
      expect(result.outcome, CardPaymentOutcome.failed);
      expect(result.message, 'Your card was declined.');
      expect(result.held, isTrue);
      expect(result.declined, isTrue);
    });

    test('closing the sheet charges nothing', () async {
      final sheet = _FakeSheet(
        const CardSheetResult(CardSheetOutcome.cancelled),
      );
      final result = await _payments(
        sheet,
        _Server(statuses: ['awaiting_payment']).api(),
      ).pay(_start);
      expect(sheet.charged, 0);
      expect(result.outcome, CardPaymentOutcome.cancelled);
    });

    testWidgets('a declined card shows in the timeline: charging, then a red '
        'step with the reason, Try Again and Back on the same screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = _Server(statuses: ['awaiting_payment']);
      final sheet = _SlowChargeSheet();
      final payments = CardPayments(
        sheet: sheet,
        repository: PaymentRepository(server.api()),
      );
      final start = PaymentStart(
        intentId: 'pi_test1',
        clientSecret: 'pi_test1_secret_abc',
        amount: 9,
        expiresAt: DateTime.now().add(const Duration(minutes: 15)),
      );
      CardPaymentResult? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await payByCard(
                context,
                payments,
                start,
                onPaid: (_) {},
              ),
              child: const Text('pay'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pay'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // The card waits for Pay; nothing is charged yet.
      expect(find.byKey(const ValueKey('card-pay-panel')), findsOneWidget);
      expect(find.text('Pay RM 9.00'), findsOneWidget);
      expect(find.text(processingReadyLabel), findsOneWidget);
      expect(sheet.charged, isFalse);
      await _pay(tester);
      await tester.pump(const Duration(milliseconds: 300));
      // The card was picked; the app is charging it.
      expect(find.text(processingChargingLabel), findsOneWidget);
      sheet.finish(
        const CardSheetResult(
          CardSheetOutcome.failed,
          message: 'Your card was declined.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment-processing')), findsOneWidget);
      expect(find.byKey(const ValueKey('step-failed')), findsOneWidget);
      expect(find.text('Card Declined'), findsOneWidget);
      expect(find.text('Payment Failed'), findsOneWidget);
      expect(find.text('Your card was declined.'), findsOneWidget);
      expect(find.text('You can try 2 more times.'), findsOneWidget);
      expect(server.paths, isNot(contains('/api/payments/pi_test1/cancel')));

      await tester.tap(find.byKey(const ValueKey('payment-failed-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment-processing')), findsNothing);
      expect(server.paths, contains('/api/payments/pi_test1/cancel'));
      final body =
          jsonDecode(server.requests.last.body) as Map<String, dynamic>;
      expect(body['declined'], isTrue);
      expect(result?.outcome, CardPaymentOutcome.failed);
      expect(result?.tryAgain, isFalse);
    });
  });

  testWidgets('three tries per order, then Order Again lets the '
      'food go', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server(statuses: ['awaiting_payment']);
    final sheet = _FakeSheet(const CardSheetResult(CardSheetOutcome.cancelled));
    final payments = CardPayments(
      sheet: sheet,
      repository: PaymentRepository(server.api()),
    );
    final start = PaymentStart(
      intentId: 'pi_test1',
      clientSecret: 'pi_test1_secret_abc',
      amount: 9,
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    );
    CardPaymentResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await payByCard(
              context,
              payments,
              start,
              onPaid: (_) {},
            ),
            child: const Text('pay'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pay'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You can try 2 more times.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('payment-failed-try-again')));
    await tester.pumpAndSettle();
    expect(find.textContaining('You can try 1 more time.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('payment-failed-try-again')));
    await tester.pumpAndSettle();

    // The third try failed too.
    expect(sheet.shown, hasLength(3));
    expect(find.text('Order Again'), findsOneWidget);
    expect(find.textContaining('Payment attempts exceeded'), findsOneWidget);
    expect(server.paths, isNot(contains('/api/payments/pi_test1/cancel')));
    await tester.tap(find.byKey(const ValueKey('payment-failed-try-again')));
    await tester.pumpAndSettle();
    expect(sheet.shown, hasLength(3), reason: 'no fourth sheet');
    expect(server.paths, contains('/api/payments/pi_test1/cancel'));
    expect(result?.tryAgain, isTrue, reason: 'the order dialog opens again');
  });

  testWidgets('a locked method is the same pill, with an (i) that '
      'says why', (tester) async {
    tester.view.physicalSize = const Size(411, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget bar(CardChoice card, PaymentMethod method) => MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: CheckoutBar(
            total: 12.5,
            method: method,
            card: card,
            placing: false,
            onPlaceOrder: () {},
            onMethodChanged: (_) {},
          ),
        ),
      ),
    );
    Material innerPill() => tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(const ValueKey('checkout-bar-method')),
            matching: find.byType(Material),
          )
          .first,
    );
    await tester.pumpWidget(
      bar(const CardChoice(available: true), PaymentMethod.card),
    );
    final open = innerPill();
    final openSize = tester.getSize(
      find.byKey(const ValueKey('checkout-bar-change')),
    );

    await tester.pumpWidget(
      bar(
        const CardChoice(
          available: false,
          note: 'Kopi Corner only takes Pay at Pickup.',
        ),
        PaymentMethod.payAtPickup,
      ),
    );
    final locked = innerPill();
    expect(locked.color, open.color, reason: 'same tint');
    expect(locked.shape, open.shape);
    final note = find.byKey(const ValueKey('checkout-bar-card-note'));
    expect(tester.getSize(note).height, openSize.height, reason: 'same height');
    expect(
      find.descendant(of: note, matching: find.byIcon(Icons.info_outline)),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
    expect(find.byKey(const ValueKey('checkout-bar-change')), findsNothing);
    await tester.tap(note);
    await tester.pump();
    expect(find.text('Kopi Corner only takes Pay at Pickup.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  group('labels', () {
    test('each payment reads as Paid, Pay at Pickup, Refund Pending or '
        'Refunded', () {
      expect(paymentLabel(null, null), 'Pay at Pickup');
      expect(paymentLabel('pay_at_pickup', 'due_at_pickup'), 'Pay at Pickup');
      expect(paymentLabel('card', 'paid'), 'Paid');
      expect(paymentLabel('card', 'refund_pending'), 'Refund Pending');
      expect(paymentLabel('card', 'refunded'), 'Refunded');
      expect(paymentLabel('card', 'payment_failed'), 'Payment Failed');
      // "Paid · Card Payment".
      expect(paymentMethodLine('card', 'paid'), 'Paid · Card Payment');
      expect(paymentMethodLine('card', 'refunded'), 'Refunded · Card Payment');
      expect(PaymentMethod.card.label, 'Card Payment');
      expect(paymentMethodLine(null, null), 'Pay at Pickup');
    });

    test('a cancel says how much goes back to the card, or that nothing was '
        'paid', () {
      final card = Order.fromJson(_order(status: 'cancelled'));
      final cash = Order.fromJson({
        ..._order(status: 'cancelled'),
        'paymentMethod': 'pay_at_pickup',
        'paymentStatus': 'due_at_pickup',
      });
      expect(
        cancelPaymentNote([card]),
        'RM 9.00 will be refunded to your card.',
      );
      expect(
        cancelPaymentNote([card, card]),
        'RM 18.00 will be refunded to your card.',
      );
      expect(
        cancelPaymentNote([cash]),
        'No payment was taken, as you chose Pay at Pickup.',
      );
    });

    test('a card checkout never paid shows Payment Failed', () {
      final failed = Order.fromJson({
        ..._order(status: 'cancelled', paymentStatus: 'payment_failed'),
        'cancelledBy': 'system',
        'cancelReason': 'payment_not_completed',
      });
      expect(failed.stageAt(DateTime.now()), OrderStage.paymentFailed);
      expect(failed.paidByCard, isFalse);
      expect(failed.paymentLabelText, 'Payment Failed');
    });
  });

  group('CardPayments', () {
    test('a completed sheet waits for the server to say paid', () async {
      final server = _Server(statuses: ['awaiting_payment', 'paid']);
      final sheet = _FakeSheet(
        const CardSheetResult(CardSheetOutcome.completed),
      );

      final result = await _payments(sheet, server.api()).pay(_start);

      expect(result.outcome, CardPaymentOutcome.paid);
      expect(result.orders.single.paymentStatus, 'paid');
      expect(sheet.shown.single.clientSecret, 'pi_test1_secret_abc');
      expect(server.paths, [
        '/api/payments/pi_test1',
        '/api/payments/pi_test1',
      ]);
    });

    test('closing the sheet keeps the order held for another try; release '
        'cancels it on the server', () async {
      final server = _Server(statuses: ['awaiting_payment']);
      final sheet = _FakeSheet(
        const CardSheetResult(CardSheetOutcome.cancelled),
      );
      final payments = _payments(sheet, server.api());

      final result = await payments.pay(_start);

      // Try Again pays for the same order, so nothing is
      // cancelled yet; the app only checked it wasn't paid meanwhile.
      expect(result.outcome, CardPaymentOutcome.cancelled);
      expect(result.held, isTrue);
      expect(result.declined, isFalse);
      expect(result.message, paymentCancelledMessage);
      expect(server.paths, ['/api/payments/pi_test1']);

      final released = await payments.release(_start);
      expect(released.outcome, CardPaymentOutcome.cancelled);
      expect(server.paths.last, '/api/payments/pi_test1/cancel');
      expect(server.requests.last.method, 'POST');
      // With no body the client sent `null`, which the server's
      // JSON parser refused with a 400, so the stock stayed held 15 minutes.
      final body = jsonDecode(server.requests.last.body);
      expect(body, isA<Map>());
      expect((body as Map)['declined'], isNot(true));
    });

    test(
      'letting go of a payment Stripe took meanwhile places the order',
      () async {
        final server = _Server(
          statuses: ['awaiting_payment'],
          cancelStatus: 'paid',
        );
        final payments = _payments(
          _FakeSheet(const CardSheetResult(CardSheetOutcome.cancelled)),
          server.api(),
        );
        final result = await payments.pay(_start);
        expect(result.held, isTrue);
        final released = await payments.release(_start);
        expect(released.outcome, CardPaymentOutcome.paid);
      },
    );

    test(
      'closing the sheet just after paying still places the order',
      () async {
        final server = _Server(cancelStatus: 'paid');
        final sheet = _FakeSheet(
          const CardSheetResult(CardSheetOutcome.cancelled),
        );

        final result = await _payments(sheet, server.api()).pay(_start);

        expect(result.outcome, CardPaymentOutcome.paid);
      },
    );

    test(
      'a declined card keeps the order held and shows Stripe\'s message',
      () async {
        final server = _Server(statuses: ['awaiting_payment']);
        final sheet = _FakeSheet(
          const CardSheetResult(
            CardSheetOutcome.failed,
            message: 'Your card was declined.',
          ),
        );
        final payments = _payments(sheet, server.api());

        final result = await payments.pay(_start);

        expect(result.outcome, CardPaymentOutcome.failed);
        expect(result.message, 'Your card was declined.');
        expect(result.held, isTrue);
        expect(result.declined, isTrue);
        expect(server.paths, ['/api/payments/pi_test1']);
        // Giving up tells the server it was declined (for My Orders).
        await payments.release(_start, declined: true);
        final body = jsonDecode(server.requests.last.body) as Map;
        expect(body['declined'], isTrue);
      },
    );

    testWidgets('a payment refunded at once says so, with no Try Again', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = ApiClient(
        client: MockClient(
          (_) async => jsonResponse({
            'status': 'payment_failed',
            'orders': [
              {
                ..._order(status: 'cancelled', paymentStatus: 'refund_pending'),
                'cancelledBy': 'admin',
                'cancelReason': 'no_longer_available',
              },
            ],
          }),
        ),
      );
      final payments = _payments(
        _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        api,
      );
      var placed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => payByCard(
                context,
                payments,
                _start,
                onPaid: (_) => placed = true,
              ),
              child: const Text('pay'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pay'));
      await _pay(tester);
      await tester.pumpAndSettle();

      expect(find.text('Order Not Placed'), findsOneWidget);
      expect(find.text('Payment Refunded'), findsOneWidget);
      expect(find.text(paymentRefundedMessage), findsOneWidget);
      expect(find.textContaining("wasn't charged"), findsNothing);
      expect(
        find.byKey(const ValueKey('payment-failed-try-again')),
        findsNothing,
      );
      expect(placed, isFalse);

      await tester.tap(find.byKey(const ValueKey('payment-failed-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment-processing')), findsNothing);
    });

    test('a payment still unconfirmed after the wait says so', () async {
      final server = _Server(statuses: ['awaiting_payment']);
      final sheet = _FakeSheet(
        const CardSheetResult(CardSheetOutcome.completed),
      );

      final result = await _payments(sheet, server.api()).pay(_start);

      expect(result.outcome, CardPaymentOutcome.stillConfirming);
      expect(result.message, paymentStillConfirming);
      expect(server.paths.length, greaterThan(1));
    });
  });

  group('choosing at checkout', () {
    // Returns a getter for what the dialog returned once it closes.
    Future<PaymentMethod? Function()> openDialog(
      WidgetTester tester, {
      CardChoice? card,
      double width = 411,
      double scale = 1,
    }) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      PaymentMethod? chosen;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 1600),
              textScaler: TextScaler.linear(scale),
            ),
            child: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async => chosen = await showConfirmOrderDialog(
                    context,
                    lines: const [
                      OrderLine(
                        itemName: 'Nasi Lemak Ayam Goreng Berempah Special',
                        stallName: 'Warung Pak Din',
                        quantity: 2,
                        lineTotal: 9,
                        pickup: 'Today, 12:00 PM - 2:00 PM',
                      ),
                    ],
                    total: 9,
                    card: card,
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
      return () => chosen;
    }

    testWidgets('Pay at Pickup is chosen first; picking Card pays now', (
      tester,
    ) async {
      final chosen = await openDialog(
        tester,
        card: const CardChoice(available: true),
      );
      expect(
        find.byKey(const ValueKey('payment-method-picker')),
        findsOneWidget,
      );
      expect(chosenMethod(tester), PaymentMethod.payAtPickup);

      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pump();
      expect(chosenMethod(tester), PaymentMethod.card);

      await tester.tap(find.byKey(const ValueKey('confirm-order')));
      await tester.pumpAndSettle();
      expect(chosen(), PaymentMethod.card);
    });

    testWidgets('Back returns nothing, so nothing is ordered', (tester) async {
      final chosen = await openDialog(
        tester,
        card: const CardChoice(available: true),
      );
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(chosen(), isNull);
    });

    testWidgets('Card is greyed out with the reason when it can\'t be used', (
      tester,
    ) async {
      await openDialog(
        tester,
        card: const CardChoice(
          available: false,
          note:
              "Roti Bakar Kak Ina only takes Pay at Pickup, so card isn't "
              'available.',
        ),
      );
      expect(find.byKey(const ValueKey('card-note')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pump();
      expect(
        chosenMethod(tester),
        PaymentMethod.payAtPickup,
        reason: 'card stays off',
      );
      expect(placeOrderButton, findsOneWidget, reason: 'Pay at Pickup works');
    });

    testWidgets('without a Stripe key only Pay at Pickup shows', (
      tester,
    ) async {
      await openDialog(tester);
      expect(find.byKey(const ValueKey('payment-method-picker')), findsNothing);
      expect(find.text('Pay at Pickup'), findsOneWidget);
      expect(find.text('Card'), findsNothing);
    });

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('the picker fits at $width x $scale', (tester) async {
          await openDialog(
            tester,
            width: width,
            scale: scale,
            card: const CardChoice(available: false, note: cardMinimumNote),
          );
          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('card-note')), findsOneWidget);
        });
      }
    }
  });

  group('Order Now with card', () {
    Map<String, dynamic> listing({bool acceptsCard = true, num price = 4.5}) =>
        {
          '_id': 'l1',
          'title': 'Nasi Lemak',
          'category': 'Rice',
          'isHalal': true,
          'originalPrice': 8,
          'discountedPrice': price,
          'quantityAvailable': 3,
          'soldCount': 0,
          'pickupStart': _inHours(1),
          'pickupEnd': _inHours(3),
          'allergens': const <String>[],
          'otherAllergens': const <String>[],
          'status': 'active',
          'stallName': 'Warung Pak Din',
          'pickupAddress': 'Cafeteria A, UTM Skudai',
          'acceptsCard': acceptsCard,
        };

    Future<({List<Map<String, dynamic>> bodies, List<List<Order>> placed})>
    open(
      WidgetTester tester, {
      required _FakeSheet sheet,
      required _Server server,
      Map<String, dynamic>? details,
      DateTime? heldUntil,
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bodies = <Map<String, dynamic>>[];
      final placed = <List<Order>>[];
      final api = server.api(
        other: (request) {
          if (request.method == 'GET') {
            return jsonResponse({'listing': details ?? listing()});
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          bodies.add(body);
          final card = body['paymentMethod'] == 'card';
          return jsonResponse({
            'order': _order(
              status: card ? 'awaiting_payment' : 'pending',
              paymentStatus: card ? 'awaiting_payment' : 'due_at_pickup',
            ),
            'payment': card
                ? {
                    'intentId': 'pi_test1',
                    'clientSecret': 'pi_test1_secret_abc',
                    'amount': 9,
                    'expiresAt': heldUntil?.toUtc().toIso8601String(),
                  }
                : null,
          }, 201);
        },
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ListingRepository>(create: (_) => ListingRepository(api)),
            Provider<OrderRepository>(create: (_) => OrderRepository(api)),
            Provider<CardPayments?>.value(value: _payments(sheet, api)),
            favouritesProvider((_) async => jsonResponse({'listingIds': []})),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailsPage(
              listingId: 'l1',
              onAddToCart: (context, id, quantity) async => 'Added.',
              onOrdered: (context, orders) => placed.add(orders),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (bodies: bodies, placed: placed);
    }

    testWidgets('Food Details says the stall takes cards in its Vendor '
        'Details', (tester) async {
      await open(
        tester,
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        server: _Server(),
      );
      expect(
        find.descendant(
          of: find.byType(VendorDetailsCard),
          matching: find.text('Pay at Pickup, Card Payment'),
        ),
        findsOneWidget,
      );
      // The details fade above the Order Now bar, like Order Placed.
      expect(find.byKey(const ValueKey('food-details-fade')), findsOneWidget);
    });

    testWidgets('paying by card opens Order Placed only once the server says '
        'paid', (tester) async {
      final sheet = _FakeSheet(
        const CardSheetResult(CardSheetOutcome.completed),
      );
      final harness = await open(tester, sheet: sheet, server: _Server());

      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pump();
      await tester.tap(placeOrderButton);
      // The chosen card waits for the app's own Pay button.
      await _pay(tester);
      // The processing screen ticks Order placed before it opens.
      await _pumpFor(tester, const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(harness.bodies.single['paymentMethod'], 'card');
      expect(sheet.shown, hasLength(1));
      expect(harness.placed.single.single.paymentStatus, 'paid');
    });

    testWidgets('closing the sheet opens Payment Failed; Try Again pays for '
        'the same order', (tester) async {
      final sheet = _FakeSheet(
        const CardSheetResult(CardSheetOutcome.cancelled),
      );
      final server = _Server(statuses: ['awaiting_payment']);
      final harness = await open(
        tester,
        sheet: sheet,
        server: server,
        heldUntil: DateTime.now().add(const Duration(minutes: 15)),
      );

      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pump();
      await tester.tap(placeOrderButton);
      await _pumpFor(tester);

      expect(harness.placed, isEmpty);
      // A Payment Failed page with why.
      expect(find.byKey(const ValueKey('payment-failed')), findsOneWidget);
      expect(find.text('Payment Failed'), findsOneWidget);
      expect(find.text(sheetClosedReason), findsOneWidget);
      // Still held, so nothing is cancelled and it says until when.
      expect(server.paths, isNot(contains('/api/payments/pi_test1/cancel')));
      expect(
        find.textContaining('Your food is held for you until'),
        findsOneWidget,
      );

      // Try Again opens the sheet again for the same order: no second order.
      sheet.result = const CardSheetResult(CardSheetOutcome.completed);
      // Paid by the time the app asks (its wait is short in these tests).
      server.statuses.add('paid');
      await tester.tap(find.byKey(const ValueKey('payment-failed-try-again')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey('payment-processing')),
        findsOneWidget,
        reason: 'the processing screen covers the change',
      );
      await _pay(tester);
      // Until Order Placed is asked for (the button under it keeps spinning,
      // so this can't wait to settle).
      for (var i = 0; i < 100 && harness.placed.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _pumpFor(tester);
      expect(sheet.shown, hasLength(2));
      expect(
        sheet.shown.every((start) => start.intentId == 'pi_test1'),
        isTrue,
      );
      expect(harness.bodies, hasLength(1), reason: 'one order only');
      expect(harness.placed.single.single.paymentStatus, 'paid');
      expect(find.byKey(const ValueKey('payment-failed')), findsNothing);
      expect(server.paths, isNot(contains('/api/payments/pi_test1/cancel')));
    });

    testWidgets('once the hold is over, Try Again opens the order dialog '
        'again', (tester) async {
      final server = _Server(statuses: ['awaiting_payment']);
      await open(
        tester,
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.cancelled)),
        server: server,
        heldUntil: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pump();
      await tester.tap(placeOrderButton);
      await _pumpFor(tester);
      expect(find.text(paymentFailedNote), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('payment-failed-try-again')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment-failed')), findsNothing);
      expect(find.text('Confirm Your Order'), findsOneWidget);
      expect(chosenMethod(tester), PaymentMethod.card, reason: 'card is kept');
      expect(server.paths, contains('/api/payments/pi_test1/cancel'));
    });

    testWidgets('the processing screen is up before the sheet opens, '
        'so nothing looks frozen', (tester) async {
      final sheet = _PeekSheet(
        const CardSheetResult(CardSheetOutcome.completed),
      );
      await open(tester, sheet: sheet, server: _Server());

      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pump();
      await tester.tap(placeOrderButton);
      await tester.pump();
      // Before the order is even made.
      expect(find.byKey(const ValueKey('payment-processing')), findsOneWidget);
      await _pay(tester);
      expect(sheet.coveredWhenShown, [true]);
      await _pumpFor(tester, const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment-processing')), findsNothing);
    });

    testWidgets('Back on Payment Failed returns to Food Details', (
      tester,
    ) async {
      final server = _Server(statuses: ['awaiting_payment']);
      final harness = await open(
        tester,
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.cancelled)),
        server: server,
      );
      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pump();
      await tester.tap(placeOrderButton);
      await _pumpFor(tester);
      // Just Back.
      expect(find.text('Back'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('payment-failed-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment-failed')), findsNothing);
      expect(find.text('Confirm Your Order'), findsNothing);
      expect(find.text('Order Now'), findsOneWidget);
      expect(harness.placed, isEmpty);
      // Back lets the food go.
      expect(server.paths, contains('/api/payments/pi_test1/cancel'));
    });

    testWidgets('Pay at Pickup still sends no payment method', (tester) async {
      final harness = await open(
        tester,
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        server: _Server(),
      );
      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      await tester.tap(placeOrderButton);
      await tester.pumpAndSettle();

      expect(harness.bodies.single.containsKey('paymentMethod'), isFalse);
      expect(harness.placed, hasLength(1));
    });

    testWidgets('card is off for a stall that only takes Pay at Pickup', (
      tester,
    ) async {
      await open(
        tester,
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        server: _Server(),
        details: listing(acceptsCard: false),
      );
      expect(find.text('Pay at Pickup, Card Payment'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('details-payment')),
          matching: find.text('Pay at Pickup'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      // The reason is in the (i) beside Card Payment.
      expect(
        tester
            .widget<InfoBubble>(find.byKey(const ValueKey('card-note')))
            .message,
        'Warung Pak Din only takes Pay at Pickup.',
      );
    });

    testWidgets('card is off under RM 2.00', (tester) async {
      await open(
        tester,
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        server: _Server(),
        details: listing(price: 1.5),
      );
      await tester.tap(find.text('Order Now'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InfoBubble>(find.byKey(const ValueKey('card-note')))
            .message,
        cardMinimumNote,
      );
      await tester.tap(find.byKey(const ValueKey('card-note')));
      await tester.pump();
      expect(find.text(cardMinimumNote), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });
  });

  group('cart checkout with card', () {
    Map<String, dynamic> item(String id, String stall, {bool card = true}) => {
      'listingId': id,
      'itemName': 'Item $id',
      'stallName': stall,
      'quantity': 1,
      'unitPrice': 4.5,
      'lineTotal': 4.5,
      'available': true,
      'reason': null,
      'notices': const <String>[],
      'pickupAddress': 'Cafeteria A',
      'stockLeft': 5,
      'pickupStart': _inHours(1),
      'pickupEnd': _inHours(3),
      'acceptsCard': card,
    };

    Map<String, dynamic> cart(
      List<Map<String, dynamic>> items, {
      String? cardNote,
    }) => {
      'cart': {
        'items': items,
        'total': 4.5 * items.length,
        'warnings': const <String>[],
        'cardAvailable': cardNote == null,
        'cardNote': cardNote,
      },
    };

    Future<({List<Map<String, dynamic>> bodies, List<List<Order>> placed})>
    open(
      WidgetTester tester, {
      required Map<String, dynamic> shown,
      required _FakeSheet sheet,
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bodies = <Map<String, dynamic>>[];
      final placed = <List<Order>>[];
      final api = _Server().api(
        other: (request) {
          if (request.url.path.endsWith('/checkout')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            bodies.add(body);
            return jsonResponse({
              'orders': [
                _order(
                  status: 'awaiting_payment',
                  paymentStatus: 'awaiting_payment',
                ),
              ],
              'payment': {
                'intentId': 'pi_test1',
                'clientSecret': 'pi_test1_secret_abc',
                'amount': 9,
              },
            }, 201);
          }
          return jsonResponse(shown);
        },
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<CartProvider>(
              create: (_) => CartProvider(CartRepository(api)),
            ),
            Provider<CardPayments?>.value(value: _payments(sheet, api)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: CartPage(
                onOrdered: (context, orders) => placed.add(orders),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (bodies: bodies, placed: placed);
    }

    testWidgets('one card payment for the whole cart, then Order Placed', (
      tester,
    ) async {
      final sheet = _FakeSheet(
        const CardSheetResult(CardSheetOutcome.completed),
      );
      final harness = await open(
        tester,
        shown: cart([item('l1', 'First Stall'), item('l2', 'Second Stall')]),
        sheet: sheet,
      );
      expect(find.text('Card Payment Accepted'), findsNWidgets(2));

      // The method is chosen in the pinned bottom bar.
      final bar = find.byKey(const ValueKey('checkout-bar-method'));
      expect(
        find.descendant(of: bar, matching: find.text('Pay at Pickup')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('checkout-bar-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-option')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: bar, matching: find.text('Card Payment')),
        findsOneWidget,
      );

      await tester.tap(find.text('Place Order'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment-method-picker')), findsNothing);
      expect(
        find.byKey(const ValueKey('confirm-payment-method')),
        findsOneWidget,
      );
      await tester.tap(placeOrderButton);
      // The chosen card waits for the app's own Pay button.
      await _pay(tester);
      // The processing screen ticks Order placed before it opens.
      await _pumpFor(tester, const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(harness.bodies.single['paymentMethod'], 'card');
      expect(sheet.shown, hasLength(1));
      expect(harness.placed.single.single.paymentStatus, 'paid');
    });

    testWidgets(
      'a cart with a Pay at Pickup-only stall can only pay at pickup',
      (tester) async {
        const note =
            "Second Stall only takes Pay at Pickup, so card isn't available.";
        await open(
          tester,
          shown: cart([
            item('l1', 'First Stall'),
            item('l2', 'Second Stall', card: false),
          ], cardNote: note),
          sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        );
        expect(find.text('Card Payment Accepted'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('checkout-bar-card-note')),
          findsOneWidget,
        );

        // Nothing to change, so the method isn't a button; the (i)
        // opens a small bubble over everything with the reason.
        expect(find.byKey(const ValueKey('checkout-bar-change')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('checkout-bar-card-note')));
        await tester.pump();
        final bubble = find.byKey(const ValueKey('info-bubble'));
        expect(bubble, findsOneWidget);
        expect(
          find.descendant(of: bubble, matching: find.text(note)),
          findsOneWidget,
        );
        expect(tester.getSize(bubble).width, lessThanOrEqualTo(240));
        await tester.tapAt(const Offset(5, 5));
        await tester.pump();
        expect(bubble, findsNothing);

        await tester.tap(find.text('Place Order'));
        await tester.pumpAndSettle();
        expect(placeOrderButton, findsOneWidget, reason: 'still orderable');
      },
    );
  });

  group('the processing screen', () {
    testWidgets('pages opened under the processing screen animate only once '
        'it goes, so the tick and cross play in view', (tester) async {
      late ProcessingOverlay screen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => screen = ProcessingOverlay.show(context),
              child: const Text('show'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('show'));
      await tester.pump();
      var gone = false;
      unawaited(ProcessingOverlay.whenGone().then((_) => gone = true));
      await tester.pump(const Duration(seconds: 1));
      expect(gone, isFalse);
      expect(find.byKey(const ValueKey('processing-ring')), findsOneWidget);
      unawaited(screen.close());
      await tester.pump();
      expect(gone, isTrue, reason: 'starts as it fades');
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('payment-processing')), findsNothing);
      expect(ProcessingOverlay.showing.value, 0);
    });

    testWidgets('Payment Failed opens over the whole app, not inside a tab', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final payments = CardPayments(
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.cancelled)),
        repository: PaymentRepository(
          _Server(statuses: ['awaiting_payment']).api(),
        ),
      );
      final tabKey = GlobalKey<NavigatorState>();
      CardPaymentResult? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            // A tab's own navigator, with a nav bar outside it.
            body: Navigator(
              key: tabKey,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => TextButton(
                  onPressed: () async => result = await payByCard(
                    context,
                    payments,
                    _start,
                    fromCart: true,
                    onPaid: (_) {},
                  ),
                  child: const Text('pay'),
                ),
              ),
            ),
            bottomNavigationBar: const SizedBox(height: 60, child: Text('nav')),
          ),
        ),
      );
      await tester.tap(find.text('pay'));
      await tester.pumpAndSettle();
      final failed = find.byKey(const ValueKey('payment-failed'));
      expect(failed, findsOneWidget);
      expect(Navigator.of(tester.element(failed)), isNot(tabKey.currentState));
      // It covers the nav bar too.
      expect(find.text('nav').hitTestable(), findsNothing);
      expect(find.text('Back to Cart'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('payment-failed-back')));
      await tester.pumpAndSettle();
      expect(result?.outcome, CardPaymentOutcome.cancelled);
      expect(result?.tryAgain, isFalse);
    });

    test('the first step reads as paying until the sheet is done', () {
      expect(processingPayingLabel, 'Secure Card Payment');
      expect(processingStepLabels.first, 'Payment Received');
    });

    testWidgets('card that can\'t be used looks off in the picker', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaymentMethodPicker(
              selected: PaymentMethod.payAtPickup,
              card: const CardChoice(available: false, note: 'Not here.'),
              onChanged: (_) {},
            ),
          ),
        ),
      );
      final option = find.byKey(const ValueKey('card-option'));
      expect(
        find.descendant(of: option, matching: find.byIcon(Icons.block)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: option, matching: find.byType(Opacity)),
        findsOneWidget,
      );
    });

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('a long order dialog fades at its edges and fits at '
            '$width x $scale', (tester) async {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 700),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showConfirmOrderDialog(
                      context,
                      lines: [
                        for (var i = 0; i < 8; i++)
                          OrderLine(
                            itemName: 'Nasi Lemak Ayam Berempah $i',
                            stallName: 'Warung Pak Din',
                            quantity: 2,
                            lineTotal: 9,
                            pickup: 'Today, 12:22 PM - 7:22 PM',
                          ),
                      ],
                      total: 72,
                      card: const CardChoice(available: true),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('confirm-lines-fade')),
            findsOneWidget,
          );
          expect(chosenMethod(tester), PaymentMethod.payAtPickup);
        });

        testWidgets('the info bubble stays small and on screen at $width x '
            '$scale', (tester) async {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 700),
                  textScaler: TextScaler.linear(scale),
                ),
                child: const Scaffold(
                  body: Align(
                    alignment: Alignment.bottomRight,
                    child: InfoBubble(
                      message:
                          "Roti Bakar Kak Ina only takes Pay at Pickup, so "
                          "card isn't available.",
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.byType(InfoBubble));
          await tester.pump();
          final bubble = tester.getRect(
            find.byKey(const ValueKey('info-bubble')),
          );
          expect(tester.takeException(), isNull);
          expect(bubble.width, lessThanOrEqualTo(240));
          expect(bubble.left, greaterThanOrEqualTo(0));
          expect(bubble.right, lessThanOrEqualTo(width));
          expect(bubble.top, greaterThanOrEqualTo(0));
          await tester.pump(const Duration(seconds: 5));
          expect(find.byKey(const ValueKey('info-bubble')), findsNothing);
        });
      }
    }
  });

  group('the method used last', () {
    test('the method used last is remembered on the phone', () async {
      final store = MemoryMethodStore('card');
      final payments = CardPayments(
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        repository: PaymentRepository(_Server().api()),
        store: store,
      );
      expect(payments.lastMethod, PaymentMethod.payAtPickup);
      await payments.load();
      expect(payments.lastMethod, PaymentMethod.card);
      expect(startingMethod(payments, cardOk: true), PaymentMethod.card);
      expect(
        startingMethod(payments, cardOk: false),
        PaymentMethod.payAtPickup,
      );
      await payments.remember(PaymentMethod.payAtPickup);
      expect(await store.read(), 'pay_at_pickup');
      expect(startingMethod(null, cardOk: true), PaymentMethod.payAtPickup);
    });

    test(
      'a sheet that throws is a failed try, still held until released',
      () async {
        final server = _Server(statuses: ['awaiting_payment']);
        final payments = CardPayments(
          sheet: _ThrowingSheet(),
          repository: PaymentRepository(server.api()),
        );

        final result = await payments.pay(_start);

        expect(result.outcome, CardPaymentOutcome.failed);
        expect(result.held, isTrue);
        await payments.release(_start);
        expect(server.paths.last, '/api/payments/pi_test1/cancel');
      },
    );

    testWidgets('Order Now starts on the method used last', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final payments = CardPayments(
        sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
        repository: PaymentRepository(_Server().api()),
        store: MemoryMethodStore('card'),
      );
      await payments.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showConfirmOrderDialog(
                context,
                lines: const [],
                total: 9,
                card: const CardChoice(available: true),
                initialMethod: payments.lastMethod,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(chosenMethod(tester), PaymentMethod.card);
    });

    testWidgets(
      'after the sheet, the processing timeline runs until paid, then Order '
      'Placed opens under it',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final server = _Server(
          statuses: [for (var i = 0; i < 4; i++) 'awaiting_payment', 'paid'],
        );
        final payments = CardPayments(
          sheet: _FakeSheet(const CardSheetResult(CardSheetOutcome.completed)),
          repository: PaymentRepository(server.api()),
          askEvery: const Duration(milliseconds: 200),
        );
        final held = DateTime(2026, 11, 30, 15, 45);
        final start = PaymentStart(
          intentId: 'pi_test1',
          clientSecret: 'pi_test1_secret_abc',
          amount: 9,
          expiresAt: held,
        );
        CardPaymentResult? result;
        final paidOrders = <List<Order>>[];
        // Whether the processing screen still covered the page when Order
        // Placed was asked for, so the page underneath never flashes.
        bool? coveredWhenPaid;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await payByCard(
                  context,
                  payments,
                  start,
                  onPaid: (orders) {
                    coveredWhenPaid = find
                        .byKey(const ValueKey('payment-processing'))
                        .evaluate()
                        .isNotEmpty;
                    paidOrders.add(orders);
                  },
                ),
                child: const Text('pay'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('pay'));
        await _pay(tester);
        await tester.pump(const Duration(milliseconds: 300));
        // The first step's spinner turns into a tick.
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const ValueKey('payment-processing')),
          findsOneWidget,
        );
        expect(find.text('Confirming your payment…'), findsNothing);
        for (final label in processingStepLabels) {
          expect(find.text(label), findsOneWidget);
        }
        // Payment received is ticked; confirming is working; placed waits.
        expect(find.byKey(const ValueKey('step-done')), findsOneWidget);
        expect(find.byKey(const ValueKey('step-working')), findsOneWidget);
        expect(find.byKey(const ValueKey('step-waiting')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('payment-held-until')),
          findsOneWidget,
        );
        expect(find.textContaining('3:45\u00a0PM'), findsOneWidget);
        // Back can't leave it while the order is confirmed.
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(
          find.byKey(const ValueKey('payment-processing')),
          findsOneWidget,
        );

        // Sending your order shows for at least 1.2 s. It
        // ticks first, then the line runs on to Order placed.
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('step-done')), findsNWidgets(2));
        expect(find.text('All Done!'), findsNothing);
        // Each step shows for 1.1 s.
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('step-done')), findsNWidgets(3));
        expect(find.text('All Done!'), findsOneWidget);

        // Order Placed slides in under it, then it fades away.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        expect(result?.outcome, CardPaymentOutcome.paid);
        expect(paidOrders, hasLength(1));
        expect(coveredWhenPaid, isTrue);
        expect(find.byKey(const ValueKey('payment-processing')), findsNothing);
      },
    );

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('the processing screen fits at $width x $scale', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final step = ValueNotifier(ProcessingStep.confirming);
          addTearDown(step.dispose);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 700),
                  textScaler: TextScaler.linear(scale),
                ),
                child: PaymentProcessingPage(
                  step: step,
                  heldUntil: DateTime(2026, 11, 30, 15, 45),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 700));
          expect(tester.takeException(), isNull);
          step.value = ProcessingStep.placed;
          await tester.pump(const Duration(milliseconds: 700));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('a declined card opens Payment Failed with Stripe\'s reason', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final payments = CardPayments(
        sheet: _FakeSheet(
          const CardSheetResult(
            CardSheetOutcome.failed,
            message: 'Your card was declined.',
          ),
        ),
        repository: PaymentRepository(
          _Server(statuses: ['awaiting_payment']).api(),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => payByCard(
                context,
                payments,
                _start,
                fromCart: true,
                onPaid: (_) {},
              ),
              child: const Text('pay'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pay'));
      await tester.pumpAndSettle();
      expect(find.text('Your card was declined.'), findsOneWidget);
      // No hold end time here, so it reads as not ordered.
      expect(find.textContaining("Your cart hasn't changed."), findsOneWidget);
    });

    testWidgets('with room, the cart bar is one short row', (tester) async {
      tester.view.physicalSize = const Size(700, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: CheckoutBar(
                total: 12.5,
                method: PaymentMethod.card,
                card: const CardChoice(available: true),
                placing: false,
                onPlaceOrder: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('checkout-bar-row')), findsOneWidget);
      expect(
        // The method pill is a 48 dp tap target.
        tester.getSize(find.byKey(const ValueKey('checkout-bar'))).height,
        lessThan(100),
      );
    });

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('the cart bar is one compact row when it fits, '
            'else the button goes under, at $width x $scale', (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 900),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: CheckoutBar(
                      total: 12.5,
                      method: PaymentMethod.card,
                      card: const CardChoice(available: true),
                      placing: false,
                      onPlaceOrder: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final bar = tester.getRect(
            find.byKey(const ValueKey('checkout-bar')),
          );
          // Floats inside the page's side margins, like the nav bar.
          expect(bar.left, AppSpacing.md);
          expect(bar.right, width - AppSpacing.md);
          final beside = find.byKey(const ValueKey('checkout-bar-summary-row'));
          if (beside.evaluate().isNotEmpty) {
            final total = tester.getRect(
              find.byKey(const ValueKey('cart-total')),
            );
            final method = tester.getRect(
              find.byKey(const ValueKey('checkout-bar-change')),
            );
            expect(method.left, greaterThan(total.right));
            expect(method.top, lessThan(total.center.dy));
            expect(method.bottom, greaterThan(total.center.dy));
          }
          final row = find.byKey(const ValueKey('checkout-bar-row'));
          if (row.evaluate().isNotEmpty) {
            expect(bar.height, lessThan(90 * scale));
            final place = tester.getRect(
              find.byKey(const ValueKey('checkout-bar-place')),
            );
            expect(place.right, lessThanOrEqualTo(bar.right));
            expect(
              (place.center.dy - bar.center.dy).abs(),
              lessThan(2),
              reason: 'the button sits level with the total',
            );
          }
          // The method keeps its whole name whenever the bar is one row.
          if (row.evaluate().isNotEmpty) {
            final label = find.descendant(
              of: find.byKey(const ValueKey('checkout-bar-method')),
              matching: find.text('Card Payment'),
            );
            expect(
              tester
                  .renderObject<RenderParagraph>(
                    find.descendant(of: label, matching: find.byType(RichText)),
                  )
                  .didExceedMaxLines,
              isFalse,
            );
          }
        });
      }
    }

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('Payment Failed and the cart bar fit at $width x $scale', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 1600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          Widget sized(Widget child) => MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 1600),
                textScaler: TextScaler.linear(scale),
              ),
              child: child,
            ),
          );
          await tester.pumpWidget(
            sized(
              failedProcessing(
                const ProcessingFailure(
                  label: 'Card Declined',
                  reason: 'Your card was declined. Please try another card.',
                  fromCart: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            sized(
              Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: CheckoutBar(
                    total: 12345.67,
                    method: PaymentMethod.card,
                    card: const CardChoice(
                      available: false,
                      note:
                          "Roti Bakar Kak Ina only takes Pay at Pickup, so "
                          "card isn't available.",
                    ),
                    placing: false,
                    onPlaceOrder: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}

class _ThrowingSheet implements CardSheet {
  @override
  Future<CardSheetResult> present(
    PaymentStart start, {
    bool pick = false,
  }) async => throw StateError('the sheet crashed');

  @override
  Future<CardSheetResult> confirm() async =>
      throw StateError('the sheet crashed');

  @override
  Future<CardSheetResult> presentSetup(CardSetup setup) async =>
      throw StateError('the sheet crashed');
}

// Notes whether the processing screen was already up when the sheet opened.
class _PeekSheet extends _FakeSheet {
  _PeekSheet(super.result);

  final List<bool> coveredWhenShown = [];

  @override
  Future<CardSheetResult> present(
    PaymentStart start, {
    bool pick = false,
  }) async {
    coveredWhenShown.add(
      find.byKey(const ValueKey('payment-processing')).evaluate().isNotEmpty,
    );
    return super.present(start);
  }
}

// Payment Failed is a state of the processing screen.
Widget failedProcessing(ProcessingFailure why) => PaymentProcessingPage(
  step: ValueNotifier(ProcessingStep.failed),
  failure: ValueNotifier(why),
  onChoice: (_) {},
);

// Food Details' Order Now button spins under the processing screen while it
// shows a failure, so these wait a fixed time instead of settling.
Future<void> _pumpFor(
  WidgetTester tester, [
  Duration time = const Duration(seconds: 2),
]) async {
  for (var waited = Duration.zero; waited < time; waited += _step) {
    await tester.pump(_step);
  }
}

const Duration _step = Duration(milliseconds: 100);

// Picks a card at once, then charges it when the test says.
class _SlowChargeSheet implements CardSheet {
  final Completer<CardSheetResult> _charge = Completer();
  bool charged = false;

  void finish(CardSheetResult result) => _charge.complete(result);

  @override
  Future<CardSheetResult> present(
    PaymentStart start, {
    bool pick = false,
  }) async => const CardSheetResult(CardSheetOutcome.completed);

  @override
  Future<CardSheetResult> confirm() {
    charged = true;
    return _charge.future;
  }

  @override
  Future<CardSheetResult> presentSetup(CardSetup setup) async =>
      const CardSheetResult(CardSheetOutcome.cancelled);
}

// Taps the app's own Pay button once the chosen card shows.
Future<void> _pay(WidgetTester tester) async {
  final pay = find.byKey(const ValueKey('card-pay'));
  for (var i = 0; i < 30 && pay.evaluate().isEmpty; i++) {
    await tester.pump(_step);
  }
  expect(pay, findsOneWidget, reason: 'the Pay button shows');
  // Once the panel has grown in, so the tap lands on the button.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(pay);
  await tester.pump();
}

// The default card first; Change picks the Mastercard.
class _PickSheet implements CardSheet {
  int picks = 0;

  @override
  Future<CardSheetResult> present(
    PaymentStart start, {
    bool pick = false,
  }) async {
    if (pick) picks++;
    return CardSheetResult(
      CardSheetOutcome.completed,
      card: ChosenCard(label: pick ? '···· 4444' : '···· 4242'),
    );
  }

  @override
  Future<CardSheetResult> confirm() async =>
      const CardSheetResult(CardSheetOutcome.completed);

  @override
  Future<CardSheetResult> presentSetup(CardSetup setup) async =>
      const CardSheetResult(CardSheetOutcome.cancelled);
}
