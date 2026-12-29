import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/orders/presentation/pages/order_confirmation_page.dart';
import 'package:savespoon/features/orders/presentation/pages/order_details_page.dart';
import 'package:savespoon/features/orders/presentation/widgets/arrival_time_sheet.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;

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

class _Server {
  _Server(this.order);

  Map<String, dynamic> order;
  final List<http.Request> puts = [];

  http.Response respond(http.Request request) {
    if (request.method == 'PUT') {
      puts.add(request);
      final time = (jsonDecode(request.body) as Map)['arriveAround'];
      order = {...order, 'arriveAround': time, 'arrivalSavesLeft': 1};
      return jsonResponse({'order': order, 'arrivalSavesLeft': 1});
    }
    return jsonResponse({'order': order});
  }
}

Map<String, dynamic> _order({
  String status = 'pending',
  int savesLeft = 3,
  DateTime? arrive,
  Map<String, dynamic> extra = const {},
}) => {
  ...orderJson(status: status),
  'arrivalSavesLeft': savesLeft,
  'arriveAround': ?arrive?.toUtc().toIso8601String(),
  ...extra,
};

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  double width = 800,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async => server.respond(request)),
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
          child: const OrderDetailsPage(orderId: 'o1'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test(
    'slots run every 15 minutes from opening, or from now, to pickup end',
    () {
      final start = DateTime(2026, 12, 7, 17);
      final end = DateTime(2026, 12, 7, 18);

      final before = arrivalSlots(start, end, DateTime(2026, 12, 7, 16));
      expect(before.map((slot) => slot.minute), [0, 15, 30, 45, 0]);
      expect(before.last, end);

      final during = arrivalSlots(start, end, DateTime(2026, 12, 7, 17, 20));
      expect(during.first, DateTime(2026, 12, 7, 17, 30));
      expect(during.last, end);

      final oddEnd = DateTime(2026, 12, 7, 17, 50);
      expect(
        arrivalSlots(start, oddEnd, DateTime(2026, 12, 7, 16)).last,
        oddEnd,
      );
      expect(arrivalSlots(start, end, DateTime(2026, 12, 7, 18, 1)), isEmpty);
      expect(
        arrivalSlots(
          start,
          start.add(const Duration(hours: 24)),
          DateTime(2026, 12, 7, 16),
        ).length,
        lessThanOrEqualTo(48),
      );
    },
  );

  testWidgets('an open order can be given an arrival time', (tester) async {
    final server = _Server(_order());
    await _open(tester, server);

    expect(find.text('Arrival Time'), findsOneWidget);
    expect(
      find.text('Not set. Let the stall know when to expect you.'),
      findsOneWidget,
    );

    // A tap outside leaves without saving anything.
    await tester.tap(find.text('Set Arrival Time'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('When Will You Arrive?'), findsNothing);
    expect(server.puts, isEmpty);

    await tester.tap(find.text('Set Arrival Time'));
    await tester.pumpAndSettle();

    expect(find.text('When Will You Arrive?'), findsOneWidget);
    expect(
      find.text('After this you can change it 2 more times.'),
      findsOneWidget,
    );
    // One wheel of times, not a grid of chips.
    expect(find.byKey(const ValueKey('arrival-wheel')), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    final save = find.byKey(const ValueKey('arrival-save'));
    expect(
      tester.widget<FilledButton>(save).onPressed,
      isNotNull,
      reason: 'the wheel always has a time picked',
    );
    expect(find.byKey(const ValueKey('arrival-clear')), findsNothing);

    await tester.drag(
      find.byKey(const ValueKey('arrival-wheel')),
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    final sent = DateTime.parse(
      (jsonDecode(server.puts.single.body) as Map)['arriveAround'] as String,
    );
    expect(server.puts.single.url.path, '/api/orders/o1/arrival');
    final start = DateTime.parse(server.order['pickupStart'] as String);
    final end = DateTime.parse(server.order['pickupEnd'] as String);
    expect(sent.isBefore(start) || sent.isAfter(end), isFalse);
    expect(sent.difference(start).inMinutes % 15, 0);
    expect(find.text('Arrival time saved.'), findsOneWidget);
    expect(find.textContaining("I'll arrive around"), findsOneWidget);
    expect(find.text('Change Arrival Time'), findsOneWidget);
  });

  testWidgets('a set time can be cleared', (tester) async {
    final server = _Server(
      _order(
        savesLeft: 2,
        arrive: DateTime.now().add(const Duration(minutes: 30)),
      ),
    );
    await _open(tester, server);

    await tester.tap(find.text('Change Arrival Time'));
    await tester.pumpAndSettle();
    expect(
      find.text('After this you can change it 1 more time.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Clear Arrival Time'));
    await tester.pumpAndSettle();

    expect(jsonDecode(server.puts.single.body), {'arriveAround': null});
    expect(find.text('Arrival time cleared.'), findsOneWidget);
  });

  testWidgets('after the last change the time is locked', (tester) async {
    final server = _Server(
      _order(
        savesLeft: 0,
        arrive: DateTime.now().add(const Duration(minutes: 30)),
      ),
    );
    await _open(tester, server);

    expect(find.text("Can't be changed again"), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.byKey(const ValueKey('arrival-change')), findsNothing);
  });

  testWidgets('a stall cancel shows the reason and no arrival time', (
    tester,
  ) async {
    final server = _Server(
      _order(
        status: 'cancelled',
        extra: {
          'cancelledBy': 'vendor',
          'cancelReason': 'sold_out',
          'cancelledAt': DateTime.now().toUtc().toIso8601String(),
        },
      ),
    );
    await _open(tester, server);

    expect(find.text('Order Cancelled'), findsOneWidget);
    expect(find.text('Cancelled by the\u00a0stall'), findsOneWidget);
    expect(find.text('Reason: Sold\u00a0out'), findsOneWidget);
    expect(find.byKey(const ValueKey('order-cancelled-on')), findsOneWidget);
    // Nothing is left to collect, so the pickup details are gone.
    expect(find.text('Pickup Details'), findsNothing);
    expect(find.byKey(const ValueKey('arrival-field')), findsNothing);
  });

  testWidgets(
    'a customer cancel says the customer cancelled, with the reason',
    (tester) async {
      final server = _Server(
        _order(
          status: 'cancelled',
          extra: {'cancelledBy': 'customer', 'cancelReason': 'changed_mind'},
        ),
      );
      await _open(tester, server);
      expect(find.text('You cancelled this\u00a0order'), findsOneWidget);
      expect(find.text('Reason: Changed My\u00a0Mind'), findsOneWidget);
      expect(find.text('Cancelled by the\u00a0stall'), findsNothing);
    },
  );

  testWidgets(
    'Order Placed asks in one box, a line per stall, above the items',
    (tester) async {
      tester.view.physicalSize = const Size(411, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final puts = <http.Request>[];
      final api = ApiClient(
        client: MockClient((request) async {
          puts.add(request);
          final time = (jsonDecode(request.body) as Map)['arriveAround'];
          return jsonResponse({
            'order': {...orderJson(), 'arriveAround': time},
            'arrivalSavesLeft': 2,
            'alsoSet': ['o2'],
          });
        }),
      );
      Order placed(String id, String stall) => Order.fromJson({
        ...orderJson(id: id),
        'stallName': stall,
        'arrivalSavesLeft': 3,
      });
      await tester.pumpWidget(
        Provider<OrderRepository>.value(
          value: OrderRepository(api),
          child: MaterialApp(
            theme: AppTheme.light,
            home: OrderConfirmationPage(
              orders: [
                placed('o1', 'Warung Pak Din'),
                placed('o2', 'Warung Pak Din'),
                placed('o3', 'Kafe Cendana'),
              ],
              onDone: (_) {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));

      // One box for the checkout, near the top.
      expect(find.byType(ArrivalPromptCard), findsOneWidget);
      expect(find.text('When will you arrive?'), findsOneWidget);
      expect(
        find.text(
          'Without a time, the stalls may not have your food ready when you '
          'arrive.',
        ),
        findsOneWidget,
      );
      final box = find.byKey(const ValueKey('order-placed-arrival'));
      expect(
        tester.getBottomLeft(box).dy,
        lessThan(tester.getTopLeft(find.byType(OrderSummaryCard).first).dy),
        reason: 'asked before the items, so a long order cannot hide it',
      );
      for (final stall in ['Warung Pak Din', 'Kafe Cendana']) {
        final line = find.byKey(ValueKey('order-placed-arrival-$stall'));
        expect(
          find.descendant(of: line, matching: find.text(stall)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: line, matching: find.text('Not set yet')),
          findsOneWidget,
        );
      }

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('order-placed-arrival-Warung Pak Din')),
          matching: find.text('Set Time'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('arrival-save')));
      await tester.pumpAndSettle();

      // One save for the stall, sent for its first order.
      expect(puts.single.url.path, '/api/orders/o1/arrival');
      final pakDin = find.byKey(
        const ValueKey('order-placed-arrival-Warung Pak Din'),
      );
      // The line notes the time down, and offers Change.
      expect(
        find.descendant(of: pakDin, matching: find.textContaining('Around ')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pakDin, matching: find.text('Change')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('order-placed-arrival-Kafe Cendana')),
          matching: find.text('Set Time'),
        ),
        findsOneWidget,
        reason: 'the other stall is still to set',
      );
      expect(
        find.text(
          'Without a time, that stall may not have your food ready when you '
          'arrive.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('one stall in the checkout is not named in the prompt', (
    tester,
  ) async {
    final api = ApiClient(
      client: MockClient((request) async => jsonResponse({})),
    );
    await tester.pumpWidget(
      Provider<OrderRepository>.value(
        value: OrderRepository(api),
        child: MaterialApp(
          theme: AppTheme.light,
          home: OrderConfirmationPage(
            orders: [
              Order.fromJson({...orderJson(), 'arrivalSavesLeft': 3}),
            ],
            onDone: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('When will you arrive?'), findsOneWidget);
  });

  for (final width in const [320.0, 360.0, 411.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('arrival time fits at $width px, text x$scale', (
        tester,
      ) async {
        final server = _Server(
          _order(
            savesLeft: 1,
            arrive: DateTime.now().add(const Duration(minutes: 30)),
            extra: {
              'itemName':
                  'Nasi Lemak Ayam Goreng Berempah Special With Extra Sambal',
              'pickupEnd': DateTime.now()
                  .add(const Duration(hours: 6))
                  .toUtc()
                  .toIso8601String(),
            },
          ),
        );
        await _open(tester, server, width: width, scale: scale);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Change Arrival Time'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // The last change warns about arriving late.
        expect(
          find.byKey(const ValueKey('arrival-last-change')),
          findsOneWidget,
        );
        expect(
          find.textContaining('your food may not be fresh'),
          findsOneWidget,
        );
        // Clear of the note above it.
        final note = tester.getRect(find.textContaining('Optional. The stall'));
        final warning = tester.getRect(
          find.byKey(const ValueKey('arrival-last-change')),
        );
        expect(warning.top - note.bottom, greaterThanOrEqualTo(12));
      });
    }
  }

  for (final width in const [320.0, 360.0, 411.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('the Order Placed arrival box fits at $width px, x$scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        Order placed(String id, String stall) => Order.fromJson({
          ...orderJson(id: id),
          'stallName': stall,
          'arrivalSavesLeft': 3,
        });
        await tester.pumpWidget(
          Provider<OrderRepository>.value(
            value: OrderRepository(
              ApiClient(
                client: MockClient((request) async => jsonResponse({})),
              ),
            ),
            child: MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: OrderConfirmationPage(
                orders: [
                  placed(
                    'o1',
                    'Warung Nasi Kandar Pak Din Original Sejak 1978',
                  ),
                  placed('o2', 'Kafe Cendana'),
                ],
                onDone: (_) {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        expect(find.byType(ArrivalPromptCard), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'the saved time opens on the wheel and Save waits for a different one',
    (tester) async {
      // 7 minutes past a 15-minute step: off the wheel's grid.
      final start = DateTime.now().add(const Duration(hours: 1));
      final saved = start.add(const Duration(minutes: 37));
      final server = _Server(
        _order(
          savesLeft: 2,
          arrive: saved,
          extra: {
            'pickupStart': start.toUtc().toIso8601String(),
            'pickupEnd': start
                .add(const Duration(hours: 2))
                .toUtc()
                .toIso8601String(),
          },
        ),
      );
      await _open(tester, server);
      await tester.tap(find.text('Change Arrival Time'));
      await tester.pumpAndSettle();

      final save = find.byKey(const ValueKey('arrival-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(find.text('Pick a different time'), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('arrival-wheel')),
        const Offset(0, -40),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      expect(find.text('Pick a different time'), findsNothing);
    },
  );
}
