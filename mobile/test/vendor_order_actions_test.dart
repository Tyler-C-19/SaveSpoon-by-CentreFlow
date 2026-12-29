import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/notifications/data/notification_repository.dart';
import 'package:savespoon/features/notifications/data/push_platform.dart';
import 'package:savespoon/features/notifications/domain/app_notification.dart';
import 'package:savespoon/features/notifications/presentation/providers/notifications_controller.dart';
import 'package:savespoon/features/notifications/presentation/notification_links.dart';
import 'package:savespoon/features/listings/presentation/widgets/food_thumbnail.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/presentation/widgets/order_status_chip.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_order_details_page.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/today_summary.dart'
    show orderActionHeight;
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_order_card.dart';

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

class _PushStream extends NoPush {
  _PushStream(this.controller);

  final StreamController<PushMessage> controller;

  @override
  Stream<PushMessage> get received => controller.stream;
}

class _Server {
  _Server(this.group);

  Map<String, dynamic>? group;
  final List<http.Request> requests = [];
  // While set, actions wait for it, like a slow network.
  Completer<void>? hold;

  http.Response respond(http.Request request) {
    requests.add(request);
    if (request.method == 'GET') {
      final found = group;
      return found == null
          ? jsonResponse({'error': "We couldn't find this order."}, 404)
          : jsonResponse({'group': found, 'orderId': 'x'});
    }
    if (request.url.path.endsWith('/confirm')) {
      return jsonResponse({
        'confirmed': [vendorOrderJson(status: 'confirmed')],
      });
    }
    return jsonResponse({
      'cancelled': [
        vendorOrderJson(status: 'cancelled'),
        vendorOrderJson(id: 'o9', status: 'cancelled'),
      ],
    });
  }

  List<http.Request> get posts => [
    for (final request in requests)
      if (request.method == 'POST') request,
  ];
}

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  double width = 800,
  double scale = 1,
  NotificationsController? controller,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async {
      if (request.method == 'POST') await server.hold?.future;
      return server.respond(request);
    }),
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<OrderRepository>.value(value: OrderRepository(api)),
        if (controller != null)
          ChangeNotifierProvider<NotificationsController>.value(
            value: controller,
          ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 2400),
            textScaler: _AndroidText(scale),
          ),
          child: const VendorOrderDetailsPage(orderId: 'o1'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _checkout() => groupJson([
  vendorOrderJson(id: 'o1', item: 'Mee Goreng', quantity: 1, total: 3.5),
  vendorOrderJson(
    id: 'o2',
    item: 'Roti Jala',
    quantity: 1,
    total: 2,
    extra: {'otherOpenForItem': 1},
  ),
  vendorOrderJson(
    id: 'o3',
    item: 'Teh Tarik',
    status: 'confirmed',
    quantity: 1,
    total: 1.5,
  ),
], key: 'checkout-1');

// Mark Collected full width, then Cancel and Confirm side by side under
// it at the same height, in a bar pinned to the bottom of the page.
void _expectActionBar(WidgetTester tester) {
  final collect = tester.getRect(
    find.byKey(const ValueKey('vendor-details-collect')),
  );
  final cancel = tester.getRect(
    find.byKey(const ValueKey('vendor-details-cancel')),
  );
  final confirm = tester.getRect(
    find.byKey(const ValueKey('vendor-details-confirm')),
  );
  final page = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(collect.width, greaterThan(page.width - 40), reason: 'full width');
  expect(cancel.top, greaterThan(collect.bottom));
  expect(confirm.top, moreOrLessEquals(cancel.top, epsilon: 0.5));
  expect(confirm.left, greaterThan(cancel.right), reason: 'Cancel left');
  expect(confirm.right, greaterThan(page.width - 40), reason: 'fills the row');
  for (final button in [cancel, confirm]) {
    expect(button.height, moreOrLessEquals(collect.height, epsilon: 0.5));
  }
  expect(page.height - cancel.bottom, lessThan(40), reason: 'pinned low');
}

void main() {
  testWidgets('one order shows its details and can be confirmed', (
    tester,
  ) async {
    final arrive = DateTime.now().add(const Duration(minutes: 90));
    final server = _Server(
      groupJson([
        vendorOrderJson(
          extra: {'arriveAround': arrive.toUtc().toIso8601String()},
        ),
      ]),
    );
    await _open(tester, server);

    // One "Order Summary" section with the order
    // number first, no repeated label, and the price said once (Total).
    expect(find.text('Order Summary'), findsOneWidget);
    expect(find.text('Customer'), findsOneWidget);
    expect(find.text('Aisyah'), findsOneWidget);
    expect(find.text('Order Number'), findsOneWidget);
    expect(find.text('#O1'), findsOneWidget);
    expect(find.text('Pay at Pickup'), findsOneWidget);
    expect(find.text('RM\u00A09.00'), findsOneWidget);
    expect(find.text('Quantity: 2'), findsOneWidget);
    // The status sits beside the item name, once, like the order
    // cards; the summary heading has none for a single order.
    expect(find.text('Pending'), findsOneWidget);
    expect(find.byKey(const ValueKey('vendor-details-status')), findsNothing);
    final pill = tester.getRect(find.text('Pending'));
    final name = tester.getRect(find.text('Nasi Lemak'));
    expect(pill.top, moreOrLessEquals(name.top, epsilon: 8));
    expect(pill.left, greaterThan(name.right));
    expect(find.textContaining('Arriving around'), findsOneWidget);
    expect(
      find.text('Confirm Item'),
      findsNothing,
      reason: 'single orders use the page buttons',
    );
    _expectActionBar(tester);
    expect(find.text('Mark Collected'), findsOneWidget);
    expect(
      tester.widget(find.byKey(const ValueKey('vendor-details-collect'))),
      isA<FilledButton>(),
    );
    expect(
      tester.widget(find.byKey(const ValueKey('vendor-details-confirm'))),
      isA<OutlinedButton>(),
    );
    expect(
      tester.widget(find.byKey(const ValueKey('vendor-details-cancel'))),
      isA<OutlinedButton>(),
    );

    await tester.tap(find.text('Confirm Order'));
    await tester.pumpAndSettle();
    expect(server.posts.single.url.path, '/api/orders/vendor/o1/confirm');
    expect(jsonDecode(server.posts.single.body), {'wholeGroup': false});
    expect(find.text('Order confirmed.'), findsOneWidget);
  });

  testWidgets('a checkout lists each item with its own buttons', (
    tester,
  ) async {
    final server = _Server(_checkout());
    await _open(tester, server);

    expect(find.text('Order Summary'), findsOneWidget);
    expect(find.text('3 Items'), findsOneWidget);
    expect(find.text('No arrival time given'), findsOneWidget);
    expect(find.text('Total Price'), findsOneWidget);
    expect(find.text('RM\u00A07.00'), findsOneWidget);
    expect(find.text('Confirm All (2)'), findsOneWidget);
    expect(find.text('Cancel All (3)'), findsOneWidget);
    expect(find.byKey(const ValueKey('vendor-item-confirm-o3')), findsNothing);
    expect(find.byKey(const ValueKey('vendor-item-cancel-o3')), findsOneWidget);
    // Item buttons match the order card: a matched pair, red outlined Cancel
    // and light green Confirm.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('vendor-item-confirm-o2')),
        matching: find.text('Confirm'),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget(find.byKey(const ValueKey('vendor-item-cancel-o2'))),
      isA<OutlinedButton>(),
    );
    // The pill sits beside the item name at the right, like the
    // order cards. The buttons sit beside the photo at the right,
    // level with its bottom, with no empty line under it.
    final tile = tester.getRect(find.byKey(const ValueKey('vendor-item-o3')));
    final pill = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('vendor-item-o3')),
        matching: find.byType(OrderStatusChip),
      ),
    );
    final name = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('vendor-item-title-o3')),
        matching: find.text('Teh Tarik'),
      ),
    );
    final photo = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('vendor-item-o3')),
        matching: find.byType(FoodThumbnail),
      ),
    );
    final cancelO3 = tester.getRect(
      find.byKey(const ValueKey('vendor-item-cancel-o3')),
    );
    expect(pill.top, moreOrLessEquals(name.top, epsilon: 6));
    expect(tile.right - pill.right, lessThan(16));
    expect(photo.width, moreOrLessEquals(FoodThumbnail.fillSize));
    expect(cancelO3.left, greaterThan(photo.right));
    expect(cancelO3.bottom, moreOrLessEquals(photo.bottom, epsilon: 1));
    // Only the box's padding, border and gap below it under the photo.
    expect(tile.bottom - photo.bottom, lessThanOrEqualTo(17.5));
    // A confirmed item has Collect where Confirm was, at the right.
    final collectO3 = tester.getRect(
      find.byKey(const ValueKey('vendor-item-collect-o3')),
    );
    expect(tile.right - collectO3.right, lessThan(16));
    expect(cancelO3.right, lessThan(collectO3.left));
    // Small buttons: drawn 32 px tall inside a 48 dp tap area.
    final drawn = tester.getRect(
      find
          .descendant(
            of: find.byKey(const ValueKey('vendor-item-cancel-o3')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(drawn.height, moreOrLessEquals(orderActionHeight, epsilon: 0.5));
    expect(
      tester
          .getSize(find.byKey(const ValueKey('vendor-item-cancel-o3')))
          .height,
      greaterThanOrEqualTo(48),
    );
    expect(photo.bottom - drawn.bottom, lessThanOrEqualTo(8.5));
    // The order number is bold at body size, not larger.
    final number = tester.widget<Text>(find.text('#O1'));
    expect(number.style?.fontWeight, FontWeight.w800);
    expect(
      number.style?.fontSize,
      Theme.of(tester.element(find.text('#O1'))).textTheme.bodyMedium?.fontSize,
    );
    // Items differ (two pending, one confirmed), so each shows its pill.
    expect(find.text('Confirmed'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('vendor-item-confirm-o2')));
    await tester.pumpAndSettle();
    expect(server.posts.last.url.path, '/api/orders/vendor/o2/confirm');

    await tester.tap(find.text('Confirm All (2)'));
    await tester.pumpAndSettle();
    expect(server.posts.last.url.path, '/api/orders/vendor/o1/confirm');
    expect(jsonDecode(server.posts.last.body), {'wholeGroup': true});
  });

  // Confirming one item of a checkout must not make the other items'
  // buttons jump up and down.
  testWidgets('confirming one item leaves the other items where they were', (
    tester,
  ) async {
    // One pickup time for every order, as in a real checkout.
    final end = DateTime.now().add(const Duration(hours: 3));
    Map<String, dynamic> item(
      String id,
      String name, {
      String status = 'pending',
      Map<String, dynamic> extra = const {},
    }) => vendorOrderJson(
      id: id,
      item: name,
      quantity: 1,
      status: status,
      pickupEnd: end,
      extra: extra,
    );
    final pending = _Server(
      groupJson([
        item('o1', 'Nasi Campur Set'),
        item('o2', 'Bubur Cha Cha'),
        item('o3', 'Nasi Lemak Ayam'),
        item('o4', 'Mee Rebus'),
      ], key: 'checkout-1'),
    );
    await _open(tester, pending, width: 411);
    Rect at(String key) => tester.getRect(find.byKey(ValueKey(key)));
    final before = {
      for (final id in ['o2', 'o3', 'o4']) id: at('vendor-item-cancel-$id'),
    };
    expect(
      at('vendor-item-cancel-o2').center.dy,
      closeTo(at('vendor-item-confirm-o2').center.dy, 1),
      reason: 'Cancel and Confirm stay on one line',
    );

    // The server now says o1 is confirmed and o4 cancelled.
    pending.group = groupJson([
      item('o1', 'Nasi Campur Set', status: 'confirmed'),
      item('o2', 'Bubur Cha Cha'),
      item('o3', 'Nasi Lemak Ayam'),
      item(
        'o4',
        'Mee Rebus',
        status: 'cancelled',
        extra: {'cancelledBy': 'vendor'},
      ),
    ], key: 'checkout-1');
    await tester.tap(find.byKey(const ValueKey('vendor-item-confirm-o1')));
    await tester.pumpAndSettle();

    for (final id in ['o2', 'o3']) {
      expect(at('vendor-item-cancel-$id').top, before[id]!.top, reason: id);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a checkout has Cancel All and Confirm All in the bottom bar', (
    tester,
  ) async {
    await _open(tester, _Server(_checkout()));
    _expectActionBar(tester);
    expect(find.text('Cancel All (3)'), findsOneWidget);
    expect(find.text('Confirm All (2)'), findsOneWidget);
    // The last item scrolls up clear of the bar.
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    final bar = tester.getRect(
      find.byKey(const ValueKey('vendor-details-bar')),
    );
    final last = tester.getRect(
      find.byKey(const ValueKey('vendor-item-cancel-o3')),
    );
    expect(last.bottom, lessThanOrEqualTo(bar.top));
    // Each item keeps its own small buttons.
    final item = tester.getRect(
      find.byKey(const ValueKey('vendor-item-cancel-o1')),
    );
    final cancel = tester.getRect(
      find.byKey(const ValueKey('vendor-details-cancel')),
    );
    expect(item.height, lessThan(cancel.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a quick action shows no spinner; a slow one shows it', (
    tester,
  ) async {
    final server = _Server(groupJson([vendorOrderJson()]));
    await _open(tester, server);
    final bar = find.byKey(const ValueKey('vendor-details-bar'));
    Finder spinnerInBar() => find.descendant(
      of: bar,
      matching: find.byType(CircularProgressIndicator),
    );

    server.hold = Completer<void>();
    await tester.tap(find.text('Confirm Order'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(spinnerInBar(), findsNothing);
    expect(find.text('Confirm Order'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(spinnerInBar(), findsOneWidget, reason: 'slow by now');

    server.hold!.complete();
    server.hold = null;
    await tester.pumpAndSettle();
    expect(spinnerInBar(), findsNothing);
    expect(find.text('Order confirmed.'), findsOneWidget);
  });

  testWidgets('after Confirm All the buttons fade across without moving', (
    tester,
  ) async {
    final server = _Server(
      groupJson([
        vendorOrderJson(id: 'o1'),
        vendorOrderJson(id: 'o2', item: 'Teh Tarik'),
      ], key: 'checkout-1'),
    );
    await _open(tester, server);
    expect(find.text('Mark All Collected\u00A0(2)'), findsOneWidget);
    final collect = tester.getRect(
      find.byKey(const ValueKey('vendor-details-collect')),
    );
    final half = tester.getRect(
      find.byKey(const ValueKey('vendor-details-cancel')),
    );
    expect(half.width, lessThan(collect.width / 2));

    server.group = groupJson([
      vendorOrderJson(id: 'o1', status: 'confirmed'),
      vendorOrderJson(id: 'o2', item: 'Teh Tarik', status: 'confirmed'),
    ], key: 'checkout-1');
    await tester.tap(find.text('Confirm All (2)'));
    await tester.pump();
    // Running: the buttons keep their look (no grey flash) but take no taps.
    for (final key in ['vendor-details-collect', 'vendor-details-cancel']) {
      final button = tester.widget<ButtonStyleButton>(
        find.byKey(ValueKey(key)).first,
      );
      expect(button.onPressed, isNotNull, reason: key);
    }
    await tester.pump();
    final icon = tester.getRect(find.byIcon(Icons.check_circle_outline).first);

    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      // Nothing slides or stretches on the way: each Cancel is the old half
      // width or the new full width, and the old set's icon stays put.
      for (final rect
          in tester
              .widgetList(find.byKey(const ValueKey('vendor-details-cancel')))
              .map((w) => tester.getRect(find.byWidget(w)))) {
        expect(
          (rect.width - half.width).abs() < 0.5 ||
              (rect.width - collect.width).abs() < 0.5,
          isTrue,
          reason: '$rect',
        );
      }
      if (find.text('Mark All Collected\u00A0(2)').evaluate().isNotEmpty) {
        expect(
          tester.getRect(find.byIcon(Icons.check_circle_outline).first),
          icon,
        );
      }
      // The old set fades out before the new one fades in: never both.
      final shown = [
        for (final label
            in find.text('Mark All Collected\u00A0(2)').evaluate().toList())
          tester
              .widget<FadeTransition>(
                find
                    .ancestor(
                      of: find.byWidget(label.widget),
                      matching: find.byType(FadeTransition),
                    )
                    .first,
              )
              .opacity
              .value,
      ];
      expect(
        shown.where((o) => o > 0),
        hasLength(lessThan(2)),
        reason: '$shown',
      );
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vendor-details-confirm')), findsNothing);
    expect(find.text('Mark All Collected\u00A0(2)'), findsOneWidget);
    final full = tester.getRect(
      find.byKey(const ValueKey('vendor-details-cancel')),
    );
    expect(full.width, moreOrLessEquals(collect.width, epsilon: 0.5));
    expect(full.top, moreOrLessEquals(half.top, epsilon: 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cancel or arrival change while open shows at once', (
    tester,
  ) async {
    final arrive = DateTime.now().add(const Duration(minutes: 90));
    final server = _Server(groupJson([vendorOrderJson()]));
    final pushes = StreamController<PushMessage>.broadcast();
    addTearDown(pushes.close);
    final api = ApiClient(
      client: MockClient((_) async => jsonResponse({'count': 0})),
    );
    final controller = NotificationsController(
      platform: _PushStream(pushes),
      repository: NotificationRepository(api),
      orders: OrderRepository(api),
    );
    addTearDown(controller.dispose);
    await controller.signedIn('vendor');
    await _open(tester, server, controller: controller);
    expect(find.text('No arrival time given'), findsOneWidget);

    server.group = groupJson([
      vendorOrderJson(
        extra: {'arriveAround': arrive.toUtc().toIso8601String()},
      ),
    ]);
    pushes.add(const PushMessage(data: {'type': 'stall_orders_changed'}));
    await tester.pumpAndSettle();
    expect(find.textContaining('Arriving around'), findsOneWidget);

    server.group = groupJson([
      vendorOrderJson(
        status: 'cancelled',
        extra: {'cancelledBy': 'customer', 'cancelReason': 'changed_mind'},
      ),
    ]);
    pushes.add(const PushMessage(data: {'type': 'order_cancelled'}));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsWidgets);
    expect(find.text('Arrival Time'), findsNothing);
    expect(find.byKey(const ValueKey('vendor-details-cancel')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the last item scrolls clear of the button bar', (tester) async {
    await _open(
      tester,
      _Server(
        groupJson([
          for (var i = 1; i <= 40; i++)
            vendorOrderJson(id: 'o$i', item: 'Item $i'),
        ], key: 'checkout-1'),
      ),
      width: 400,
    );
    final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
    // A lazy list learns its full length as it builds, so jump until the
    // end stops moving.
    for (var i = 0; i < 10; i++) {
      list.position.jumpTo(list.position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    final last = tester.getRect(find.byKey(const ValueKey('vendor-item-o40')));
    final bar = tester.getRect(
      find.byKey(const ValueKey('vendor-details-confirm')),
    );
    expect(last.bottom, lessThanOrEqualTo(bar.top));
  });

  testWidgets('a cancelled order shows no arrival time', (tester) async {
    final arrive = DateTime.now()
        .add(const Duration(minutes: 90))
        .toUtc()
        .toIso8601String();
    await _open(
      tester,
      _Server(
        groupJson([
          vendorOrderJson(
            status: 'cancelled',
            extra: {
              'arriveAround': arrive,
              'cancelledBy': 'customer',
              'cancelReason': 'changed_mind',
            },
          ),
        ]),
      ),
    );
    expect(find.text('Arrival Time'), findsNothing);
    expect(find.textContaining('Arriving around'), findsNothing);
  });

  testWidgets("a checkout's arrival time ignores its cancelled items", (
    tester,
  ) async {
    final soon = DateTime.now().add(const Duration(minutes: 30));
    final later = DateTime.now().add(const Duration(minutes: 90));
    await _open(
      tester,
      _Server(
        groupJson([
          vendorOrderJson(
            id: 'o1',
            status: 'cancelled',
            extra: {
              'arriveAround': soon.toUtc().toIso8601String(),
              'cancelledBy': 'customer',
              'cancelReason': 'changed_mind',
            },
          ),
          vendorOrderJson(
            id: 'o2',
            item: 'Teh Tarik',
            extra: {'arriveAround': later.toUtc().toIso8601String()},
          ),
        ], key: 'checkout-1'),
      ),
    );
    final context = tester.element(find.text('Arrival Time'));
    expect(find.text(arrivalLabel(context, later)), findsOneWidget);
    expect(find.text(arrivalLabel(context, soon)), findsNothing);
  });

  testWidgets('the heading counts cancelled items: "3 Items · 1 cancelled"', (
    tester,
  ) async {
    await _open(
      tester,
      _Server(
        groupJson([
          vendorOrderJson(id: 'o1', item: 'Mee Goreng'),
          vendorOrderJson(id: 'o2', item: 'Roti Jala'),
          vendorOrderJson(
            id: 'o3',
            item: 'Teh Tarik',
            status: 'cancelled',
            extra: {'cancelledBy': 'vendor', 'cancelReason': 'sold_out'},
          ),
        ], key: 'checkout-1'),
      ),
    );
    expect(find.text('3 Items · 1 cancelled'), findsOneWidget);
  });

  testWidgets('one item can be cancelled as sold out with the others for it', (
    tester,
  ) async {
    final server = _Server(_checkout());
    await _open(tester, server);

    await tester.tap(find.byKey(const ValueKey('vendor-item-cancel-o2')));
    await tester.pumpAndSettle();
    expect(find.text('1 x Roti Jala'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sold Out').last);
    await tester.pumpAndSettle();
    expect(find.text('Cancel the 1 other order for this item'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-same-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-confirm')));
    await tester.pumpAndSettle();

    final cancel = server.posts.last;
    expect(cancel.url.path, '/api/orders/vendor/o2/cancel');
    expect(jsonDecode(cancel.body), {
      'reason': 'sold_out',
      'wholeGroup': false,
      'alsoSameItem': true,
    });
    // A Sold Out batch of one item names it.
    expect(find.text('2 orders of Nasi Lemak cancelled.'), findsOneWidget);
  });

  testWidgets('Cancel All cancels the whole checkout', (tester) async {
    final server = _Server(_checkout());
    await _open(tester, server);

    await tester.tap(find.text('Cancel All (3)'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel These Orders?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stall Closing Early').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vendor-cancel-same-item')), findsNothing);
    await tester.tap(find.text('Cancel 3 Orders'));
    await tester.pumpAndSettle();

    expect(jsonDecode(server.posts.last.body), {
      'reason': 'closing_early',
      'wholeGroup': true,
      'alsoSameItem': false,
    });
  });

  testWidgets('closed orders show why and offer nothing', (tester) async {
    final server = _Server(
      groupJson([
        vendorOrderJson(
          status: 'cancelled',
          extra: {'cancelledBy': 'vendor', 'cancelReason': 'sold_out'},
        ),
      ]),
    );
    await _open(tester, server);
    expect(find.text('Cancelled by you: Sold out'), findsOneWidget);
    expect(find.text('Confirm Order'), findsNothing);
    expect(find.text('Cancel Order'), findsNothing);
  });

  testWidgets('an order the stall cannot see shows the shared error', (
    tester,
  ) async {
    await _open(tester, _Server(null));
    expect(find.text("We couldn't find this order."), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
  });

  for (final width in const [320.0, 360.0, 411.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('the details fit at $width px, text x$scale', (tester) async {
        const long =
            'Nasi Lemak Ayam Goreng Berempah Special With Extra Sambal';
        final server = _Server(
          groupJson([
            for (final id in ['o1', 'o2'])
              vendorOrderJson(
                id: id,
                item: long,
                quantity: 120,
                total: 98765.43,
                extra: {
                  'ref': '#A1B2C3',
                  'arriveAround': DateTime.now()
                      .add(const Duration(hours: 1))
                      .toUtc()
                      .toIso8601String(),
                },
              ),
          ], name: 'Muhammadiyahsyafiqah'),
        );
        await _open(tester, server, width: width, scale: scale);
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('stall alerts open the order; customer order updates open theirs', () {
    NotificationLink link(String type, {String? orderId = 'o1'}) =>
        NotificationLink.fromData({'type': type, 'orderId': ?orderId});

    expect(
      notificationLocation(link('new_order'), 'vendor'),
      AppRoutes.vendorOrderFor('o1'),
    );
    expect(
      notificationLocation(link('order_cancelled'), 'vendor'),
      '/vendor/orders/o1',
    );
    expect(
      notificationLocation(link('new_order', orderId: null), 'vendor'),
      isNull,
    );
    expect(
      NotificationType.from('vendor_cancelled'),
      NotificationType.orderCancelled,
    );
    expect(
      notificationLocation(link('vendor_cancelled'), 'customer'),
      AppRoutes.orderDetailsFor('o1'),
    );
    expect(
      notificationLocation(link('order_confirmed'), 'customer'),
      '/customer/orders/o1',
    );
    expect(notificationLocation(link('order_confirmed'), 'vendor'), isNull);
    expect(
      notificationLocation(link('unknown', orderId: null), 'customer'),
      isNull,
    );
  });

  test('the Orders tab address can carry a listing filter', () {
    expect(
      AppRoutes.vendorOrdersFor('l1', name: 'Nasi & Teh'),
      '/vendor/orders?listing=l1&name=Nasi+%26+Teh',
    );
    expect(AppRoutes.vendorOrdersFor('l1'), '/vendor/orders?listing=l1');
    expect(
      Uri.parse(AppRoutes.vendorOrdersFor('l1', name: 'Nasi & Teh'))
          .queryParameters['name'],
      'Nasi & Teh',
    );
  });
}
