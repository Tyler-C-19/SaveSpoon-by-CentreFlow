import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/presentation/widgets/food_thumbnail.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/presentation/widgets/order_card.dart';
import 'package:savespoon/features/orders/presentation/widgets/order_status_chip.dart';
import 'package:savespoon/features/vendor_orders/domain/order_group.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_orders_page.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/today_summary.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_cancel_dialog.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_order_card.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;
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

const _widths = [320.0, 360.0, 411.0];
const _sizes = [1.0, 1.3, 2.0];

const _longItem = 'Nasi Lemak Ayam Goreng Berempah Special With Extra Sambal';
const _longName = 'Muhammadiyahsyafiqah';

Map<String, dynamic> _order(
  String id, {
  String status = 'pending',
  Map<String, dynamic> extra = const {},
}) => vendorOrderJson(
  id: id,
  item: _longItem,
  quantity: 120,
  total: 1234.5,
  status: status,
  extra: {
    'ref': '#A1B2C3',
    'arriveAround': DateTime.now()
        .add(const Duration(hours: 1))
        .toUtc()
        .toIso8601String(),
    ...extra,
  },
);

final _single = groupJson([_order('o1')], name: _longName);
final _cancelled = groupJson([
  _order(
    'o2',
    status: 'cancelled',
    extra: {'cancelledBy': 'customer', 'cancelReason': 'cannot_make_pickup'},
  ),
], name: _longName);
final _checkout = groupJson(
  [
    for (final id in ['g1', 'g2', 'g3', 'g4']) _order(id),
  ],
  name: _longName,
  key: 'checkout-1',
);

Future<void> _pumpAt(
  WidgetTester tester,
  Widget child, {
  required double width,
  required double scale,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async {
      if (request.url.path.endsWith('/summary')) {
        return jsonResponse({
          'toCollect': 128,
          'value': 98765.43,
          'pending': 117,
        });
      }
      return jsonResponse({
        'groups': [_single, _checkout, _cancelled],
        'hasMore': false,
      });
    }),
  );
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: OrderRepository(api),
      child: MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 2400),
            textScaler: _AndroidText(scale),
          ),
          child: Scaffold(body: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// The photo is 88 px wide, at least square and as tall as the
// text; the status chip sits on the title's line at the right; the placed
// time is on the bottom line, under the photo.
void _expectCardLayout(WidgetTester tester, Finder card, Finder title) {
  Rect inCard(Finder f) =>
      tester.getRect(find.descendant(of: card, matching: f).first);
  final box = tester.getRect(card);
  final photo = inCard(find.byType(FoodThumbnail));
  final chip = inCard(find.byType(OrderStatusChip));
  final name = tester.getRect(find.descendant(of: card, matching: title));
  final placed = inCard(find.byKey(const ValueKey('order-placed')));
  expect(photo.width, moreOrLessEquals(FoodThumbnail.fillSize));
  expect(photo.height, greaterThanOrEqualTo(photo.width - 0.5));
  expect(chip.top, moreOrLessEquals(name.top, epsilon: 6));
  expect(chip.left, greaterThanOrEqualTo(name.right));
  expect(box.right - chip.right, lessThan(16));
  expect(placed.top, greaterThan(photo.bottom));
  expect(placed.left, moreOrLessEquals(photo.left, epsilon: 1));
  final lines = find.descendant(of: card, matching: find.byType(OrderLine));
  final lastLine = tester.getRect(lines.last);
  expect(photo.bottom, greaterThanOrEqualTo(lastLine.bottom - 0.5));
}

void main() {
  for (final width in _widths) {
    for (final scale in _sizes) {
      testWidgets('the Orders tab fits at $width px, text x$scale', (
        tester,
      ) async {
        await _pumpAt(
          tester,
          const VendorOrdersPage(listingId: 'l1', listingName: _longItem),
          width: width,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        // The item chip and the tabs share one row that scrolls sideways
        // instead of overflowing; its right edge fades while chips are hidden.
        final chip = tester.getRect(
          find.byKey(const ValueKey('vendor-order-filter')),
        );
        final row = tester.getRect(
          find.byKey(const ValueKey('vendor-order-tabs')),
        );
        expect(chip.top, greaterThanOrEqualTo(row.top));
        expect(chip.bottom, lessThanOrEqualTo(row.bottom));
        final scroll = tester.widget<SingleChildScrollView>(
          find.descendant(
            of: find.byKey(const ValueKey('vendor-order-tabs')),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect(scroll.scrollDirection, Axis.horizontal);
        final position = scroll.controller!.position;
        if (position.maxScrollExtent > 0) {
          final mask = tester.widget<ShaderMask>(
            find.byKey(const ValueKey('fading-chip-row')),
          );
          final shader = mask.shaderCallback(
            const Rect.fromLTWH(0, 0, 300, 40),
          );
          expect(shader, isNotNull);
          await tester.drag(
            find.byKey(const ValueKey('vendor-order-tabs')),
            const Offset(-2000, 0),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('History'), findsOneWidget);
        }
        expect(find.byType(VendorOrderCard), findsWidgets);
        expect(find.byType(TodaySummaryCard), findsOneWidget);
      });

      testWidgets('cards alone fit at $width px, text x$scale', (tester) async {
        final now = DateTime.now();
        await _pumpAt(
          tester,
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                for (final json in [_single, _checkout, _cancelled])
                  VendorOrderCard(
                    group: OrderGroup.fromJson(json),
                    now: now,
                    showPlacedDate: true,
                    onOpen: () {},
                    onConfirm: () {},
                    onCancel: () {},
                  ),
              ],
            ),
          ),
          width: width,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(VendorOrderCard), findsNWidgets(3));
        for (var i = 0; i < 3; i++) {
          _expectCardLayout(
            tester,
            find.byType(VendorOrderCard).at(i),
            find.byKey(const ValueKey('vendor-order-title')),
          );
        }
      });

      testWidgets('customer cards fit at $width px, text x$scale', (
        tester,
      ) async {
        final now = DateTime.now();
        await _pumpAt(
          tester,
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                for (final status in ['pending', 'confirmed', 'cancelled'])
                  OrderCard(
                    order: Order.fromJson({
                      ...orderJson(id: status, status: status),
                      'itemName': _longItem,
                      'stallName': 'Warung Pak Din Din Nasi Kandar',
                      'quantity': 120,
                      'totalPrice': 1234.5,
                    }),
                    now: now,
                    showPlacedDate: true,
                    onInfo: () {},
                  ),
                OrderCard(
                  order: Order.fromJson({...orderJson(id: 'short')}),
                  now: now,
                  onInfo: () {},
                ),
              ],
            ),
          ),
          width: width,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(OrderCard), findsNWidgets(4));
        for (var i = 0; i < 4; i++) {
          _expectCardLayout(
            tester,
            find.byType(OrderCard).at(i),
            find.text(i < 3 ? _longItem : 'Nasi Lemak'),
          );
        }
      });

      // Huge figures never crowd each other.
      testWidgets(
        'huge summary figures keep apart at $width px, text x$scale',
        (tester) async {
          await _pumpAt(
            tester,
            Padding(
              padding: const EdgeInsets.all(16),
              child: TodaySummaryCard(
                summary: const TodaySummary(
                  toCollect: 128000,
                  value: 20699715,
                  pending: 99999,
                ),
                onConfirmAll: () {},
                onCancelAll: () {},
              ),
            ),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          Rect number(String key) => tester.getRect(
            find
                .descendant(
                  of: find.byKey(ValueKey(key)),
                  matching: find.byType(Text),
                )
                .first,
          );
          final orders = number('today-orders');
          final value = number('today-value');
          final pending = number('today-pending');
          expect(find.text('RM 20.7m'), findsOneWidget);
          expect(value.left - orders.right, greaterThanOrEqualTo(12));
          expect(pending.left - value.right, greaterThanOrEqualTo(12));
        },
      );

      testWidgets('To Prepare Today fits at $width px, text x$scale', (
        tester,
      ) async {
        await _pumpAt(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showToPrepareSheet(
                context,
                ValueNotifier(
                  TodaySummary(
                    toCollect: 3,
                    value: 12,
                    pending: 0,
                    toPrepare: [
                      PrepareItem(
                        _longItem,
                        120,
                        times: [
                          PrepareTime(100, DateTime(2026, 12, 7, 12)),
                          PrepareTime(
                            15,
                            DateTime(2026, 12, 7, 13, 30),
                            arrival: true,
                          ),
                          PrepareTime(
                            5,
                            DateTime(2026, 12, 7, 14, 45),
                            arrival: true,
                          ),
                        ],
                      ),
                      PrepareItem(
                        _longItem.substring(0, 30),
                        1,
                        times: [
                          PrepareTime(
                            1,
                            DateTime(2026, 12, 7, 13, 30),
                            arrival: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
          width: width,
          scale: scale,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('to-prepare-sheet')), findsOneWidget);
      });

      testWidgets('the cancel dialog fits at $width px, text x$scale', (
        tester,
      ) async {
        await _pumpAt(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showVendorCancelDialog(
                context,
                orders: OrderGroup.fromJson(_checkout).orders,
                customerName: _longName,
                sameItemOthers: 12,
              ),
              child: const Text('Open'),
            ),
          ),
          width: width,
          scale: scale,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Cancel 4 Orders'), findsOneWidget);
      });
    }
  }
}
