// The vendor Order Details summary in two columns. Everything runs against a
// fake server.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_order_details_page.dart';

import 'helpers.dart';
import 'vendor_order_repository_test.dart' show groupJson, vendorOrderJson;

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

const _longName =
    'Muhammad Hafiz Aiman bin Ahmad Zulkarnain Syed Abdul Rahman Al-Haddad '
    'Tengku Ismail Iskandar Shahrin';

Map<String, dynamic> _order(String id, {bool arrival = true}) =>
    vendorOrderJson(
      id: id,
      item: 'Nasi Lemak Ayam Goreng Berempah Special With Extra Sambal',
      quantity: 120,
      total: 1234.5,
      extra: {
        'ref': '#A1B2C3',
        if (arrival)
          'arriveAround': DateTime.now()
              .add(const Duration(hours: 1))
              .toUtc()
              .toIso8601String(),
      },
    );

Future<void> _open(
  WidgetTester tester,
  Map<String, dynamic>? group, {
  double width = 411,
  double scale = 1,
  double height = 2400,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient(
      (request) async => group == null
          ? http.Response('', 200)
          : jsonResponse({'group': group, 'orderId': 'o1'}),
    ),
  );
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: OrderRepository(api),
      child: MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, height),
            textScaler: _AndroidText(scale),
          ),
          child: const VendorOrderDetailsPage(orderId: 'o1'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Rect _rect(WidgetTester tester, String key) =>
    tester.getRect(find.byKey(ValueKey(key)));

void main() {
  testWidgets('the summary pairs its fields in two columns', (tester) async {
    await _open(tester, groupJson([_order('o1')], name: 'Aisyah'));

    final ref = _rect(tester, 'vendor-details-ref');
    final ordered = _rect(tester, 'vendor-details-ordered');
    final pickup = _rect(tester, 'vendor-details-pickup');
    final arrival = _rect(tester, 'vendor-details-arrival');
    final customer = _rect(tester, 'vendor-details-customer');
    final total = _rect(tester, 'vendor-details-total');
    final payment = _rect(tester, 'vendor-details-payment');

    // Order Number | Ordered, then Pickup Time | Arrival Time.
    expect(ordered.top, ref.top);
    expect(ordered.left, greaterThan(ref.right));
    expect(arrival.top, pickup.top);
    expect(arrival.left, greaterThan(pickup.right));
    expect(pickup.top, greaterThan(ref.bottom - 1));
    // The customer gets the whole width, under the times.
    expect(customer.top, greaterThan(arrival.bottom - 1));
    expect(customer.width, greaterThan(ref.width * 1.5));
    // Total | Payment Method, last.
    expect(payment.top, total.top);
    expect(payment.left, greaterThan(total.right));
    expect(total.top, greaterThan(customer.bottom));
    // Both columns start at the same place.
    expect(ordered.left, arrival.left);
    expect(ordered.left, payment.left);
  });

  testWidgets('a checkout with different pickup times keeps the columns', (
    tester,
  ) async {
    final other = vendorOrderJson(
      id: 'o2',
      pickupEnd: DateTime.now().add(const Duration(hours: 5)),
      extra: {'ref': '#A1B2C3'},
    );
    await _open(
      tester,
      groupJson([_order('o1'), other], name: 'Aisyah', key: 'c1'),
    );

    // No shared pickup time: Arrival Time takes the left column.
    expect(find.byKey(const ValueKey('vendor-details-pickup')), findsNothing);
    expect(
      _rect(tester, 'vendor-details-arrival').left,
      _rect(tester, 'vendor-details-ref').left,
    );
    expect(find.text('Total Price'), findsOneWidget);
  });

  // Under 360 dp or at large text the fields stack, so no label, date or
  // price is split across lines.
  for (final width in [320.0, 360.0, 411.0]) {
    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      testWidgets('the summary fits at $width px, text x$scale', (
        tester,
      ) async {
        await _open(
          tester,
          groupJson([_order('o1', arrival: false)], name: _longName),
          width: width,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        // "No arrival time given" wraps instead of being cut off.
        final arrival = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('vendor-details-arrival')),
            matching: find.text('No arrival time given'),
          ),
        );
        expect(arrival.maxLines, isNull);
        expect(arrival.overflow, isNot(TextOverflow.ellipsis));
      });
    }
  }

  testWidgets('an unreadable reply shows the error with Try Again', (
    tester,
  ) async {
    await _open(tester, null, width: 360, height: 800, scale: 2);
    expect(tester.takeException(), isNull);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("Couldn't load this order"), findsOneWidget);
    expect(find.text(ServerMessages.unreadable), findsOneWidget);
    await tester.ensureVisible(find.text('Try Again'));
    expect(find.text('Try Again').hitTestable(), findsOneWidget);
  });

  // At large text the buttons scroll with the details instead of a pinned
  // bar covering most of the page.
  for (final (width, scale) in [(320.0, 1.5), (360.0, 1.5), (360.0, 2.0)]) {
    testWidgets('the buttons scroll with the page at $width px, x$scale', (
      tester,
    ) async {
      await _open(
        tester,
        groupJson([_order('o1')], name: 'Aisyah'),
        width: width,
        scale: scale,
        height: 800,
      );
      expect(tester.takeException(), isNull);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.bottomNavigationBar, isNull);
      final list = find.byType(ListView);
      await tester.drag(list, const Offset(0, -5000));
      await tester.pumpAndSettle();
      for (final key in [
        'vendor-details-collect',
        'vendor-details-confirm',
        'vendor-details-cancel',
      ]) {
        final button = find.byKey(ValueKey(key));
        expect(
          find.descendant(of: list, matching: button),
          findsOneWidget,
          reason: key,
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      }
      expect(find.text('Mark Collected'), findsOneWidget);
    });
  }
}
