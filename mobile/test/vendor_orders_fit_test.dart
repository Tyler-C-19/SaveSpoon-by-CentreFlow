// The stall's Orders tab, Order Details and their dialogs at small screens
// and large text: nothing cut, nothing under the nav bar, phrases kept
// together. Everything runs against a fake server.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/widgets/scaled_icons.dart';
import 'package:savespoon/core/widgets/scroll_edge_fade.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/vendor_orders/domain/order_group.dart';
import 'package:savespoon/features/vendor_orders/domain/vendor_order.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_orders_page.dart';
import 'package:savespoon/features/vendor_orders/data/vendor_order_repository.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/collect_dialog.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/pickup_sheet.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_cancel_dialog.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_layout.dart';

import 'helpers.dart';
import 'vendor_order_repository_test.dart' show groupJson, vendorOrderJson;

const _cells = [(320.0, 1.0), (360.0, 1.5), (360.0, 2.0), (411.0, 2.0)];
const _height = 640.0;
// The tab shell's header above the page, and the floating nav bar with the
// space under it.
const _header = 64.0;
const _navBar = 100.0;

typedef _Respond = http.Response Function(http.Request request);

Future<void> _pump(
  WidgetTester tester,
  Widget page,
  _Respond respond, {
  required double width,
  required double scale,
  double height = _height,
  bool tab = true,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async => respond(request)),
  );
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: OrderRepository(api),
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: Size(width, height),
            textScaler: TextScaler.linear(scale),
            // A tab page sits between the header and the nav bar; dialogs
            // and sheets only keep clear of the status bar.
            padding: tab
                ? const EdgeInsets.only(top: _header, bottom: _navBar)
                : const EdgeInsets.only(top: 24),
          ),
          child: ScaledIcons(child: child!),
        ),
        home: Scaffold(body: page),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

int _lines(RenderParagraph text, String words) => {
  for (final box in text.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: words.length),
  ))
    box.top.round(),
}.length;

// Fully on screen and not under the soft edge of a scrolling area.
void _expectWhole(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  expect(finder.hitTestable(), findsOneWidget);
  expect(rect.bottom, lessThanOrEqualTo(_height));
  final fades = find.ancestor(
    of: finder,
    matching: find.byType(ScrollEdgeFade),
  );
  if (fades.evaluate().isNotEmpty) {
    expect(
      rect.bottom,
      lessThanOrEqualTo(tester.getRect(fades.first).bottom - 28),
      reason: 'clear of the fade',
    );
  }
}

void main() {
  setUpAll(loadRoboto);

  for (final (width, scale) in _cells) {
    testWidgets('the cancel dialog fits and keeps its full hint at $width px, '
        'x$scale', (tester) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showVendorCancelDialog(
              context,
              orders: [
                VendorOrder.fromJson(vendorOrderJson(item: 'Nasi Lemak')),
                VendorOrder.fromJson(
                  vendorOrderJson(id: 'o2', item: 'Teh Tarik'),
                ),
              ],
              customerName: 'Aisyah',
              sameItemOthers: 2,
            ),
            child: const Text('Open'),
          ),
        ),
        (request) => jsonResponse({}),
        width: width,
        scale: scale,
        tab: false,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final hint = find.text('Choose a reason');
      expect(hint, findsOneWidget);
      final box = tester.getRect(
        find.byKey(const ValueKey('vendor-cancel-reason')),
      );
      expect(tester.getRect(hint).bottom, lessThanOrEqualTo(box.bottom));
      expect(tester.getRect(hint).top, greaterThanOrEqualTo(box.top));
      expect(find.byKey(const ValueKey('vendor-cancel-fade')), findsOneWidget);
      final body = tester.widget<Text>(
        find.text("Aisyah is told the reason. This can't be undone."),
      );
      final context = tester.element(find.byType(AlertDialog));
      expect(body.style?.color, Theme.of(context).colorScheme.onSurfaceVariant);
      for (final key in ['vendor-cancel-confirm', 'vendor-cancel-keep']) {
        expect(find.byKey(ValueKey(key)).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('the collect dialog fits at $width px, x$scale', (
      tester,
    ) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCollectDialog(
              context,
              orders: [
                for (var i = 0; i < 6; i++)
                  VendorOrder.fromJson(
                    vendorOrderJson(id: 'o$i', item: 'Nasi Lemak Ayam $i'),
                  ),
              ],
              customerName: 'Aisyah',
              now: DateTime.now().add(const Duration(hours: 3)),
            ),
            child: const Text('Open'),
          ),
        ),
        (request) => jsonResponse({}),
        width: width,
        scale: scale,
        tab: false,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('collect-dialog-fade')), findsOneWidget);
      _expectWhole(tester, find.byKey(const ValueKey('collect-payment')));
      for (final key in ['collect-dialog-confirm', 'collect-dialog-not-yet']) {
        expect(find.byKey(ValueKey(key)).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('the pickup sheet keeps its buttons on screen at $width px, '
        'x$scale', (tester) async {
      final group = OrderGroup.fromJson(
        groupJson([
          for (var i = 0; i < 8; i++)
            vendorOrderJson(
              id: 'o$i',
              item: 'Nasi Lemak Ayam Berempah $i',
              status: 'pending',
            ),
        ], key: 'checkout-1'),
      );
      await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPickupSheet(
              context,
              group: group,
              repository: VendorOrderRepository(
                ApiClient(
                  client: MockClient((request) async => jsonResponse({})),
                ),
              ),
              now: DateTime.now().add(const Duration(hours: 3)),
            ),
            child: const Text('Open'),
          ),
        ),
        (request) => jsonResponse({}),
        width: width,
        scale: scale,
        tab: false,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('pickup-sheet-fade')), findsOneWidget);
      _expectWhole(tester, find.byKey(const ValueKey('collect-payment')));
      // Side by side only while both labels stay on one line.
      if (find
          .byKey(const ValueKey('text-button-pair-row'))
          .evaluate()
          .isNotEmpty) {
        for (final label in ['View Order Details', 'Not Yet']) {
          final text = tester.renderObject<RenderParagraph>(find.text(label));
          expect(_lines(text, label), 1, reason: '$label on one line');
        }
      }
      for (final key in [
        'pickup-sheet-collect',
        'pickup-sheet-view',
        'pickup-sheet-not-yet',
      ]) {
        expect(find.byKey(ValueKey(key)).hitTestable(), findsOneWidget);
      }
    });
  }

  testWidgets('a failed Confirm All shows its whole reason at large text', (
    tester,
  ) async {
    await _pump(
      tester,
      const VendorOrdersPage(),
      (request) {
        final path = request.url.path;
        if (path.endsWith('/summary')) {
          return jsonResponse({'toCollect': 2, 'value': 9, 'pending': 2});
        }
        if (path.endsWith('/confirm-all')) {
          return jsonResponse({
            'error': 'Sorry, this item just sold out.',
          }, 409);
        }
        return jsonResponse({
          'groups': [
            groupJson([vendorOrderJson()]),
          ],
          'hasMore': false,
        });
      },
      width: 360,
      scale: 2,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('confirm-all-pending')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-all-pending')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final strip = find.descendant(
      of: find.byType(SnackBar),
      matching: find.textContaining('sold out'),
    );
    expect(strip, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(strip);
    expect(paragraph.didExceedMaxLines, isFalse, reason: 'nothing cut');
    expect(find.byTooltip('Try Again'), findsOneWidget);
  });

  test('times keep AM/PM and money keeps RM on the same line', () {
    expect(
      keepTogether('Today, 8:39 AM - 10:39 AM'),
      'Today, 8:39\u00A0AM - 10:39\u00A0AM',
    );
    expect(
      keepTogether('Quantity: 99 · RM 128,650.50'),
      'Quantity: 99 · RM\u00A0128,650.50',
    );
  });

  test('pickup windows a few seconds apart count as one', () {
    final end = DateTime.now().add(const Duration(hours: 2));
    final group = OrderGroup.fromJson(
      groupJson([
        vendorOrderJson(id: 'o1', pickupEnd: end),
        vendorOrderJson(
          id: 'o2',
          pickupEnd: end.add(const Duration(seconds: 2)),
        ),
      ]),
    );
    expect(group.sharesPickup, isTrue);
    final later = OrderGroup.fromJson(
      groupJson([
        vendorOrderJson(id: 'o1', pickupEnd: end),
        vendorOrderJson(id: 'o2', pickupEnd: end.add(const Duration(hours: 1))),
      ]),
    );
    expect(later.sharesPickup, isFalse);
  });
}
