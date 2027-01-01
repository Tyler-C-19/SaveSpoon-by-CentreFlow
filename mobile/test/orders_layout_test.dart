import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/reports/data/report_repository.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;

Map<String, dynamic> _order(
  String id, {
  String item = 'Nasi Lemak Ayam Berempah Special',
  String stallName = 'Warung Pak Din',
  bool ended = false,
}) => {
  ...orderJson(
    id: id,
    pickupEnd: DateTime.now().add(Duration(hours: ended ? -1 : 2)),
  ),
  'itemName': item,
  'stallName': stallName,
  'listingId': 'l-$id',
  'checkoutId': 'c-$id',
  'createdAt': DateTime.now().toUtc().toIso8601String(),
};

Map<String, dynamic> _bundle(List<Map<String, dynamic>> orders) => {
  'key': 'v1:c1',
  'stallName': 'Warung Pak Din',
  'checkoutId': 'c1',
  'totalPrice': orders.fold<num>(0, (sum, o) => sum + (o['totalPrice'] as num)),
  'orders': [
    for (final order in orders) {...order, 'checkoutId': 'c1'},
  ],
};

Map<String, dynamic> _single(Map<String, dynamic> order) => {
  'key': 'order:${order['_id']}',
  'stallName': order['stallName'],
  'totalPrice': order['totalPrice'],
  'orders': [order],
};

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required double width,
  required double scale,
  Map<String, dynamic>? details,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async {
      if (request.url.path == '/api/orders') {
        return jsonResponse({
          'bundles': [
            _single(_order('o1')),
            _bundle([_order('b1'), _order('b2', item: 'Teh Tarik')]),
          ],
          'hasMore': false,
        });
      }
      if (details != null && request.url.path == '/api/orders/o1') {
        return jsonResponse({'order': details});
      }
      return jsonResponse({});
    }),
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<OrderRepository>(create: (_) => OrderRepository(api)),
        Provider<ReportRepository>(create: (_) => ReportRepository(api)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {

  for (final (reason, words) in const [
    ('listing_removed', 'Cancelled by SaveSpoon: The listing was removed'),
    ('no_longer_available', 'Cancelled by SaveSpoon'),
  ]) {
    testWidgets('an order SaveSpoon cancelled ($reason) says who and why', (
      tester,
    ) async {
      await _pump(
        tester,
        const OrderDetailsPage(orderId: 'o1'),
        width: 411,
        scale: 1,
        details: {
          ..._order('o1'),
          'status': 'cancelled',
          'cancelledBy': 'admin',
          'cancelReason': reason,
          'cancelNote': 'This stall is no longer available',
        },
      );
      String shown(String key) => tester
          .widget<Text>(find.byKey(ValueKey(key)))
          .data!
          .replaceAll('\u00a0', ' ');
      expect(shown('order-cancelled-by'), words);
      expect(
        shown('order-cancelled-reason'),
        'Reason: This stall is no longer available',
      );
    });
  }

  for (final (width, scale) in const [(320.0, 1.0), (360.0, 2.0)]) {
    testWidgets(
      'Pickup Ended has a Report a Problem link that opens the report '
      'sheet at $width x$scale',
      (tester) async {
        await _pump(
          tester,
          const OrderDetailsPage(orderId: 'o1'),
          width: width,
          scale: scale,
          details: _order('o1', ended: true),
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('pickup-ended-box')), findsOneWidget);

        final link = find.byKey(const ValueKey('pickup-ended-report'));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('pickup-ended-box')),
            matching: link,
          ),
          findsOneWidget,
        );
        expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
        await tester.ensureVisible(link);
        await tester.pumpAndSettle();
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('report-sheet')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
