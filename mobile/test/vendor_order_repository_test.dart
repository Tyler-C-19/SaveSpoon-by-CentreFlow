import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/orders/domain/order.dart';
import 'package:savespoon/features/vendor_orders/data/vendor_order_repository.dart';
import 'package:savespoon/features/vendor_orders/domain/order_group.dart';
import 'package:savespoon/features/vendor_orders/domain/vendor_order.dart';

import 'helpers.dart';
import 'order_repository_test.dart' show orderJson;

Map<String, dynamic> vendorOrderJson({
  String id = 'o1',
  String status = 'pending',
  String item = 'Nasi Lemak',
  int quantity = 2,
  double total = 9,
  DateTime? pickupEnd,
  Map<String, dynamic> extra = const {},
}) {
  final end = pickupEnd ?? DateTime.now().add(const Duration(hours: 2));
  final open = status == 'pending' || status == 'confirmed';
  return {
    '_id': id,
    'ref': '#${id.toUpperCase()}',
    'listing': 'l-$item',
    'itemName': item,
    'category': 'Rice',
    'quantity': quantity,
    'unitPrice': total / quantity,
    'totalPrice': total,
    'pickupStart': end
        .subtract(const Duration(hours: 2))
        .toUtc()
        .toIso8601String(),
    'pickupEnd': end.toUtc().toIso8601String(),
    'status': status,
    'createdAt': DateTime.now()
        .subtract(const Duration(minutes: 30))
        .toUtc()
        .toIso8601String(),
    'canConfirm': status == 'pending' && end.isAfter(DateTime.now()),
    'canCancel': open && end.isAfter(DateTime.now()),
    ...extra,
  };
}

Map<String, dynamic> groupJson(
  List<Map<String, dynamic>> orders, {
  String name = 'Aisyah',
  String? key,
}) => {
  'key': key ?? orders.first['_id'],
  'customerName': name,
  'totalPrice': orders.fold<double>(
    0,
    (sum, order) => sum + (order['totalPrice'] as num).toDouble(),
  ),
  'orders': orders,
};

class _Recorder {
  final List<http.Request> requests = [];

  ApiClient client(Object Function(http.Request request) respond) => ApiClient(
    client: MockClient((request) async {
      requests.add(request);
      return jsonResponse(respond(request));
    }),
  );
}

void main() {
  test('groups load with the tab, page and listing filter', () async {
    final recorder = _Recorder();
    final repository = VendorOrderRepository(
      recorder.client(
        (_) => {
          'groups': [
            groupJson([
              vendorOrderJson(id: 'a1'),
              vendorOrderJson(id: 'a2', item: 'Kuih', quantity: 1, total: 3),
            ], key: 'checkout-1'),
          ],
          'hasMore': true,
        },
      ),
    );

    final page = await repository.fetchGroups(
      tab: VendorOrderTab.history,
      page: 2,
      listingId: 'l 1',
    );

    final url = recorder.requests.single.url;
    expect(url.path, '/api/orders/vendor');
    expect(url.queryParameters, {
      'tab': 'history',
      'page': '2',
      'listing': 'l 1',
    });
    expect(page.hasMore, isTrue);
    final group = page.groups.single;
    expect(group.isGroup, isTrue);
    expect(group.customerName, 'Aisyah');
    expect(group.itemCount, 3);
    expect(group.totalPrice, 12);
    expect(group.first.ref, '#A1');
  });

  test('without a filter no listing is sent', () async {
    final recorder = _Recorder();
    await VendorOrderRepository(
      recorder.client((_) => {'groups': [], 'hasMore': false}),
    ).fetchGroups();
    expect(recorder.requests.single.url.queryParameters, {
      'tab': 'upcoming',
      'page': '1',
    });
  });

  test('summary, group, confirm, Confirm All and cancel call their endpoints', () async {
    final recorder = _Recorder();
    final repository = VendorOrderRepository(
      recorder.client((request) {
        final path = request.url.path;
        if (path.endsWith('/summary')) {
          return {'toCollect': 3, 'value': 12.5, 'pending': 2};
        }
        if (request.method == 'GET') {
          return {
            'group': groupJson([vendorOrderJson(id: 'g1')]),
            'orderId': 'g1',
          };
        }
        if (path.endsWith('/cancel')) {
          return {
            'cancelled': [vendorOrderJson(id: 'g1', status: 'cancelled')],
          };
        }
        return {
          'confirmed': [vendorOrderJson(id: 'g1', status: 'confirmed')],
        };
      }),
    );

    final summary = await repository.fetchSummary(listingId: 'l1');
    expect([summary.toCollect, summary.value, summary.pending], [3, 12.5, 2]);
    expect((await repository.fetchGroup('g1')).first.id, 'g1');
    expect(
      (await repository.confirm('g1', wholeGroup: true)).single.status,
      'confirmed',
    );
    expect((await repository.confirmAll()).length, 1);
    final cancelled = await repository.cancel(
      'g1',
      reason: VendorCancelReason.soldOut,
      alsoSameItem: true,
    );
    expect(cancelled.single.status, 'cancelled');

    final sent = [
      for (final request in recorder.requests)
        '${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}',
    ];
    expect(sent, [
      'GET /api/orders/vendor/summary?listing=l1',
      'GET /api/orders/vendor/g1',
      'POST /api/orders/vendor/g1/confirm',
      'POST /api/orders/vendor/confirm-all',
      'POST /api/orders/vendor/g1/cancel',
    ]);
    expect(jsonDecode(recorder.requests[2].body), {'wholeGroup': true});
    expect(jsonDecode(recorder.requests[3].body), <String, dynamic>{});
    expect(jsonDecode(recorder.requests[4].body), {
      'reason': 'sold_out',
      'wholeGroup': false,
      'alsoSameItem': true,
    });
  });

  test('a vendor order reads its stage, reasons and actions', () {
    final now = DateTime.now();
    final pending = VendorOrder.fromJson(vendorOrderJson());
    expect(pending.stageAt(now), OrderStage.pending);
    expect(pending.canConfirmAt(now), isTrue);
    expect(pending.canCancelAt(now), isTrue);

    final ended = VendorOrder.fromJson(
      vendorOrderJson(pickupEnd: now.subtract(const Duration(minutes: 1))),
    );
    expect(ended.stageAt(now), OrderStage.pickupEnded);
    expect(ended.canCancelAt(now), isFalse);

    final byCustomer = VendorOrder.fromJson(
      vendorOrderJson(
        status: 'cancelled',
        extra: {'cancelledBy': 'customer', 'cancelReason': 'changed_mind'},
      ),
    );
    expect(byCustomer.reasonText(), 'Changed their mind');
    final byStall = VendorOrder.fromJson(
      vendorOrderJson(
        status: 'cancelled',
        extra: {'cancelledBy': 'vendor', 'cancelReason': 'sold_out'},
      ),
    );
    expect(byStall.reasonText(), 'Sold out');
    expect(pending.reasonText(), isNull);
  });

  test('a group shows the stage that still needs attention', () {
    final now = DateTime.now();
    OrderGroup group(List<String> statuses) => OrderGroup.fromJson(
      groupJson([
        for (final (index, status) in statuses.indexed)
          vendorOrderJson(id: 'o$index', status: status),
      ]),
    );
    expect(group(['confirmed', 'pending']).stageAt(now), OrderStage.pending);
    expect(
      group(['cancelled', 'confirmed']).stageAt(now),
      OrderStage.confirmed,
    );
    expect(
      group(['cancelled', 'cancelled']).stageAt(now),
      OrderStage.cancelled,
    );
    expect(
      group(['pending', 'confirmed', 'cancelled']).confirmableAt(now).length,
      1,
    );
    expect(
      group(['pending', 'confirmed', 'cancelled']).cancellableAt(now).length,
      2,
    );
  });

  test('the customer saves or clears an arrival time', () async {
    final recorder = _Recorder();
    final time = DateTime.utc(2026, 12, 7, 9, 30);
    final repository = OrderRepository(
      recorder.client(
        (request) => {
          'order': {
            ...orderJson(),
            'arriveAround': (jsonDecode(request.body) as Map)['arriveAround'],
          },
          'arrivalSavesLeft': 1,
        },
      ),
    );

    final saved = await repository.setArrival('o1', time.toLocal());
    expect(recorder.requests.single.method, 'PUT');
    expect(recorder.requests.single.url.path, '/api/orders/o1/arrival');
    expect(jsonDecode(recorder.requests.single.body), {
      'arriveAround': '2026-12-07T09:30:00.000Z',
    });
    expect(saved.arriveAround, time.toLocal());
    expect(saved.savesLeft, 1);

    final cleared = await repository.setArrival('o1', null);
    expect(jsonDecode(recorder.requests.last.body), {'arriveAround': null});
    expect(cleared.arriveAround, isNull);
  });

  test('customer orders read the stall cancel and arrival fields', () {
    final order = Order.fromJson({
      ...orderJson(status: 'cancelled'),
      'cancelledBy': 'vendor',
      'cancelReason': 'closing_early',
      'arriveAround': '2026-12-07T09:30:00.000Z',
      'arrivalSavesLeft': 2,
    });
    expect(order.cancelledByStall, isTrue);
    expect(order.stallReasonLabel, 'Vendor closing early');
    expect(order.arriveAround, DateTime.utc(2026, 12, 7, 9, 30).toLocal());
    expect(order.arrivalSavesLeft, 2);
    final moved = order.withArrival(null, 1);
    expect(moved.arriveAround, isNull);
    expect(moved.arrivalSavesLeft, 1);
    expect(moved.cancelReason, 'closing_early');
  });
}
