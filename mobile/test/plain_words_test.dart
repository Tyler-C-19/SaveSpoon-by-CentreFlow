import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/widgets/dialog_buttons.dart';
import 'package:savespoon/features/cart/domain/cart.dart';
import 'package:savespoon/features/cart/presentation/widgets/cart_stall_heading.dart';
import 'package:savespoon/features/orders/presentation/widgets/order_fields.dart';
import 'package:savespoon/features/payments/data/card_payments.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/text_with_action.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/vendor_pane.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/verified_badge.dart';

void main() {
  const pressed = {WidgetState.pressed};

  Future<ButtonStyle> themeOf(WidgetTester tester, {bool popup = false}) async {
    final button = TextButton(onPressed: () {}, child: const Text('Words'));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: popup ? DialogButtons(mainFirst: [button]) : button,
          ),
        ),
      ),
    );
    return TextButtonTheme.of(tester.element(find.byType(TextButton))).style!;
  }

  double opacity(WidgetTester tester) => tester
      .widgetList<Opacity>(
        find.ancestor(of: find.text('Words'), matching: find.byType(Opacity)),
      )
      .fold(1, (all, one) => all * one.opacity);

  testWidgets('a plain-word link only lightens while pressed', (tester) async {
    final style = await themeOf(tester);
    expect(style.overlayColor!.resolve(pressed), Colors.transparent);
    expect(style.splashFactory, NoSplash.splashFactory);
    final press = await tester.startGesture(
      tester.getCenter(find.text('Words')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 0.55);
    await press.up();
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
  });

  testWidgets('a pop-up button keeps its highlight', (tester) async {
    final style = await themeOf(tester, popup: true);
    expect(style.overlayColor!.resolve(pressed)!.a, greaterThan(0));
    expect(style.splashFactory, isNot(NoSplash.splashFactory));
    final press = await tester.startGesture(
      tester.getCenter(find.text('Words')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 1);
    await press.up();
    await tester.pumpAndSettle();
  });

  double shade(WidgetTester tester, String words) {
    expect(find.text(words), findsOneWidget);
    return tester
        .widgetList<Opacity>(
          find.ancestor(of: find.text(words), matching: find.byType(Opacity)),
        )
        .fold(1, (all, one) => all * one.opacity);
  }

  Future<void> show(WidgetTester tester, Widget child, {bool cards = false}) =>
      tester.pumpWidget(
        Provider<CardPayments?>.value(
          value: cards ? _NoCardsYet() : null,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: Center(child: child)),
          ),
        ),
      );

  // Holds [pressAt], or [words] themselves, and checks that only [words]
  // lighten and nothing shows behind them.
  Future<void> expectLightens(
    WidgetTester tester,
    String words, {
    String? pressAt,
    List<String> unchanged = const [],
  }) async {
    expect(shade(tester, words), 1);
    final at = find.text(pressAt ?? words);
    final ink = tester.widget<InkWell>(
      find.ancestor(of: at, matching: find.byType(InkWell)).first,
    );
    expect(ink.overlayColor!.resolve(pressed), Colors.transparent);
    expect(ink.splashFactory, NoSplash.splashFactory);

    final press = await tester.startGesture(tester.getCenter(at));
    await tester.pump(const Duration(milliseconds: 200));
    expect(shade(tester, words), 0.55);
    for (final other in unchanged) {
      expect(shade(tester, other), 1, reason: other);
    }
    await press.cancel();
    await tester.pumpAndSettle();
    expect(shade(tester, words), 1);
  }

  testWidgets('a stall name link only lightens while pressed', (tester) async {
    await show(tester, const StallNameLink(stallName: 'Kopi', listingId: 'l1'));
    await expectLightens(tester, 'Kopi');
  });

  testWidgets('the stall name on an order only lightens while pressed', (
    tester,
  ) async {
    await show(tester, const OrderStallRow(stallName: 'Kopi', listingId: 'l1'));
    await expectLightens(tester, 'Kopi');
  });

  testWidgets('the Verified label only lightens while pressed', (tester) async {
    await show(tester, const VerifiedTag());
    await expectLightens(tester, 'Verified');
  });

  testWidgets('the cart lightens the stall name or Directions, not both', (
    tester,
  ) async {
    await show(tester, CartStallHeading(stallName: 'Kopi', items: [_item()]));
    await expectLightens(tester, 'From Kopi', unchanged: ['Directions']);
    await expectLightens(tester, 'Directions', unchanged: ['From Kopi']);
  });

  testWidgets('with cards, pressing under the stall name lightens the name', (
    tester,
  ) async {
    await show(
      tester,
      CartStallHeading(stallName: 'Kopi', items: [_item()]),
      cards: true,
    );
    const others = ['Directions', 'Card Payment Accepted'];
    await expectLightens(tester, 'From Kopi', unchanged: others);
    await expectLightens(
      tester,
      'From Kopi',
      pressAt: 'Card Payment Accepted',
      unchanged: others,
    );
  });

  testWidgets('a green button keeps its highlight', (tester) async {
    await show(tester, ActionPill(label: 'Call', onTap: () {}));
    final ink = tester.widget<InkWell>(find.byType(InkWell));
    expect(ink.overlayColor, isNull);
    expect(ink.splashFactory, isNull);
  });
}

class _NoCardsYet extends Fake implements CardPayments {}

CartItem _item() => CartItem.fromJson({
  'listingId': 'l1',
  'itemName': 'Nasi Lemak',
  'stallName': 'Kopi',
  'quantity': 1,
  'unitPrice': 4.5,
  'lineTotal': 4.5,
  'available': true,
  'notices': const <String>[],
  'pickupLocation': const [103.63, 1.55],
  'acceptsCard': true,
});
