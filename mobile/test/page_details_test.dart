// Even boxes, whole lines and edges that show there is more, on the pages
// around them.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/widgets/chip_row.dart';
import 'package:savespoon/core/widgets/scroll_edge_fade.dart';
import 'package:savespoon/features/auth/presentation/widgets/role_selector.dart';
import 'package:savespoon/features/payments/presentation/pages/payment_processing_page.dart';
import 'package:savespoon/features/vendor_orders/data/vendor_order_repository.dart';
import 'package:savespoon/features/vendor_orders/domain/order_group.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/pickup_sheet.dart';

import 'helpers.dart';
import 'vendor_order_repository_test.dart' show groupJson, vendorOrderJson;

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 360,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: page!,
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the role cards match, or stack when a line would wrap', (
    tester,
  ) async {
    final cards = find.descendant(
      of: find.byType(RoleSelector),
      matching: find.byType(AnimatedContainer),
    );
    for (final width in [320.0, 360.0, 560.0, 700.0]) {
      await _pump(
        tester,
        ListView(
          children: [RoleSelector(role: 'customer', onChanged: (_) {})],
        ),
        width: width,
      );
      final vendor = tester.getRect(cards.first);
      final customer = tester.getRect(cards.last);
      expect(vendor.size, customer.size, reason: '$width');
      expect(vendor.top == customer.top, width >= 560, reason: '$width');
      expect(
        tester.getSize(find.text('Sell leftover stock')).height,
        tester.getSize(find.text('Buy surplus food')).height,
      );
    }
  });

  testWidgets('a text box that scrolls inside a list leaves its fade alone', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await _pump(
      tester,
      ScrollEdgeFade(
        color: Colors.white,
        child: ListView(
          children: [
            TextField(controller: controller, minLines: 1, maxLines: 3),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    Iterable<bool> edges() => tester
        .widgetList<Visibility>(
          find.descendant(
            of: find.byType(ScrollEdgeFade),
            matching: find.byWidgetPredicate(
              (widget) => widget is Visibility && widget.child is DecoratedBox,
            ),
          ),
        )
        .map((edge) => edge.visible);
    expect(edges(), [false, true]);
    await tester.enterText(find.byType(TextField), 'word ' * 60);
    await tester.pumpAndSettle();
    expect(edges(), [false, true]);
  });

  testWidgets('a chip row opens with its chosen chip in view', (tester) async {
    Widget row(int active) => ChipRow(
      key: ValueKey(active),
      padding: EdgeInsets.zero,
      children: [
        for (var i = 0; i < 6; i++)
          OpenInView(
            active: i == active,
            child: SizedBox(key: ValueKey('chip-$i'), width: 120, height: 48),
          ),
      ],
    );
    double left(int i) => tester
        .getRect(find.byKey(ValueKey('chip-$i'), skipOffstage: false))
        .left;

    await _pump(tester, row(1));
    expect(left(0), 0);
    await _pump(tester, row(3));
    expect(left(3), greaterThanOrEqualTo(0));
    expect(left(3) + 120, lessThanOrEqualTo(360 - 24));
    await _pump(tester, row(5));
    expect(left(5) + 120, 360);
  });

  testWidgets('a finished step says the order was sent', (tester) async {
    Future<void> show(int done) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: ProcessingTimeline(done: done)),
      ),
    );
    await show(1);
    expect(find.text('Sending Your Order'), findsOneWidget);
    await show(2);
    expect(find.text('Order Sent'), findsOneWidget);
    expect(find.text('Sending Your Order'), findsNothing);
  });

  for (final tomorrow in [true, false]) {
    testWidgets(
      'a scanned order for ${tomorrow ? 'tomorrow says so' : 'today '
                'has no day note'}',
      (tester) async {
        final now = DateTime(2026, 11, 6, 10);
        final end = DateTime(2026, 11, tomorrow ? 7 : 6, 14);
        await _pump(
          tester,
          PickupSheet(
            group: OrderGroup.fromJson(
              groupJson([vendorOrderJson(pickupEnd: end)]),
            ),
            repository: VendorOrderRepository(
              ApiClient(client: MockClient((_) async => jsonResponse({}))),
            ),
            now: now,
          ),
        );
        expect(
          find.byKey(const ValueKey('order-pickup-day')),
          tomorrow ? findsOneWidget : findsNothing,
        );
      },
    );
  }
}
