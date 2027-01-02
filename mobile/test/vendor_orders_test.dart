import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/presentation/widgets/food_thumbnail.dart';
import 'package:savespoon/features/notifications/data/notification_repository.dart';
import 'package:savespoon/features/notifications/data/push_platform.dart';
import 'package:savespoon/features/notifications/presentation/providers/notifications_controller.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/vendor_orders/data/vendor_order_repository.dart';
import 'package:savespoon/features/vendor_orders/domain/order_group.dart';
import 'package:savespoon/features/vendor_orders/domain/vendor_order.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_orders_page.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/today_summary.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_cancel_dialog.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/vendor_order_card.dart';

import 'helpers.dart';
import 'vendor_order_repository_test.dart' show groupJson, vendorOrderJson;

class _PushStream extends NoPush {
  _PushStream(this.controller);

  final StreamController<PushMessage> controller;

  @override
  Stream<PushMessage> get received => controller.stream;
}

class _ShowRecorder extends _PushStream {
  _ShowRecorder(super.controller, this.shown);

  final List<PushMessage> shown;

  @override
  Future<void> show(PushMessage message) async => shown.add(message);
}

class _Server {
  _Server({List<Map<String, dynamic>>? groups, this.fail = false})
    : groups = groups ?? [];

  List<Map<String, dynamic>> groups;
  Map<String, dynamic> summary = const {
    'toCollect': 2,
    'value': 12.5,
    'pending': 1,
    'toPrepare': [
      {'itemName': 'Nasi Lemak', 'quantity': 3},
      {'itemName': 'Teh Tarik', 'quantity': 1},
    ],
  };
  Map<String, dynamic>? detail;
  // One order's details wait for this while it is set.
  Completer<void>? holdDetail;
  // What a cancel returns; one cancelled order unless a test says otherwise.
  List<Map<String, dynamic>>? cancelled;
  bool fail;
  // Confirm All can't reach the server, as when the phone is offline.
  bool offline = false;
  final List<http.Request> requests = [];

  http.Response respond(http.Request request) {
    requests.add(request);
    final path = request.url.path;
    if (offline && path.endsWith('/confirm-all')) {
      throw http.ClientException('offline');
    }
    if (fail && path == '/api/orders/vendor') {
      return jsonResponse({'error': 'Server is busy.'}, 500);
    }
    if (path == '/api/orders/vendor/summary') return jsonResponse(summary);
    if (path == '/api/listings/mine') {
      return jsonResponse({
        'listings': [
          {'_id': 'l2', 'title': 'Kuih Box'},
          {'_id': 'l1', 'title': 'Nasi Lemak'},
        ],
      });
    }
    if (path == '/api/orders/vendor') {
      return jsonResponse({'groups': groups, 'hasMore': false});
    }
    if (request.method == 'GET') {
      return jsonResponse({'group': detail ?? groups.first, 'orderId': 'x'});
    }
    if (path.endsWith('/cancel-all')) {
      return jsonResponse({
        'cancelled': [
          vendorOrderJson(id: 'a', status: 'cancelled'),
          vendorOrderJson(id: 'b', status: 'cancelled'),
        ],
      });
    }
    if (path.endsWith('/confirm-all')) {
      return jsonResponse({
        'confirmed': [vendorOrderJson(id: 'a', status: 'confirmed')],
      });
    }
    if (path.endsWith('/confirm')) {
      return jsonResponse({
        'confirmed': [vendorOrderJson(status: 'confirmed')],
      });
    }
    return jsonResponse({
      'cancelled': cancelled ?? [vendorOrderJson(status: 'cancelled')],
    });
  }

  List<String> get posts => [
    for (final request in requests)
      if (request.method == 'POST') request.url.path,
  ];

  List<Map<String, String>> get listQueries => [
    for (final request in requests)
      if (request.url.path == '/api/orders/vendor') request.url.queryParameters,
  ];
}

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  String? listingId,
  String? listingName,
  VoidCallback? onClear,
  List<String>? opened,
  NotificationsController? controller,
  void Function(String id, String name)? onPick,
}) async {
  tester.view.physicalSize = const Size(800, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/orders/vendor/o1') {
        await server.holdDetail?.future;
      }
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
        home: Scaffold(
          body: VendorOrdersPage(
            listingId: listingId,
            listingName: listingName,
            onClearFilter: onClear == null ? null : (_) => onClear(),
            onOpenOrder: (context, id) async => opened?.add(id),
            onPickItem: onPick == null
                ? null
                : (_, id, name) => onPick(id, name),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// Like the router: a new, differently keyed Orders page for each item.
class _SwappingOrdersTab extends StatefulWidget {
  const _SwappingOrdersTab();

  @override
  State<_SwappingOrdersTab> createState() => _SwappingOrdersTabState();
}

class _SwappingOrdersTabState extends State<_SwappingOrdersTab> {
  (String, String)? _item;

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return VendorOrdersPage(
      key: ValueKey('vendor-orders-${item?.$1}'),
      listingId: item?.$1,
      listingName: item?.$2,
      onClearFilter: (_) => setState(() => _item = null),
      onPickItem: (_, id, name) => setState(() => _item = (id, name)),
    );
  }
}

// A card title by its full text, however it is shortened to fit.
Finder _title(String text) => find.byWidgetPredicate(
  (widget) =>
      widget is OrderGroupTitle && orderGroupTitle(widget.group) == text,
);

Map<String, dynamic> _single({
  String id = 'o1',
  String status = 'pending',
  String name = 'Aisyah',
  Map<String, dynamic> extra = const {},
}) => groupJson([
  vendorOrderJson(id: id, status: status, extra: extra),
], name: name);

void main() {
  testWidgets('shows the title, today, the tabs and an order card', (
    tester,
  ) async {
    final arrive = DateTime.now().add(const Duration(hours: 1));
    final server = _Server(
      groups: [
        _single(extra: {'arriveAround': arrive.toUtc().toIso8601String()}),
      ],
    );
    await _open(tester, server);

    expect(find.text('All Orders'), findsOneWidget);
    expect(
      find.text('Orders still to collect, soonest pickup first.'),
      findsOneWidget,
    );
    Finder figure(String key, String text) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.text(text),
    );
    expect(figure('today-orders', '2'), findsOneWidget);
    expect(figure('today-value', 'RM 12.50'), findsOneWidget);
    expect(figure('today-pending', '1'), findsOneWidget);
    expect(find.text('Confirm All (1)'), findsOneWidget);
    for (final tab in ['All', 'Upcoming', 'History']) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(server.listQueries.first['tab'], 'upcoming');

    final card = find.byKey(const ValueKey('vendor-order-o1'));
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.text(text));
    expect(inCard('Nasi Lemak'), findsOneWidget);
    // The order number leads the line, in bold.
    expect(
      find.descendant(
        of: card,
        matching: find.text('#O1 · Aisyah', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget(find.byKey(const ValueKey('vendor-order-confirm'))),
      isA<FilledButton>(),
    );
    expect(inCard('Quantity: 2'), findsOneWidget);
    expect(inCard('Pending'), findsOneWidget);
    expect(inCard('RM\u00A09.00'), findsOneWidget);
    expect(inCard('Confirm'), findsOneWidget);
    expect(inCard('Cancel'), findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('Arriving around'),
      ),
      findsOneWidget,
    );

    // Small actions on the right, not full-width.
    final cardBox = tester.getRect(card);
    for (final key in ['vendor-order-confirm', 'vendor-order-cancel']) {
      final button = tester.getRect(find.byKey(ValueKey(key)));
      // Drawn small, with a 48 dp tap area around it.
      expect(button.height, 48, reason: key);
      expect(button.width, lessThan(cardBox.width / 2), reason: key);
    }
    expect(
      tester.getRect(find.byKey(const ValueKey('vendor-order-confirm'))).right,
      greaterThan(cardBox.right - 24),
      reason: 'Confirm sits at the right edge',
    );
    // The View row comes before the summary, which lists items only.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('vendor-order-tabs'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('today-summary'))).dy,
      ),
    );
    // What to prepare on one line.
    expect(find.text('3 x Nasi Lemak · 1 x Teh Tarik'), findsOneWidget);
    // A matched pair of buttons: red outlined Cancel, light green Confirm.
    expect(
      tester.widget(find.byKey(const ValueKey('vendor-order-cancel'))),
      isA<OutlinedButton>(),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('vendor-order-cancel'))).height,
      tester.getRect(find.byKey(const ValueKey('vendor-order-confirm'))).height,
    );
  });

  testWidgets('the subtitle names the tab and how it is sorted', (
    tester,
  ) async {
    await _open(tester, _Server(groups: [_single()]));
    expect(
      find.text('Orders still to collect, soonest pickup first.'),
      findsOneWidget,
    );

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Every order, newest first.'), findsOneWidget);
    expect(
      find.text('Orders still to collect, soonest pickup first.'),
      findsNothing,
    );

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(
      find.text('Collected, cancelled and ended orders, newest first.'),
      findsOneWidget,
    );
  });

  testWidgets('a Later bucket shows 3 cards, then the rest behind a row', (
    tester,
  ) async {
    final later = DateTime.now().add(const Duration(days: 20));
    final server = _Server(
      groups: [
        for (var i = 1; i <= 5; i++)
          groupJson([vendorOrderJson(id: 'l$i', pickupEnd: later)]),
      ],
    );
    await _open(tester, server);

    expect(find.text('Later'), findsOneWidget);
    for (final id in ['l1', 'l2', 'l3']) {
      expect(find.byKey(ValueKey('vendor-order-$id')), findsOneWidget);
    }
    for (final id in ['l4', 'l5']) {
      expect(find.byKey(ValueKey('vendor-order-$id')), findsNothing);
    }
    final more = find.byKey(const ValueKey('vendor-bucket-l1'));
    expect(
      find.descendant(of: more, matching: find.text('2 more orders')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(more).dy,
      greaterThan(
        tester.getTopLeft(find.byKey(const ValueKey('vendor-order-l3'))).dy,
      ),
    );

    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(more, findsNothing);
    for (final id in ['l4', 'l5']) {
      expect(find.byKey(ValueKey('vendor-order-$id')), findsOneWidget);
    }
  });

  testWidgets('a long item name stops at 3 lines with an ellipsis', (
    tester,
  ) async {
    await _open(
      tester,
      _Server(
        groups: [
          groupJson([
            vendorOrderJson(item: List.filled(30, 'Delicious').join(' ')),
          ]),
        ],
      ),
    );
    final title = find.byKey(const ValueKey('vendor-order-title'));
    final text = tester.widget<Text>(title);
    expect(text.maxLines, 3);
    expect(text.overflow, TextOverflow.ellipsis);
    final style = Theme.of(tester.element(title)).textTheme.titleMedium!;
    expect(
      tester.getSize(title).height,
      lessThanOrEqualTo(style.fontSize! * (style.height ?? 1.5) * 3 + 1),
    );
  });

  testWidgets('a long bundle title keeps "& N more" after the ellipsis', (
    tester,
  ) async {
    final long = List.filled(30, 'Delicious').join(' ');
    await _open(
      tester,
      _Server(
        groups: [
          groupJson([
            vendorOrderJson(id: 'a', item: long),
            vendorOrderJson(id: 'b', item: 'Teh Tarik'),
            vendorOrderJson(id: 'c', item: 'Kuih'),
          ]),
        ],
      ),
    );
    final title = find.byKey(const ValueKey('vendor-order-title'));
    final text = tester.renderObject<RenderGroupTitle>(title).text;
    expect(text, endsWith('… & 2 more'));
    expect(text.length, lessThan(long.length));
    final style = Theme.of(tester.element(title)).textTheme.titleMedium!;
    expect(
      tester.getSize(title).height,
      lessThanOrEqualTo(style.fontSize! * (style.height ?? 1.5) * 3 + 1),
    );
  });

  group('New tag', () {
    setUp(openedVendorOrders.clear);
    tearDown(openedVendorOrders.clear);

    Map<String, dynamic> placedAgo(Duration ago, {String status = 'pending'}) =>
        _single(
          status: status,
          extra: {
            'createdAt': DateTime.now().subtract(ago).toUtc().toIso8601String(),
          },
        );
    final tag = find.byKey(const ValueKey('vendor-order-new'));

    testWidgets('a new order shows New until 10 minutes after it was placed', (
      tester,
    ) async {
      await _open(
        tester,
        _Server(groups: [placedAgo(const Duration(minutes: 9, seconds: 54))]),
      );
      expect(tag, findsOneWidget);
      // On the photo's corner, so it takes no room from the text.
      final photo = tester.getRect(find.byType(FoodThumbnail));
      expect(photo.contains(tester.getRect(tag).topLeft), isTrue);
      expect(photo.contains(tester.getRect(tag).bottomRight), isTrue);
      // The tag's time is checked against the real clock.
      await tester.runAsync(() => Future.delayed(const Duration(seconds: 7)));
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(tag, findsNothing);
    });

    testWidgets('an older, cancelled or opened order has no New tag', (
      tester,
    ) async {
      await _open(
        tester,
        _Server(groups: [placedAgo(const Duration(minutes: 11))]),
      );
      expect(tag, findsNothing);

      await _open(
        tester,
        _Server(
          groups: [placedAgo(const Duration(minutes: 1), status: 'cancelled')],
        ),
      );
      expect(tag, findsNothing);
    });

    testWidgets('opening the order takes its New tag away', (tester) async {
      final server = _Server(groups: [placedAgo(const Duration(minutes: 1))]);
      await _open(tester, server, opened: []);
      expect(tag, findsOneWidget);
      openedVendorOrders.add('o1');
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(tag, findsNothing);
    });
  });

  testWidgets(
    "a checkout's long item lines stop at one line with an ellipsis",
    (tester) async {
      await _open(
        tester,
        _Server(
          groups: [
            groupJson([
              vendorOrderJson(
                id: 'a',
                item: List.filled(20, 'Delicious').join(' '),
              ),
              vendorOrderJson(id: 'b', item: 'Teh Tarik'),
            ]),
          ],
        ),
      );
      final line = find.byKey(const ValueKey('vendor-order-item-a'));
      final text = tester.widget<Text>(
        find.descendant(of: line, matching: find.byType(Text)),
      );
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      final short = find.byKey(const ValueKey('vendor-order-item-b'));
      expect(
        tester.getSize(line).height,
        moreOrLessEquals(tester.getSize(short).height),
      );
    },
  );

  testWidgets('a Later bucket of 3 or fewer shows every card', (tester) async {
    final later = DateTime.now().add(const Duration(days: 20));
    await _open(
      tester,
      _Server(
        groups: [
          for (var i = 1; i <= 3; i++)
            groupJson([vendorOrderJson(id: 'l$i', pickupEnd: later)]),
        ],
      ),
    );
    expect(find.byKey(const ValueKey('vendor-bucket-l1')), findsNothing);
    expect(find.byKey(const ValueKey('vendor-order-l3')), findsOneWidget);
  });

  testWidgets('a checkout shows as one card with its items and Confirm All', (
    tester,
  ) async {
    final server = _Server(
      groups: [
        groupJson([
          vendorOrderJson(
            id: 'a1',
            item: 'Mee Goreng',
            quantity: 1,
            total: 3.5,
          ),
          vendorOrderJson(id: 'a2', item: 'Roti Jala', quantity: 1, total: 2),
        ], key: 'checkout-1'),
      ],
    );
    final opened = <String>[];
    await _open(tester, server, opened: opened);

    final card = find.byKey(const ValueKey('vendor-order-checkout-1'));
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.text(text));
    // Named by its first item, with one order number.
    expect(
      find.descendant(of: card, matching: _title('Mee Goreng & 1 more')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: card,
        matching: find.text('#A1 · Aisyah', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(inCard('1 x Mee Goreng'), findsOneWidget);
    expect(inCard('1 x Roti Jala'), findsOneWidget);
    expect(inCard('RM\u00A05.50'), findsOneWidget);
    expect(inCard('Confirm All (2)'), findsOneWidget);
    expect(inCard('Cancel All'), findsOneWidget);

    await tester.tap(inCard('Confirm All (2)'));
    await tester.pumpAndSettle();
    final confirm = server.requests.firstWhere(
      (r) => r.url.path.endsWith('/confirm'),
    );
    expect(confirm.url.path, '/api/orders/vendor/a1/confirm');
    expect(jsonDecode(confirm.body), {'wholeGroup': true});

    await tester.tap(
      find.descendant(of: card, matching: _title('Mee Goreng & 1 more')),
    );
    await tester.pumpAndSettle();
    expect(opened, ['a1']);
  });

  testWidgets('Cancel All on a checkout card cancels its open orders', (
    tester,
  ) async {
    final checkout = groupJson([
      vendorOrderJson(id: 'a1', item: 'Mee Goreng', quantity: 1, total: 3.5),
      vendorOrderJson(id: 'a2', item: 'Roti Jala', quantity: 1, total: 2),
    ], key: 'checkout-1');
    final server = _Server(groups: [checkout]);
    server.detail = checkout;
    await _open(tester, server);

    await tester.tap(find.text('Cancel All'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel These Orders?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stall Closing Early').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-confirm')));
    await tester.pumpAndSettle();

    final cancel = server.requests.lastWhere(
      (r) => r.url.path.endsWith('/cancel'),
    );
    expect(cancel.url.path, '/api/orders/vendor/a1/cancel');
    expect(jsonDecode(cancel.body)['wholeGroup'], isTrue);
  });

  test('a bundle title leads with an item still to collect', () {
    OrderGroup bundle(List<String> statuses) => OrderGroup.fromJson(
      groupJson([
        for (final (index, status) in statuses.indexed)
          vendorOrderJson(
            id: 'c$index',
            item: ['Mee Rebus', 'Teh Tarik', 'Kuih Box'][index],
            status: status,
          ),
      ], key: 'checkout'),
    );
    expect(
      orderGroupTitle(bundle(['pending', 'pending', 'pending'])),
      'Mee Rebus & 2 more',
    );
    // One cancelled: the count stays the checkout's 3 items (the card still
    // lists the cancelled one), but it no longer leads the title.
    expect(
      orderGroupTitle(bundle(['cancelled', 'pending', 'confirmed'])),
      'Teh Tarik & 2 more',
    );
    expect(
      orderGroupTitle(bundle(['cancelled', 'cancelled', 'cancelled'])),
      'Mee Rebus & 2 more',
    );
  });

  test('a batch of the same item names it in the cancel message', () {
    VendorOrder order(String id, String item) =>
        VendorOrder.fromJson(vendorOrderJson(id: id, item: item));
    expect(cancelledMessage([order('a', 'Nasi Lemak')]), 'Order cancelled.');
    expect(
      cancelledMessage([order('a', 'Nasi Lemak'), order('b', 'Nasi Lemak')]),
      '2 orders of Nasi Lemak cancelled.',
    );
    expect(
      cancelledMessage([order('a', 'Nasi Lemak'), order('b', 'Teh Tarik')]),
      '2 orders cancelled.',
    );
  });

  testWidgets('Sold Out for every order of an item says which item', (
    tester,
  ) async {
    final server = _Server(groups: [_single()]);
    server.detail = groupJson([
      vendorOrderJson(extra: {'otherOpenForItem': 1}),
    ]);
    server.cancelled = [
      vendorOrderJson(id: 'o1', status: 'cancelled'),
      vendorOrderJson(id: 'o9', status: 'cancelled'),
    ];
    await _open(tester, server);

    await tester.tap(find.byKey(const ValueKey('vendor-order-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sold Out').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-same-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('2 orders of Nasi Lemak cancelled.'), findsOneWidget);
  });

  testWidgets('a refresh that says the same thing does not animate', (
    tester,
  ) async {
    var summary = const TodaySummary(toCollect: 1, value: 4.5, pending: 1);
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return TodaySummaryCard(
                summary: summary,
                onConfirmAll: () {},
                onCancelAll: () {},
              );
            },
          ),
        ),
      ),
    );
    update(
      () => summary = const TodaySummary(toCollect: 1, value: 4.5, pending: 1),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.text('RM 4.50'),
      findsOneWidget,
      reason: 'no second copy rolling in',
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
    'Keep Orders and Cancel 3 Orders: each its own full-width row, centred',
    (tester) async {
      final checkout = groupJson([
        vendorOrderJson(id: 'a1', item: 'Mee Goreng', quantity: 1, total: 3.5),
        vendorOrderJson(id: 'a2', item: 'Roti Jala', quantity: 1, total: 2),
        vendorOrderJson(id: 'a3', item: 'Teh Tarik', quantity: 1, total: 1.5),
      ], key: 'checkout-1');
      final server = _Server(groups: [checkout]);
      server.detail = checkout;
      await _open(tester, server);
      tester.view.physicalSize = const Size(320, 1800);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel All'));
      await tester.pumpAndSettle();
      final keep = tester.getRect(
        find.byKey(const ValueKey('vendor-cancel-keep')),
      );
      final cancel = tester.getRect(
        find.byKey(const ValueKey('vendor-cancel-confirm')),
      );
      expect(find.text('Keep Orders'), findsOneWidget);
      expect(find.text('Cancel 3 Orders'), findsOneWidget);
      // Cancel on top, Keep under it, each filling the dialog's width with
      // its label centred.
      expect(keep.top, greaterThanOrEqualTo(cancel.bottom - 0.5));
      expect((keep.left - cancel.left).abs(), lessThan(1));
      expect((keep.width - cancel.width).abs(), lessThan(1));
      final dialog = tester.getRect(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(keep.width, greaterThan(dialog.width * 0.7));
      for (final label in ['Keep Orders', 'Cancel 3 Orders']) {
        final text = tester.getRect(find.text(label));
        final button = label == 'Keep Orders' ? keep : cancel;
        expect((text.center.dx - button.center.dx).abs(), lessThan(1));
      }
      final cancelButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey('vendor-cancel-confirm')),
      );
      expect(
        cancelButton.style?.backgroundColor?.resolve({}),
        Theme.of(tester.element(find.byType(AlertDialog))).colorScheme.error,
      );
      expect(keep.height, greaterThanOrEqualTo(48));
      expect(cancel.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a bundle card names 2 items, then … N more', (tester) async {
    final server = _Server(
      groups: [
        groupJson([
          for (final (id, item) in [
            ('b1', 'Mee Goreng'),
            ('b2', 'Roti Jala'),
            ('b3', 'Teh Tarik'),
            ('b4', 'Kuih Box'),
          ])
            vendorOrderJson(id: id, item: item, quantity: 1, total: 2),
        ], key: 'checkout-4'),
      ],
    );
    await _open(tester, server);

    final card = find.byKey(const ValueKey('vendor-order-checkout-4'));
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.text(text));
    expect(
      find.descendant(of: card, matching: _title('Mee Goreng & 3 more')),
      findsOneWidget,
    );
    expect(inCard('1 x Mee Goreng'), findsOneWidget);
    expect(inCard('1 x Roti Jala'), findsOneWidget);
    expect(inCard('1 x Teh Tarik'), findsNothing);
    expect(inCard('… 2 more'), findsOneWidget);
  });

  // Picking an item must not show a red error screen ("Looking up a
  // deactivated widget's ancestor is unsafe"). Picking swaps in a new Orders
  // page (as the router does) while the list is closing.
  testWidgets('picking an item while the page is replaced shows no error', (
    tester,
  ) async {
    final server = _Server(groups: [_single()]);
    tester.view.physicalSize = const Size(800, 1800);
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
          home: const Scaffold(body: _SwappingOrdersTab()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('vendor-order-items')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kuih Box'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Show Orders For'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('vendor-order-filter')),
        matching: find.text('Kuih Box'),
      ),
      findsOneWidget,
    );
    expect(server.listQueries.last['listing'], 'l2');
  });

  testWidgets('All Items lists the stall items; picking one filters', (
    tester,
  ) async {
    final server = _Server(groups: [_single()]);
    final picked = <(String, String)>[];
    await _open(tester, server, onPick: (id, name) => picked.add((id, name)));

    await tester.tap(find.byKey(const ValueKey('vendor-order-items')));
    await tester.pumpAndSettle();
    expect(find.text('Show Orders For'), findsOneWidget);
    expect(find.text('Kuih Box'), findsOneWidget);
    // An "All Items" row first, ticked while every item is shown.
    final all = find.byKey(const ValueKey('vendor-order-item-option-all'));
    expect(all, findsOneWidget);
    expect(
      find.descendant(of: all, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    await tester.tap(find.text('Nasi Lemak').last);
    await tester.pumpAndSettle();
    expect(picked, [('l1', 'Nasi Lemak')]);
  });

  testWidgets('Confirm All offline says so and offers Try Again', (
    tester,
  ) async {
    final server = _Server(groups: [_single()])..offline = true;
    await _open(tester, server);
    await tester.tap(find.text('Confirm All (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining("You're offline"), findsOneWidget);
    final retry = find.byTooltip('Try Again');
    expect(retry, findsOneWidget);

    server.offline = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('1 order confirmed.'), findsOneWidget);
  });

  testWidgets('confirming one order tells the stall and reloads', (
    tester,
  ) async {
    final server = _Server(groups: [_single()]);
    await _open(tester, server);
    final loads = server.listQueries.length;

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(server.posts, ['/api/orders/vendor/o1/confirm']);
    expect(find.text('Order confirmed.'), findsOneWidget);
    expect(server.listQueries.length, loads + 1);
  });

  testWidgets(
    'cancelling needs a reason, and Sold Out offers the other orders',
    (tester) async {
      final server = _Server(groups: [_single()]);
      server.detail = groupJson([
        vendorOrderJson(extra: {'otherOpenForItem': 2}),
      ]);
      await _open(tester, server);

      await tester.tap(find.byKey(const ValueKey('vendor-order-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Cancel This Order?'), findsOneWidget);
      expect(find.textContaining('Aisyah is told the reason.'), findsOneWidget);
      final confirmButton = find.byKey(const ValueKey('vendor-cancel-confirm'));
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);
      expect(
        find.byKey(const ValueKey('vendor-cancel-same-item')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('vendor-cancel-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sold Out').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Cancel all 2 other orders for this item'),
        findsOneWidget,
      );
      expect(
        find.text(
          'The item will be marked as sold out, so no one else can order it.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('vendor-cancel-same-item')));
      await tester.pumpAndSettle();
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      final cancel = server.requests.lastWhere(
        (r) => r.url.path.endsWith('/cancel'),
      );
      expect(cancel.url.path, '/api/orders/vendor/o1/cancel');
      expect(jsonDecode(cancel.body), {
        'reason': 'sold_out',
        'wholeGroup': false,
        'alsoSameItem': true,
      });
      expect(find.text('Order cancelled.'), findsOneWidget);
    },
  );

  testWidgets('Cancel is busy while the order is checked, and asks once', (
    tester,
  ) async {
    final hold = Completer<void>();
    final server = _Server(groups: [_single()])..holdDetail = hold;
    await _open(tester, server);
    final cancel = find.byKey(const ValueKey('vendor-order-cancel'));
    await tester.tap(cancel);
    await tester.pump();
    expect(tester.widget<OutlinedButton>(cancel).onPressed, isNull);
    await tester.tap(cancel, warnIfMissed: false);
    await tester.pump();

    hold.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(cancel).onPressed, isNotNull);
    await tester.tap(find.text('Keep Order').last);
    await tester.pumpAndSettle();
    expect(find.text('Cancel This Order?'), findsNothing);
  });

  testWidgets('Keep Order sends nothing', (tester) async {
    final server = _Server(groups: [_single()]);
    await _open(tester, server);
    await tester.tap(find.byKey(const ValueKey('vendor-order-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep Order'));
    await tester.pumpAndSettle();
    expect(server.posts, isEmpty);
  });

  testWidgets(
    'Confirm All confirms everything waiting, then its line closes up',
    (tester) async {
      final server = _Server(groups: [_single()]);
      await _open(tester, server);

      server.summary = const {'toCollect': 0, 'value': 0, 'pending': 0};
      await tester.tap(find.text('Confirm All (1)'));
      await tester.pumpAndSettle();
      expect(server.posts, ['/api/orders/vendor/confirm-all']);
      expect(find.text('1 order confirmed.'), findsOneWidget);
      expect(find.text('Nothing yet'), findsOneWidget);
      // With nothing left to cancel or confirm, the buttons go.
      expect(find.byKey(const ValueKey('confirm-all-pending')), findsNothing);
      expect(find.byKey(const ValueKey('cancel-all-today')), findsNothing);
    },
  );

  testWidgets('cancelled orders show who cancelled and why; tabs reload', (
    tester,
  ) async {
    final server = _Server(
      groups: [
        _single(
          status: 'cancelled',
          extra: {'cancelledBy': 'customer', 'cancelReason': 'changed_mind'},
        ),
      ],
    );
    await _open(tester, server);
    // The reason takes the pickup line's place once cancelled.
    expect(
      find.text('Cancelled by customer: Changed their mind'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.schedule), findsNothing);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Confirm'), findsNothing);
    expect(find.byKey(const ValueKey('vendor-order-cancel')), findsNothing);

    server.groups = [];
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(server.listQueries.last['tab'], 'history');
    expect(find.text('No past orders'), findsOneWidget);
  });

  testWidgets('a checkout shows each cancelled item with its reason', (
    tester,
  ) async {
    final server = _Server(
      groups: [
        groupJson([
          vendorOrderJson(
            id: 'a1',
            item: 'Mee Goreng',
            quantity: 1,
            total: 3.5,
          ),
          vendorOrderJson(
            id: 'a2',
            item: 'Roti Jala',
            quantity: 1,
            total: 2,
            status: 'cancelled',
            extra: {'cancelledBy': 'vendor', 'cancelReason': 'sold_out'},
          ),
        ], key: 'checkout-2'),
        groupJson([
          vendorOrderJson(
            id: 'b1',
            item: 'Kuih Box',
            status: 'cancelled',
            extra: {'cancelledBy': 'customer', 'cancelReason': 'other'},
          ),
          vendorOrderJson(
            id: 'b2',
            item: 'Teh Tarik',
            status: 'cancelled',
            extra: {'cancelledBy': 'customer', 'cancelReason': 'other'},
          ),
        ], key: 'checkout-3'),
      ],
    );
    await _open(tester, server);

    final open = find.byKey(const ValueKey('vendor-order-checkout-2'));
    expect(
      find.descendant(
        of: open,
        matching: find.text('1 x Roti Jala · Cancelled by you: Sold out'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: open, matching: find.byIcon(Icons.schedule)),
      findsOneWidget,
      reason: 'one item is still to collect',
    );

    // Every item cancelled for one reason: that reason replaces pickup.
    final closed = find.byKey(const ValueKey('vendor-order-checkout-3'));
    expect(
      find.descendant(of: closed, matching: find.byIcon(Icons.schedule)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: closed,
        matching: find.byKey(const ValueKey('vendor-order-reason')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a listing filter shows its item and can be cleared', (
    tester,
  ) async {
    final server = _Server(groups: [_single()]);
    var cleared = 0;
    await _open(
      tester,
      server,
      listingId: 'l1',
      listingName: 'Nasi Lemak',
      onClear: () => cleared++,
    );

    // The item is a removable chip at the start of the View row.
    final chip = find.byKey(const ValueKey('vendor-order-filter'));
    final row = find.byKey(const ValueKey('vendor-order-tabs'));
    expect(find.descendant(of: row, matching: chip), findsOneWidget);
    expect(
      find.descendant(of: chip, matching: find.text('Nasi Lemak')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(chip).dx,
      lessThan(tester.getTopLeft(find.text('All')).dx),
    );
    expect(server.listQueries.first['listing'], 'l1');
    final summary = server.requests.firstWhere(
      (r) => r.url.path.endsWith('/summary'),
    );
    expect(summary.url.queryParameters['listing'], 'l1');
    await tester.tap(find.byTooltip('Show All Items'));
    // The page switches once the tap has finished, so no red error screen.
    await tester.pump();
    expect(cleared, 1);

    await tester.tap(find.text('Confirm All (1)'));
    await tester.pumpAndSettle();
    final all = server.requests.lastWhere(
      (r) => r.url.path.endsWith('/confirm-all'),
    );
    expect(jsonDecode(all.body), {'listing': 'l1'});
  });

  testWidgets('a failed load shows the shared error with Try Again', (
    tester,
  ) async {
    final server = _Server(fail: true);
    await _open(tester, server);
    expect(find.text("Couldn't load your orders"), findsOneWidget);
    expect(find.text('Server is busy.'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(
      tester.getSize(find.widgetWithText(FilledButton, 'Try Again')).height,
      greaterThanOrEqualTo(48),
    );

    server
      ..fail = false
      ..groups = [_single()];
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Nasi Lemak'), findsOneWidget);
  });

  testWidgets('a new order push reloads the open tab', (tester) async {
    final server = _Server(groups: [_single()]);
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
    final loads = server.listQueries.length;

    pushes.add(const PushMessage(data: {'type': 'new_order', 'orderId': 'o2'}));
    await tester.pumpAndSettle();
    expect(controller.ordersVersion, 1);
    expect(server.listQueries.length, loads + 1);

    pushes.add(const PushMessage(data: {'type': 'stock_low'}));
    await tester.pumpAndSettle();
    expect(
      server.listQueries.length,
      loads + 1,
      reason: 'other pushes change nothing',
    );
  });

  group('new orders come in smoothly', () {
    Future<(_Server, StreamController<PushMessage>)> watching(
      WidgetTester tester,
      List<Map<String, dynamic>> groups,
    ) async {
      final server = _Server(groups: groups);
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
      return (server, pushes);
    }

    // Until the reload's new list is on screen, before its animations run.
    Future<void> settleReload(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    double opacityOf(WidgetTester tester, Finder finder) => tester
        .widget<FadeTransition>(
          find
              .ancestor(of: finder, matching: find.byType(FadeTransition))
              .first,
        )
        .opacity
        .value;

    testWidgets('the empty message closes up as the first order opens', (
      tester,
    ) async {
      final (server, pushes) = await watching(tester, []);
      expect(find.text('No upcoming orders'), findsOneWidget);

      server.groups = [_single()];
      pushes.add(const PushMessage(data: {'type': 'new_order'}));
      await settleReload(tester);
      await tester.pump(SizeFadeSwitcher.standard * 0.5);
      final card = find.byKey(const ValueKey('vendor-order-o1'));
      final list = find.byKey(const ValueKey('vendor-orders-list'));
      final empty = find.text('No upcoming orders');
      double sizeOf(Finder finder) => tester
          .widget<SizeTransition>(
            find
                .ancestor(of: finder, matching: find.byType(SizeTransition))
                .first,
          )
          .sizeFactor
          .value;
      expect(card, findsOneWidget);
      // Each animates its own height: one closing, one opening.
      expect(sizeOf(empty), inExclusiveRange(0, 1));
      expect(sizeOf(list), inExclusiveRange(0, 1));
      expect(opacityOf(tester, empty), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.text('No upcoming orders'), findsNothing);
      expect(opacityOf(tester, card), 1);
    });

    testWidgets('a new order opens in among the others', (tester) async {
      final (server, pushes) = await watching(tester, [_single()]);
      final old = find.byKey(const ValueKey('vendor-order-o1'));

      server.groups = [_single(id: 'o2', name: 'Ben'), _single()];
      pushes.add(const PushMessage(data: {'type': 'new_order'}));
      await settleReload(tester);
      await tester.pump(TodaySummaryCard.change * 0.4);
      final arriving = find.byKey(const ValueKey('vendor-order-o2'));
      expect(opacityOf(tester, arriving), inExclusiveRange(0, 1));
      expect(opacityOf(tester, old), 1, reason: 'cards already there stay');
      await tester.pumpAndSettle();
      expect(opacityOf(tester, arriving), 1);
    });
  });

  testWidgets('the card glides as the arrival line opens and closes', (
    tester,
  ) async {
    final arrive = DateTime.now().add(const Duration(hours: 1));
    final server = _Server(groups: [_single()]);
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
    final placed = find.byKey(const ValueKey('vendor-order-placed'));
    double bottomRow() => tester.getTopLeft(placed).dy;

    Future<void> change(List<Map<String, dynamic>> groups) async {
      final from = bottomRow();
      server.groups = groups;
      pushes.add(const PushMessage(data: {'type': 'stall_orders_changed'}));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      await tester.pump(TodaySummaryCard.change * 0.5);
      final midway = bottomRow();
      await tester.pumpAndSettle();
      final to = bottomRow();
      expect(to, isNot(moreOrLessEquals(from)));
      expect(
        midway,
        inExclusiveRange(from < to ? from : to, from < to ? to : from),
        reason: 'the rows below move with it, not in one jump',
      );
    }

    await change([
      _single(extra: {'arriveAround': arrive.toUtc().toIso8601String()}),
    ]);
    await change([_single()]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an arrival time change reloads the tab silently and animates', (
    tester,
  ) async {
    final arrive = DateTime.now().add(const Duration(hours: 1));
    final server = _Server(groups: [_single()]);
    final pushes = StreamController<PushMessage>.broadcast();
    addTearDown(pushes.close);
    final shown = <PushMessage>[];
    final api = ApiClient(
      client: MockClient((_) async => jsonResponse({'count': 0})),
    );
    final controller = NotificationsController(
      platform: _ShowRecorder(pushes, shown),
      repository: NotificationRepository(api),
      orders: OrderRepository(api),
    );
    addTearDown(controller.dispose);
    await controller.signedIn('vendor');
    await _open(tester, server, controller: controller);
    final line = find.byKey(const ValueKey('vendor-order-arrival'));
    expect(line, findsNothing);

    server.groups = [
      _single(extra: {'arriveAround': arrive.toUtc().toIso8601String()}),
    ];
    pushes.add(const PushMessage(data: {'type': 'stall_orders_changed'}));
    await tester.pump();
    await tester.pump();
    await tester.pump(TodaySummaryCard.change * 0.5);
    expect(line, findsOneWidget);
    expect(
      tester.hasRunningAnimations,
      isTrue,
      reason: 'the line opens in, not at once',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Arriving around'), findsOneWidget);
    expect(shown, isEmpty, reason: 'silent: nothing is shown');
    expect(controller.ordersVersion, 1);

    server.groups = [_single()];
    pushes.add(const PushMessage(data: {'type': 'stall_orders_changed'}));
    await tester.pumpAndSettle();
    expect(line, findsNothing);
  });

  // An order that comes in while the vendor is on another tab must not
  // animate the summary as they open Orders: Flutter pauses a hidden tab's
  // animations, so they would play on arrival. Such a change shows straight
  // away; one that arrives while the vendor watches still rolls.
  testWidgets('a change while the tab is hidden shows at once on return', (
    tester,
  ) async {
    final server = _Server(groups: [_single()])
      ..summary = const {'toCollect': 1, 'value': 4.5, 'pending': 0};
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
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var visible = true;
    late StateSetter show;
    final orders = ApiClient(
      client: MockClient((request) async => server.respond(request)),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<OrderRepository>.value(value: OrderRepository(orders)),
          ChangeNotifierProvider<NotificationsController>.value(
            value: controller,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                show = setState;
                // How the tab bar hides a tab it keeps alive.
                return TickerMode(
                  enabled: visible,
                  child: const VendorOrdersPage(),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('today-summary'));
    expect(find.text('Confirm All'), findsOneWidget);

    // On another tab: a new order arrives and the tab reloads quietly.
    show(() => visible = false);
    await tester.pump();
    server.summary = const {
      'toCollect': 2,
      'value': 9,
      'pending': 1,
      'toPrepare': [
        {'itemName': 'Nasi Lemak', 'quantity': 1},
        {'itemName': 'Mee Goreng', 'quantity': 1},
      ],
    };
    pushes.add(const PushMessage(data: {'type': 'new_order', 'orderId': 'o2'}));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // Back on Orders: already in its new state, nothing left to play.
    show(() => visible = true);
    await tester.pump();
    final arrived = tester.getSize(card).height;
    Finder value(String text) => find.descendant(
      of: find.byKey(const ValueKey('today-value')),
      matching: find.text(text),
    );
    expect(value('RM 9.00'), findsOneWidget);
    expect(value('RM 4.50'), findsNothing, reason: 'nothing still rolling');
    expect(find.text('Confirm All (1)'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(card).height, arrived);
    await tester.pumpAndSettle();
    expect(tester.getSize(card).height, arrived);

    // A change while the vendor watches still rolls in.
    server.summary = const {
      'toCollect': 3,
      'value': 13.5,
      'pending': 2,
      'toPrepare': [
        {'itemName': 'Nasi Lemak', 'quantity': 2},
        {'itemName': 'Mee Goreng', 'quantity': 1},
      ],
    };
    pushes.add(const PushMessage(data: {'type': 'new_order', 'orderId': 'o3'}));
    var rolling = false;
    for (var i = 0; i < 30 && !rolling; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      rolling =
          find
              .descendant(
                of: find.byKey(const ValueKey('today-value')),
                matching: find.textContaining('RM '),
              )
              .evaluate()
              .length ==
          2;
    }
    expect(
      rolling,
      isTrue,
      reason: 'the old figure leaves as the new one comes in',
    );
    await tester.pumpAndSettle();
    expect(value('RM 13.50'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // While there are orders the summary keeps one layout, so it never grows,
  // shrinks or moves the orders. Only the numbers roll. With none left, the
  // Cancel All / Confirm All line closes up.
  testWidgets('the summary keeps one size whatever it says', (tester) async {
    var summary = const TodaySummary(toCollect: 1, value: 1, pending: 1);
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Align(
                alignment: Alignment.topCenter,
                child: TodaySummaryCard(
                  summary: summary,
                  onConfirmAll: () {},
                  onCancelAll: () {},
                ),
              );
            },
          ),
        ),
      ),
    );
    final card = find.byKey(const ValueKey('today-summary'));
    final size = tester.getSize(card);
    expect(find.text('Nothing yet'), findsOneWidget);
    expect(find.text('Confirm All (1)'), findsOneWidget);

    for (final next in const [
      TodaySummary(
        toCollect: 1,
        value: 4.5,
        pending: 1,
        toPrepare: [PrepareItem('Nasi Campur Set', 1)],
      ),
      TodaySummary(
        toCollect: 128,
        value: 98765.43,
        pending: 117,
        toPrepare: [
          PrepareItem('Nasi Lemak Ayam Goreng Berempah Special', 40),
          PrepareItem('Mee Goreng', 30),
          PrepareItem('Roti Jala', 20),
          PrepareItem('Teh Tarik', 10),
        ],
      ),
      TodaySummary(toCollect: 3, value: 12, pending: 0),
    ]) {
      update(() => summary = next);
      // Never a different size, not even mid-change.
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getSize(card), size, reason: '${next.toCollect}, $i');
      }
      await tester.pumpAndSettle();
      expect(tester.getSize(card), size);
    }
    update(
      () => summary = const TodaySummary(toCollect: 0, value: 0, pending: 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cancel-all-today')), findsNothing);
    expect(tester.getSize(card).height, lessThan(size.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a watched change rolls the numbers that changed', (
    tester,
  ) async {
    var summary = const TodaySummary(toCollect: 1, value: 4.5, pending: 1);
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return TodaySummaryCard(
                summary: summary,
                onConfirmAll: () {},
                onCancelAll: () {},
              );
            },
          ),
        ),
      ),
    );
    update(
      () => summary = const TodaySummary(toCollect: 2, value: 9, pending: 1),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    Finder inFigure(String key, String text) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.text(text),
    );
    // The old number leaves upwards as the new one comes up from below.
    expect(inFigure('today-orders', '1'), findsOneWidget);
    expect(inFigure('today-orders', '2'), findsOneWidget);
    expect(
      tester.getTopLeft(inFigure('today-orders', '1')).dy,
      lessThan(tester.getTopLeft(inFigure('today-orders', '2')).dy),
    );
    expect(inFigure('today-value', 'RM 9.00'), findsOneWidget);
    // An unchanged number stays still.
    expect(inFigure('today-pending', '1'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(inFigure('today-orders', '1'), findsNothing);
  });

  testWidgets('To prepare opens the full list in a sheet', (tester) async {
    final server = _Server(groups: [_single()])
      ..summary = const {
        'toCollect': 5,
        'value': 20,
        'pending': 0,
        'toPrepare': [
          {'itemName': 'Nasi Lemak', 'quantity': 4},
          {'itemName': 'Mee Goreng', 'quantity': 3},
          {'itemName': 'Roti Jala', 'quantity': 2},
          {'itemName': 'Teh Tarik', 'quantity': 1},
          {'itemName': 'Kuih Box', 'quantity': 1},
        ],
      };
    await _open(tester, server);

    await tester.tap(find.byKey(const ValueKey('today-to-prepare')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('to-prepare-sheet'));
    expect(
      find.descendant(of: sheet, matching: find.text('To Prepare Today')),
      findsOneWidget,
    );
    for (final (qty, name) in [
      ('4 x', 'Nasi Lemak'),
      ('3 x', 'Mee Goreng'),
      ('2 x', 'Roti Jala'),
      ('1 x', 'Teh Tarik'),
      ('1 x', 'Kuih Box'),
    ]) {
      expect(
        find.descendant(of: sheet, matching: find.text(name)),
        findsOneWidget,
        reason: name,
      );
      expect(
        find.descendant(of: sheet, matching: find.text(qty)),
        findsWidgets,
        reason: qty,
      );
    }
  });

  testWidgets('with nothing to prepare, To prepare opens nothing', (
    tester,
  ) async {
    final server = _Server(groups: [_single()])
      ..summary = const {'toCollect': 0, 'value': 0, 'pending': 0};
    await _open(tester, server);
    expect(find.text('Nothing yet'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('today-to-prepare')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('to-prepare-sheet')), findsNothing);
  });

  // A line cut short ("1 x B…") says nothing, so the line shows as many
  // whole items as fit, then how many more.
  testWidgets('To prepare shows whole items, then how many more', (
    tester,
  ) async {
    final items = [
      const PrepareItem('Nasi Lemak', 4),
      const PrepareItem('Mee Goreng', 3),
      const PrepareItem('Roti Jala', 2),
      const PrepareItem('Teh Tarik', 1),
    ];
    String fit(double width, [List<PrepareItem>? list]) => fitPrepareLine(
      list ?? items,
      maxWidth: width,
      style: const TextStyle(fontSize: 10),
      textScaler: TextScaler.noScaling,
      textDirection: TextDirection.ltr,
    );
    // The test font draws each character 10 px wide.
    expect(
      fit(1000),
      '4 x Nasi Lemak · 3 x Mee Goreng · 2 x Roti Jala · 1 x Teh Tarik',
    );
    expect(fit(400), '4 x Nasi Lemak · 3 x Mee Goreng  +2 more');
    expect(fit(399), '4 x Nasi Lemak  +3 more');
    expect(fit(230), '4 x Nasi Lemak  +3 more');
    // Too narrow for even the first item: its name is shortened, and the
    // count of the rest still shows.
    final short = fit(150);
    expect(short, endsWith('…  +3 more'));
    expect(short, startsWith('4 x '));
    expect(short.length * 10, lessThanOrEqualTo(150));
    expect(fit(320, const []), 'Nothing yet');
  });

  testWidgets('Cancel All asks for a reason, then cancels today', (
    tester,
  ) async {
    final server = _Server(groups: [_single()]);
    await _open(tester, server);

    expect(find.text('Cancel All (2)'), findsOneWidget);
    await tester.tap(find.text('Cancel All (2)'));
    await tester.pumpAndSettle();
    expect(find.text("Cancel All 2 of Today's Orders?"), findsOneWidget);
    expect(find.text('3 x Nasi Lemak'), findsOneWidget);
    expect(find.textContaining('Every customer is told'), findsOneWidget);
    final confirm = find.byKey(const ValueKey('vendor-cancel-confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    // Keeping them sends nothing.
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-keep')));
    await tester.pumpAndSettle();
    expect(server.posts, isEmpty);

    await tester.tap(find.text('Cancel All (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stall Closing Early').last);
    await tester.pumpAndSettle();
    server.summary = const {'toCollect': 0, 'value': 0, 'pending': 0};
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    final all = server.requests.lastWhere(
      (r) => r.url.path.endsWith('/cancel-all'),
    );
    expect(jsonDecode(all.body), {'reason': 'closing_early'});
    expect(find.text('2 orders of Nasi Lemak cancelled.'), findsOneWidget);
    // Nothing left today: the buttons go.
    for (final key in ['cancel-all-today', 'confirm-all-pending']) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
  });

  testWidgets('Cancel All on one item sends that item', (tester) async {
    final server = _Server(groups: [_single()]);
    await _open(tester, server, listingId: 'l1', listingName: 'Nasi Lemak');
    await tester.tap(find.text('Cancel All (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sold Out').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('items will be marked as sold out'), findsOne);
    await tester.tap(find.byKey(const ValueKey('vendor-cancel-confirm')));
    await tester.pumpAndSettle();
    final all = server.requests.lastWhere(
      (r) => r.url.path.endsWith('/cancel-all'),
    );
    expect(jsonDecode(all.body), {'reason': 'sold_out', 'listing': 'l1'});
  });

  // The Orders tab's sheets open over the nav bar, and the To Prepare sheet
  // follows the live summary while the summary behind it rolls. Pumped like
  // the app's tabs: the page in its own navigator, with a nav bar under it.
  Future<(StreamController<PushMessage>, NotificationsController)> openInTab(
    WidgetTester tester,
    _Server server,
  ) async {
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
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final orders = ApiClient(
      client: MockClient((request) async => server.respond(request)),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<OrderRepository>.value(value: OrderRepository(orders)),
          ChangeNotifierProvider<NotificationsController>.value(
            value: controller,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: Navigator(
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        body: VendorOrdersPage(onPickItem: (_, _, _) {}),
                      ),
                    ),
                  ),
                ),
                const SizedBox(key: ValueKey('nav-bar'), height: 80),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (pushes, controller);
  }

  testWidgets('the Orders tab sheets open over the nav bar', (tester) async {
    final server = _Server(groups: [_single()]);
    await openInTab(tester, server);
    final navBar = tester.getRect(find.byKey(const ValueKey('nav-bar')));

    await tester.tap(find.byKey(const ValueKey('today-to-prepare')));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(BottomSheet)).bottom,
      greaterThan(navBar.top),
      reason: 'To Prepare covers the nav bar',
    );
    await tester.tapAt(const Offset(400, 40));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('vendor-order-items')));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(BottomSheet)).bottom,
      greaterThan(navBar.top),
      reason: 'Show Orders For covers the nav bar',
    );
  });

  testWidgets('the To Prepare sheet and the card follow a new order', (
    tester,
  ) async {
    final server = _Server(groups: [_single()]);
    final (pushes, _) = await openInTab(tester, server);
    await tester.tap(find.byKey(const ValueKey('today-to-prepare')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('to-prepare-sheet'));
    Finder inSheet(String text) =>
        find.descendant(of: sheet, matching: find.text(text));
    expect(inSheet('3 x'), findsOneWidget);

    // A new order while the sheet is open.
    server.summary = const {
      'toCollect': 3,
      'value': 16,
      'pending': 2,
      'toPrepare': [
        {'itemName': 'Nasi Lemak', 'quantity': 4},
        {'itemName': 'Teh Tarik', 'quantity': 1},
      ],
    };
    pushes.add(const PushMessage(data: {'type': 'new_order', 'orderId': 'o9'}));
    var rolled = false;
    for (var i = 0; i < 30 && !rolled; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      // The card's number, under the sheet, rolls from 2 to 3.
      final orders = find.descendant(
        of: find.byKey(const ValueKey('today-orders')),
        matching: find.byType(Text),
      );
      rolled = orders.evaluate().length == 2;
    }
    expect(rolled, isTrue, reason: 'the card still rolls under a sheet');
    await tester.pumpAndSettle();
    expect(inSheet('4 x'), findsOneWidget, reason: 'the sheet follows');
    expect(inSheet('3 x'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // To Prepare Today says when each item is wanted.
  final wantedItems = [
    // One time, nobody gave an arrival: when pickup opens.
    PrepareItem(
      'Kuih Lapis',
      3,
      times: [PrepareTime(3, DateTime(2026, 12, 7, 12, 30))],
    ),
    // One time, a customer's arrival.
    PrepareItem(
      'Teh Tarik',
      1,
      times: [PrepareTime(1, DateTime(2026, 12, 7, 13, 30), arrival: true)],
    ),
    // Mixed: one from when pickup opens, one arriving later.
    PrepareItem(
      'Mee Goreng',
      2,
      times: [
        PrepareTime(1, DateTime(2026, 12, 7, 12)),
        PrepareTime(1, DateTime(2026, 12, 7, 13, 30), arrival: true),
      ],
    ),
  ];

  testWidgets('To Prepare Today says when each item is wanted', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showToPrepareSheet(
                context,
                ValueNotifier(
                  TodaySummary(
                    toCollect: 3,
                    value: 12,
                    pending: 0,
                    toPrepare: wantedItems,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    String times(String item) => tester
        .widget<Text>(
          find
              .descendant(
                of: find.byKey(ValueKey('to-prepare-times-$item')),
                matching: find.byType(Text),
              )
              .first,
        )
        .textSpan!
        .toPlainText(includePlaceholders: false);
    expect(times('Kuih Lapis'), 'from 12:30\u00A0PM');
    expect(times('Teh Tarik'), 'at 1:30\u00A0PM');
    expect(times('Mee Goreng'), '1 from 12:00\u00A0PM · 1 at 1:30\u00A0PM');
    // A walking icon marks each arrival time, and only those.
    Finder walk(String item) => find.descendant(
      of: find.byKey(ValueKey('to-prepare-times-$item')),
      matching: find.byIcon(Icons.directions_walk),
    );
    expect(walk('Kuih Lapis'), findsNothing);
    expect(walk('Teh Tarik'), findsOneWidget);
    expect(walk('Mee Goreng'), findsOneWidget);
    // Every item's times sit under its name, lined up with it.
    for (final item in ['Kuih Lapis', 'Teh Tarik', 'Mee Goreng']) {
      final name = tester.getRect(find.text(item));
      final time = tester.getRect(
        find.byKey(ValueKey('to-prepare-times-$item')),
      );
      expect(time.top, greaterThanOrEqualTo(name.bottom), reason: item);
      expect(
        time.left,
        moreOrLessEquals(name.left, epsilon: 0.5),
        reason: item,
      );
    }
  });

  test('the summary reads each item\'s wanted times', () {
    final summary = TodaySummary.fromJson({
      'toCollect': 2,
      'value': 7,
      'pending': 0,
      'toPrepare': [
        {
          'itemName': 'Mee Goreng',
          'quantity': 2,
          'times': [
            {'quantity': 1, 'at': '2026-12-07T04:00:00.000Z', 'arrival': false},
            {'quantity': 1, 'at': '2026-12-07T05:30:00.000Z', 'arrival': true},
          ],
        },
        // An older server sends no times.
        {'itemName': 'Teh Tarik', 'quantity': 1},
      ],
    });
    final mee = summary.toPrepare.first;
    expect(mee.times.length, 2);
    expect(mee.times.last.arrival, isTrue);
    expect(
      mee.times.first.at,
      DateTime.parse('2026-12-07T04:00:00.000Z').toLocal(),
    );
    expect(summary.toPrepare.last.times, isEmpty);
  });

  // "RM 20699715.00" would fill its column and run into To confirm, so big
  // figures shorten ("19k").
  test('summary figures stay short', () {
    expect(summaryMoney(0), 'RM 0.00');
    expect(summaryMoney(4.5), 'RM 4.50');
    expect(summaryMoney(12345.6), 'RM 12,345.60');
    expect(summaryMoney(99999.99), 'RM 99,999.99');
    expect(summaryMoney(100000), 'RM 100k');
    expect(summaryMoney(123456), 'RM 123k');
    expect(summaryMoney(999999), 'RM 1m');
    expect(summaryMoney(20699715), 'RM 20.7m');
    expect(summaryMoney(19000000), 'RM 19m');
    expect(summaryMoney(1234567890), 'RM 1.2b');
    expect(summaryCount(43), '43');
    expect(summaryCount(9999), '9,999');
    expect(summaryCount(19000), '19k');
    expect(summaryCount(12345), '12.3k');
    expect(summaryCount(999960), '1m');
  });

  // To confirm's number is amber while orders wait, green at 0; the label
  // stays grey.
  testWidgets('To confirm turns amber while orders wait', (tester) async {
    var summary = const TodaySummary(toCollect: 2, value: 8, pending: 2);
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return TodaySummaryCard(
                summary: summary,
                onConfirmAll: () {},
                onCancelAll: () {},
              );
            },
          ),
        ),
      ),
    );
    Color? colorOf(String text) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('today-pending')),
            matching: find.text(text),
          ),
        )
        .style
        ?.color;
    expect(colorOf('2'), AppColors.endingSoon);
    expect(colorOf('To confirm'), AppColors.textMuted, reason: 'label grey');

    update(
      () => summary = const TodaySummary(toCollect: 2, value: 8, pending: 0),
    );
    await tester.pumpAndSettle();
    final green = AppTheme.light.colorScheme.primary;
    expect(colorOf('0'), green);
    expect(colorOf('To confirm'), AppColors.textMuted);
  });

  // In To Prepare Today, a new item or a new order fades the list across
  // while the sheet's height glides, instead of rows jumping; a quantity
  // alone still rolls in place.
  testWidgets('To Prepare Today glides to a new list', (tester) async {
    final summary = ValueNotifier<TodaySummary?>(
      const TodaySummary(
        toCollect: 2,
        value: 8,
        pending: 0,
        toPrepare: [PrepareItem('Nasi Lemak', 2), PrepareItem('Teh Tarik', 1)],
      ),
    );
    addTearDown(summary.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showToPrepareSheet(context, summary),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('to-prepare-sheet'));
    double height() => tester.getSize(sheet).height;
    final before = height();

    // A new item that goes first.
    summary.value = const TodaySummary(
      toCollect: 3,
      value: 12,
      pending: 1,
      toPrepare: [
        PrepareItem('Kuih Lapis', 1),
        PrepareItem('Nasi Lemak', 2),
        PrepareItem('Teh Tarik', 1),
      ],
    );
    await tester.pump();
    await tester.pump(TodaySummaryCard.change * 0.5);
    final midway = height();
    expect(midway, greaterThan(before), reason: 'the height is gliding');
    expect(
      find.descendant(of: sheet, matching: find.text('Nasi Lemak')),
      findsOneWidget,
      reason: 'rows already there stay; the list is not drawn again',
    );
    final arriving = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.descendant(of: sheet, matching: find.text('Kuih Lapis')),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(arriving.opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(height(), greaterThan(midway));
    expect(
      find.descendant(of: sheet, matching: find.text('Nasi Lemak')),
      findsOneWidget,
    );

    // Same items, same order, one quantity: only that number rolls.
    summary.value = const TodaySummary(
      toCollect: 4,
      value: 16,
      pending: 2,
      toPrepare: [
        PrepareItem('Kuih Lapis', 1),
        PrepareItem('Nasi Lemak', 3),
        PrepareItem('Teh Tarik', 1),
      ],
    );
    await tester.pump();
    await tester.pump(TodaySummaryCard.change * 0.5);
    expect(
      find.descendant(of: sheet, matching: find.text('Nasi Lemak')),
      findsOneWidget,
      reason: 'no cross-fade for a quantity',
    );
    expect(find.descendant(of: sheet, matching: find.text('2 x')), findsOne);
    expect(find.descendant(of: sheet, matching: find.text('3 x')), findsOne);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet, matching: find.text('2 x')),
      findsNothing,
    );

    // An item no longer wanted fades and closes up where it was.
    summary.value = const TodaySummary(
      toCollect: 3,
      value: 12,
      pending: 1,
      toPrepare: [PrepareItem('Kuih Lapis', 1), PrepareItem('Teh Tarik', 1)],
    );
    await tester.pump();
    await tester.pump(TodaySummaryCard.change * 0.5);
    final leaving = find.descendant(
      of: sheet,
      matching: find.text('Nasi Lemak'),
    );
    expect(leaving, findsOneWidget, reason: 'still there while it leaves');
    expect(
      tester.getTopLeft(leaving).dy,
      lessThan(
        tester
            .getTopLeft(
              find.descendant(of: sheet, matching: find.text('Teh Tarik')),
            )
            .dy,
      ),
      reason: 'it leaves from its own place',
    );
    await tester.pumpAndSettle();
    expect(leaving, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long To Prepare list keeps its scroll on an update', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    List<PrepareItem> items(int first) => [
      for (var i = 0; i < 30; i++) PrepareItem('Item $i', i == 0 ? first : 1),
    ];
    final summary = ValueNotifier<TodaySummary?>(
      TodaySummary(toCollect: 30, value: 30, pending: 0, toPrepare: items(1)),
    );
    addTearDown(summary.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showToPrepareSheet(context, summary),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('to-prepare-sheet'));
    await tester.drag(sheet, const Offset(0, -300));
    await tester.pumpAndSettle();
    final scrolled = tester
        .state<ScrollableState>(
          find.descendant(of: sheet, matching: find.byType(Scrollable)),
        )
        .position
        .pixels;
    expect(scrolled, greaterThan(0));

    summary.value = TodaySummary(
      toCollect: 31,
      value: 31,
      pending: 1,
      toPrepare: items(2),
    );
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget, reason: 'the sheet stays open');
    expect(
      tester
          .state<ScrollableState>(
            find.descendant(of: sheet, matching: find.byType(Scrollable)),
          )
          .position
          .pixels,
      scrolled,
    );
  });

  // A bundle that a cancel turns into a single order (in Upcoming the
  // cancelled item leaves the card) must not jump in one frame. Watched, the
  // card fades from the old layout to the new one while its height glides;
  // not watched, it shows the new layout at once.
  Map<String, dynamic> bundle() => groupJson([
    vendorOrderJson(id: 'o1'),
    vendorOrderJson(id: 'o2', item: 'Teh Tarik', quantity: 1, total: 3),
  ], key: 'c1');
  Map<String, dynamic> leftAlone() =>
      groupJson([vendorOrderJson(id: 'o1')], key: 'c1');

  testWidgets('a bundle that becomes a single order fades and glides to it', (
    tester,
  ) async {
    final server = _Server(groups: [bundle()]);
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

    final card = find.byKey(const ValueKey('vendor-order-c1'));
    final before = tester.getSize(card).height;
    expect(_title('Nasi Lemak & 1 more'), findsOneWidget);
    expect(find.text('Cancel All'), findsOneWidget);

    // The customer cancels the Teh Tarik while the vendor watches.
    server.groups = [leftAlone()];
    pushes.add(
      const PushMessage(data: {'type': 'order_cancelled', 'orderId': 'o2'}),
    );
    var crossing = false;
    var between = false;
    for (var i = 0; i < 60 && !(crossing && between); i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final title = find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('vendor-order-title')),
      );
      if (title.evaluate().length == 2) crossing = true;
      final height = tester.getSize(card).height;
      if (crossing && height < before - 1 && height > 1) between = true;
    }
    expect(crossing, isTrue, reason: 'the two layouts cross-fade');
    final midway = tester.getSize(card).height;
    await tester.pumpAndSettle();
    final after = tester.getSize(card).height;
    expect(after, lessThan(before));
    expect(midway, greaterThan(after), reason: 'the height glides down');
    expect(find.text('Nasi Lemak'), findsOneWidget);
    expect(_title('Nasi Lemak & 1 more'), findsNothing);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Cancel All'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a layout change the vendor did not watch shows at once', (
    tester,
  ) async {
    var group = OrderGroup.fromJson(bundle());
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return VendorOrderCard(
                key: const ValueKey('card'),
                group: group,
                now: DateTime.now(),
                onOpen: () {},
                animate: false,
              );
            },
          ),
        ),
      ),
    );
    update(() => group = OrderGroup.fromJson(leftAlone()));
    await tester.pump();
    expect(find.byKey(const ValueKey('vendor-order-title')), findsOneWidget);
    expect(find.text('Nasi Lemak'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  // With the phone's "remove animations" setting on, a change in the open
  // To Prepare sheet shows at once, without Flutter's "mutated in its own
  // performLayout" error (a zero-length size animation finishes mid-layout).
  testWidgets('with animations off, To Prepare Today changes at once', (
    tester,
  ) async {
    final summary = ValueNotifier<TodaySummary?>(
      const TodaySummary(
        toCollect: 1,
        value: 4,
        pending: 0,
        toPrepare: [PrepareItem('Nasi Lemak', 1)],
      ),
    );
    addTearDown(summary.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showToPrepareSheet(context, summary),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    summary.value = TodaySummary(
      toCollect: 2,
      value: 8,
      pending: 1,
      toPrepare: [
        const PrepareItem('Kuih Lapis', 1),
        PrepareItem(
          'Nasi Lemak',
          2,
          times: [PrepareTime(2, DateTime(2026, 12, 7, 12, 30))],
        ),
      ],
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Kuih Lapis'), findsOneWidget);
    expect(find.text('from 12:30\u00A0PM'), findsOneWidget);
  });

  // After cancelling one item on a bundle's Order Details and going back,
  // the card is already in its new layout: the tab reloaded quietly while
  // the details were open, and coming back doesn't reload over it.
  testWidgets('back from Order Details, the card is already up to date', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server(groups: [bundle()]);
    final api = ApiClient(
      client: MockClient((request) async => server.respond(request)),
    );
    await tester.pumpWidget(
      Provider<OrderRepository>.value(
        value: OrderRepository(api),
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: VendorOrdersPage(
              onOpenOrder: (context, id) => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      // The vendor cancels the Teh Tarik on Order Details.
                      onPressed: () async {
                        server.groups = [leftAlone()];
                        await VendorOrderRepository(api)
                            .cancel('o2', reason: VendorCancelReason.soldOut);
                      },
                      child: const Text('cancel one'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('vendor-order-c1'));
    await tester.tap(_title('Nasi Lemak & 1 more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('cancel one'));
    await tester.pumpAndSettle();
    final listLoads = server.requests
        .where((request) => request.url.path == '/api/orders/vendor')
        .length;

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (card.evaluate().isEmpty) continue;
      final titles = find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('vendor-order-title')),
      );
      expect(titles, findsOneWidget, reason: 'no cross-fade on return');
      expect(
        find.descendant(of: card, matching: find.text('Nasi Lemak')),
        findsOneWidget,
      );
    }
    await tester.pumpAndSettle();
    expect(_title('Nasi Lemak & 1 more'), findsNothing);
    expect(
      server.requests
          .where((request) => request.url.path == '/api/orders/vendor')
          .length,
      listLoads,
      reason: 'the quiet reload is kept',
    );
    expect(tester.takeException(), isNull);
  });
}
