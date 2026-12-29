// The paying card on orders, messages that go with
// their page, the stall's payment methods, and the fades above Order Placed's
// and Payment Failed's buttons.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/utils/money_format.dart';
import 'package:savespoon/core/widgets/page_messages.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/listing.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/presentation/pages/order_confirmation_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/payments/data/card_payments.dart';
import 'package:savespoon/features/payments/data/card_sheet.dart';
import 'package:savespoon/features/payments/data/stripe_card_image.dart';
import 'package:savespoon/features/payments/data/payment_repository.dart';
import 'package:savespoon/core/widgets/app_button.dart';
import 'package:savespoon/features/payments/domain/payment.dart';
import 'package:savespoon/features/payments/presentation/pages/payment_processing_page.dart';
import 'package:savespoon/features/payments/presentation/widgets/card_brand_mark.dart';
import 'package:savespoon/features/seller_profile/presentation/pages/stall_page.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/vendor_pane.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;
import 'stripe_card_pictures.dart';

class _NoSheet implements CardSheet {
  @override
  Future<CardSheetResult> present(
    PaymentStart start, {
    bool pick = false,
  }) async => const CardSheetResult(CardSheetOutcome.cancelled);

  @override
  Future<CardSheetResult> confirm() async =>
      const CardSheetResult(CardSheetOutcome.cancelled);

  @override
  Future<CardSheetResult> presentSetup(CardSetup setup) async =>
      const CardSheetResult(CardSheetOutcome.cancelled);
}

String _inHours(int hours) =>
    DateTime.now().add(Duration(hours: hours)).toUtc().toIso8601String();

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> _paneListing(bool card) => {
  '_id': 'l1',
  'title': 'Nasi Lemak',
  'category': 'Rice',
  'isHalal': true,
  'originalPrice': 8,
  'discountedPrice': 4.5,
  'quantityAvailable': 3,
  'soldCount': 0,
  'pickupStart': _inHours(1),
  'pickupEnd': _inHours(3),
  'allergens': const <String>[],
  'otherAllergens': const <String>[],
  'status': 'active',
  'stallName': 'Warung Pak Din',
  'acceptsCard': card,
};

void main() {
  group('the paying card', () {
    test('reads as brand and last 4, or Card Payment when unknown', () {
      expect(cardLabel('visa', '4242'), 'Visa •••• 4242');
      expect(cardLabel('mastercard', '4444'), 'Mastercard •••• 4444');
      expect(cardLabel('somethingnew', '1111'), 'Card •••• 1111');
      expect(cardLabel(null, null), 'Card Payment');
      expect(cardLabel('visa', ''), 'Card Payment');
      expect(
        paymentMethodLine('card', 'paid', cardBrand: 'visa', cardLast4: '4242'),
        'Paid · Visa •••• 4242',
      );
      expect(paymentMethodLine('card', 'refunded'), 'Refunded · Card Payment');
      expect(
        paymentMethodLine(
          'card',
          'payment_failed',
          cardBrand: 'visa',
          cardLast4: '4242',
        ),
        'Visa •••• 4242',
      );
      expect(
        paymentMethodLine('pay_at_pickup', 'due_at_pickup', cardLast4: '4242'),
        'Pay at Pickup',
      );
    });

    test('comes with the order from the server', () {
      final order = Order.fromJson({
        ...orderJson(),
        'paymentMethod': 'card',
        'paymentStatus': 'paid',
        'cardBrand': 'visa',
        'cardLast4': '4242',
      });
      expect(order.paymentLineText, 'Paid · Visa •••• 4242');
      // Older paid orders have no card details.
      final older = Order.fromJson({
        ...orderJson(),
        'paymentMethod': 'card',
        'paymentStatus': 'paid',
      });
      expect(older.paymentLineText, 'Paid · Card Payment');
    });

    testWidgets('Order Placed shows it', (tester) async {
      _setSize(tester, const Size(411, 900));
      final api = ApiClient(client: MockClient((_) async => jsonResponse({})));
      await tester.pumpWidget(
        Provider<OrderRepository>.value(
          value: OrderRepository(api),
          child: MaterialApp(
            theme: AppTheme.light,
            home: OrderConfirmationPage(
              orders: [
                Order.fromJson({
                  ...orderJson(),
                  'paymentMethod': 'card',
                  'paymentStatus': 'paid',
                  'cardBrand': 'visa',
                  'cardLast4': '4242',
                }),
              ],
              onDone: (_) {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      // The logo in place of "Visa", the words for screen readers.
      expect(find.byKey(const ValueKey('card-brand-visa')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().contains('Paid · ') &&
              // The digits stay with their dots.
              widget.text.toPlainText().contains('••••\u00A04242'),
        ),
        findsOneWidget,
      );
    });
  });

  group('page messages', () {
    testWidgets('a message goes when another page opens or the page closes', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [PageMessageCloser()],
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => PageMessages.show(
                      ScaffoldMessenger.of(context),
                      const SnackBar(content: Text('Added to cart.')),
                    ),
                    child: const Text('add'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('next')),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AlertDialog(content: Text('hi')),
                    ),
                    child: const Text('dialog'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      expect(find.text('Added to cart.'), findsOneWidget);

      // A dialog over the page leaves it.
      await tester.tap(find.text('dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Added to cart.'), findsOneWidget);
      Navigator.of(tester.element(find.text('hi'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Added to cart.'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('next'), findsOneWidget);
      expect(find.text('Added to cart.'), findsNothing);
    });

    testWidgets('changing tab takes it away at once', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => PageMessages.show(
                  ScaffoldMessenger.of(context),
                  const SnackBar(content: Text('Added to cart.')),
                ),
                child: const Text('add'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      PageMessages.close();
      await tester.pump();
      expect(find.text('Added to cart.'), findsNothing);
      // Closing with nothing showing is fine.
      PageMessages.close();
    });
  });

  group('the stall pane', () {
    Future<void> openPane(
      WidgetTester tester, {
      required bool card,
      bool? cardNow,
    }) async {
      _setSize(tester, const Size(411, 900));
      final api = ApiClient(
        client: MockClient(
          (request) async => request.url.path == '/api/listings/l1'
              ? jsonResponse({'listing': _paneListing(cardNow ?? card)})
              : jsonResponse({
                  'vendor': {
                    'stallName': 'Warung Pak Din',
                    'address': 'Cafeteria A, UTM Skudai',
                    'phone': '012-345 6781',
                  },
                  'otherListings': const [],
                }),
        ),
      );
      final payments = CardPayments(
        sheet: _NoSheet(),
        repository: PaymentRepository(api),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ListingRepository>.value(value: ListingRepository(api)),
            Provider<OrderRepository>(create: (_) => OrderRepository(api)),
            Provider<CardPayments?>.value(value: payments),
            favouritesProvider((_) async => jsonResponse({'listingIds': []})),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showVendorPane(
                    context,
                    listing: Listing.fromJson(_paneListing(card)),
                    onOpenListing: (_) async {},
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
    }

    testWidgets('lists its payment methods', (tester) async {
      await openPane(tester, card: true);
      expect(
        find.byKey(const ValueKey('pane-payment-methods')),
        findsOneWidget,
      );
      expect(find.text('Pay at Pickup, Card Payment'), findsOneWidget);
    });

    testWidgets('reads the card setting again when it opens', (tester) async {
      await openPane(tester, card: false, cardNow: true);
      expect(find.text('Pay at Pickup, Card Payment'), findsOneWidget);
    });

    testWidgets('shows card turned off since the list loaded', (tester) async {
      await openPane(tester, card: true, cardNow: false);
      expect(find.text('Pay at Pickup, Card Payment'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pane-payment-methods')),
          matching: find.text('Pay at Pickup'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a stall without card says Pay at Pickup', (tester) async {
      await openPane(tester, card: false);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pane-payment-methods')),
          matching: find.text('Pay at Pickup'),
        ),
        findsOneWidget,
      );
    });
  });

  group('the stall page', () {
    Future<void> openStall(
      WidgetTester tester, {
      required bool card,
      bool? cardNow,
    }) async {
      _setSize(tester, const Size(411, 900));
      final api = ApiClient(
        client: MockClient(
          (request) async => request.url.path == '/api/listings/l1'
              ? jsonResponse({'listing': _paneListing(cardNow ?? card)})
              : jsonResponse({
                  'vendor': {
                    'stallName': 'Warung Pak Din',
                    'address': 'Cafeteria A, UTM Skudai',
                    'phone': '012-345 6781',
                  },
                  'bestSellers': const [],
                  'listings': const [],
                }),
        ),
      );
      final payments = CardPayments(
        sheet: _NoSheet(),
        repository: PaymentRepository(api),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ListingRepository>.value(value: ListingRepository(api)),
            Provider<OrderRepository>(create: (_) => OrderRepository(api)),
            Provider<CardPayments?>.value(value: payments),
            favouritesProvider((_) async => jsonResponse({'listingIds': []})),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: StallPage(
              listingId: 'l1',
              listing: Listing.fromJson(_paneListing(card)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists its payment methods', (tester) async {
      await openStall(tester, card: true);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('stall-payment-methods')),
          matching: find.text('Pay at Pickup, Card Payment'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('reads the card setting again when it opens', (tester) async {
      await openStall(tester, card: true, cardNow: false);
      expect(find.text('Pay at Pickup, Card Payment'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('stall-payment-methods')),
          matching: find.text('Pay at Pickup'),
        ),
        findsOneWidget,
      );
    });
  });

  group('fades above the buttons', () {
    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('Order Placed fades and fits at $width x $scale', (
          tester,
        ) async {
          _setSize(tester, Size(width, 640));
          final api = ApiClient(
            client: MockClient((_) async => jsonResponse({})),
          );
          final later = DateTime.now().add(const Duration(minutes: 30));
          await tester.pumpWidget(
            Provider<OrderRepository>.value(
              value: OrderRepository(api),
              child: MaterialApp(
                theme: AppTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: OrderConfirmationPage(
                  orders: [
                    for (var i = 0; i < 4; i++)
                      Order.fromJson({
                        ...orderJson(),
                        '_id': 'o$i',
                        'itemName': 'Nasi Lemak Ayam Goreng Berempah $i',
                        'cancelUntil': later.toUtc().toIso8601String(),
                      }),
                  ],
                  onDone: (_) {},
                ),
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 2));
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('order-placed-fade')),
            findsOneWidget,
          );
          final list = tester.getRect(find.byType(ListView).first);
          final cancel = tester.getRect(
            find.byKey(const ValueKey('order-placed-cancel')),
          );
          expect(
            list.bottom,
            lessThanOrEqualTo(cancel.top),
            reason: 'the list stops above the buttons',
          );
        });

        testWidgets('Payment Failed fades and fits at $width x $scale', (
          tester,
        ) async {
          _setSize(tester, Size(width, 640));
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: failedProcessing(
                ProcessingFailure(
                  label: 'Incomplete Payment',
                  reason: sheetClosedReason,
                  fromCart: true,
                  heldUntil: DateTime(2026, 11, 30, 15, 45),
                  triesLeft: 2,
                  canRetry: true,
                ),
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 2));
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('payment-failed-fade')),
            findsOneWidget,
          );
          // The note is under the timeline; long text needs a scroll.
          await tester.scrollUntilVisible(
            find.textContaining('3:45\u00a0PM'),
            200,
            scrollable: find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.textContaining('3:45\u00a0PM'), findsOneWidget);
          expect(find.text('You can try 2 more times.'), findsOneWidget);
        });
      }
    }
  });

  group('card logos', () {
    testWidgets('Visa and Mastercard show their logos; others the card icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: const [
                CardBrandMark(brand: 'visa'),
                CardBrandMark(brand: 'mastercard'),
                CardBrandMark(brand: 'amex'),
                CardBrandMark(brand: null),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('card-brand-visa')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('card-brand-mastercard')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('card-brand-fallback')),
        findsNWidgets(2),
      );
      expect(find.bySemanticsLabel('Visa'), findsOneWidget);
      expect(hasCardLogo('amex'), isFalse);
      expect(cardLogoAssets.keys, ['visa', 'mastercard']);
    });
  });

  group('Order Summary', () {
    test('a big price is shown in full with separators', () {
      expect(formatMoney(4.5), 'RM 4.50');
      expect(formatMoney(999.99), 'RM 999.99');
      expect(formatMoney(1000), 'RM 1,000.00');
      expect(formatMoney(1250), 'RM 1,250.00');
      expect(formatMoney(1299.5), 'RM 1,299.50');
      expect(formatMoney(3000000), 'RM 3,000,000.00');
    });

    for (final width in const [320.0, 360.0, 411.0]) {
      for (final scale in const [1.0, 1.3, 2.0]) {
        testWidgets('it fits at $width x $scale with a card payment', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final order = {
            ...orderJson(),
            'quantity': 999,
            'unitPrice': 1250.0,
            'totalPrice': 1248750.0,
            'paymentMethod': 'card',
            'paymentStatus': 'refund_pending',
            'cardBrand': 'visa',
            'cardLast4': '4242',
          };
          final api = ApiClient(
            client: MockClient((_) async => jsonResponse({'order': order})),
          );
          await tester.pumpWidget(
            Provider<OrderRepository>.value(
              value: OrderRepository(api),
              child: MaterialApp(
                theme: AppTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: const OrderDetailsPage(orderId: 'o1'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('999'), findsOneWidget);
          expect(find.text('RM 1,250.00'), findsOneWidget);
          expect(find.text('RM 1,248,750.00'), findsOneWidget);
          final payment = find.byKey(const ValueKey('details-payment'));
          expect(payment, findsOneWidget);
          expect(
            find.descendant(
              of: payment,
              matching: find.byKey(const ValueKey('card-brand-visa')),
            ),
            findsOneWidget,
          );
          // Total and Payment share a row from 360 dp at normal text;
          // otherwise Payment goes under Total.
          final total = tester.getRect(find.text('Total Price'));
          final label = tester.getRect(
            find.descendant(of: payment, matching: find.text('Payment')),
          );
          if (width >= 360 && scale < 1.3) {
            expect((total.top - label.top).abs(), lessThan(2));
          } else {
            expect(label.top, greaterThan(total.bottom));
          }
          // The status has its own field; Payment is just the card.
          final status = find.byKey(const ValueKey('details-payment-status'));
          expect(
            find.descendant(of: status, matching: find.text('Refund Pending')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: payment,
              matching: find.textContaining('Refund', findRichText: true),
            ),
            findsNothing,
          );
        });

        testWidgets('the Pay panel fits at $width x $scale', (tester) async {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: PaymentProcessingPage(
                step: ValueNotifier(ProcessingStep.ready),
                card: ValueNotifier(const ChosenCard(label: 'Visa •••• 4242')),
                amount: 12345.67,
                onPay: (_) {},
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull);
          expect(find.text('Pay RM 12,345.67'), findsOneWidget);
          // Change beside the card, a red Cancel Payment.
          expect(find.text('Change'), findsOneWidget);
          expect(find.text('Cancel Payment'), findsOneWidget);
        });
      }
    }

    testWidgets('a Pay at Pickup order has no Payment Status', (tester) async {
      tester.view.physicalSize = const Size(411, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = ApiClient(
        client: MockClient((_) async => jsonResponse({'order': orderJson()})),
      );
      await tester.pumpWidget(
        Provider<OrderRepository>.value(
          value: OrderRepository(api),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const OrderDetailsPage(orderId: 'o1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('details-payment-status')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('details-payment')),
          matching: find.text('Pay at Pickup'),
        ),
        findsOneWidget,
      );
    });
  });

  group('the Pay panel', () {
    testWidgets("Stripe's white pictures read as their brand; "
        'anything else is the plain icon', (tester) async {
      final read = await tester.runAsync(
        () async => [
          await brandFromStripeImage(stripeMastercardPicture),
          await brandFromStripeImage(stripeVisaPicture),
          await brandFromStripeImage('not base64!'),
        ],
      );
      expect(read, ['mastercard', 'visa', null]);

      // A filled box (like Amex's) is not taken for Mastercard.
      const w = 160, h = 100;
      final box = Uint8List(w * h * 4);
      for (var i = 3; i < box.length; i += 4) {
        box[i] = 255;
      }
      expect(brandFromPixels(box, w, h), isNull);
      expect(brandFromPixels(Uint8List(0), 0, 0), isNull);

      // An unknown brand on the Pay panel: the plain card icon.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PaymentProcessingPage(
            step: ValueNotifier(ProcessingStep.ready),
            card: ValueNotifier(
              const ChosenCard(label: '\u2066···· 1234\u2069'),
            ),
            amount: 2,
            onPay: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('card-pay-plain-mark')), findsOneWidget);
    });

    Widget panelFor(String brand) => MaterialApp(
      theme: AppTheme.light,
      home: PaymentProcessingPage(
        step: ValueNotifier(ProcessingStep.ready),
        card: ValueNotifier(
          ChosenCard(label: '\u2066···· 0005\u2069', brand: brand),
        ),
        amount: 2,
        onPay: (_) {},
      ),
    );

    testWidgets('UnionPay is named, with the plain icon, and can '
        'be paid', (tester) async {
      await tester.pumpWidget(panelFor('unionpay'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('UnionPay ••••\u00a00005'), findsOneWidget);
      expect(find.byKey(const ValueKey('card-pay-plain-mark')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-brand-refused')), findsNothing);
      final pay = tester.widget<AppButton>(
        find.byKey(const ValueKey('card-pay')),
      );
      expect(pay.onPressed, isNotNull);
    });

    testWidgets('a brand Stripe refuses says so and has no Pay', (
      tester,
    ) async {
      await tester.pumpWidget(panelFor('amex'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('American Express ••••\u00a00005'), findsOneWidget);
      expect(find.text(cardBrandRefusedText), findsOneWidget);
      final pay = tester.widget<AppButton>(
        find.byKey(const ValueKey('card-pay')),
      );
      expect(pay.onPressed, isNull);
      final change = tester.widget<TextButton>(
        find.byKey(const ValueKey('card-change')),
      );
      expect(change.onPressed, isNotNull);
    });

    testWidgets('with the server away there is only Back', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: failedProcessing(
            const ProcessingFailure(
              label: 'Payment Cancelled',
              title: 'Payment Cancelled',
              reason: serverDownCancelled,
              offersRetry: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.byKey(const ValueKey('payment-failed-try-again')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('payment-failed-back')), findsOneWidget);
      expect(find.text(serverDownCancelled), findsOneWidget);
    });

    testWidgets('Pay and Cancel Payment are the same size; the timeline '
        'spins while the card waits for Pay', (tester) async {
      tester.view.physicalSize = const Size(411, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PaymentProcessingPage(
            step: ValueNotifier(ProcessingStep.ready),
            card: ValueNotifier(const ChosenCard(label: '•••• 4242')),
            amount: 3.5,
            onPay: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final pay = tester.getSize(find.byKey(const ValueKey('card-pay')));
      final cancel = tester.getSize(find.byKey(const ValueKey('card-cancel')));
      expect(cancel.height, pay.height);
      expect(cancel.width, pay.width);
      // The timeline keeps spinning while the card waits for Pay;
      // the ring shows a card, not a spinner.
      expect(find.byKey(const ValueKey('step-working')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('processing-ring')),
          matching: find.byIcon(Icons.credit_card),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the working circle and its line are the same size and '
        'place as on Payment Cancelled', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PaymentProcessingPage(
            step: ValueNotifier(ProcessingStep.ready),
            card: ValueNotifier(const ChosenCard(label: '•••• 4242')),
            onPay: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final ring = tester.getRect(
        find.byKey(const ValueKey('processing-ring')),
      );
      final working = tester.widget<Text>(
        find.text('Check the card, then tap Pay.'),
      );
      expect(working.style?.color, AppColors.textMuted);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: failedProcessing(
            const ProcessingFailure(
              label: paymentCancelledTitle,
              title: paymentCancelledTitle,
              reason: customerCancelledReason,
              offersRetry: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final cancelled = tester.widget<Text>(
        find.byKey(const ValueKey('payment-failed-reason')),
      );
      expect(cancelled.style?.color, AppColors.textMuted);
      expect(working.style?.fontSize, cancelled.style?.fontSize);
      expect(working.style?.height, cancelled.style?.height);
      expect(
        tester.getRect(find.byKey(const ValueKey('payment-failed-mark'))),
        ring,
      );
    });
  });
}

// Payment Failed is a state of the processing screen.
Widget failedProcessing(ProcessingFailure why) => PaymentProcessingPage(
  step: ValueNotifier(ProcessingStep.failed),
  failure: ValueNotifier(why),
  onChoice: (_) {},
);
