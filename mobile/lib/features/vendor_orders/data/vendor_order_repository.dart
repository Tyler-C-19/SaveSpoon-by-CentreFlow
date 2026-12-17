import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../orders/data/order_repository.dart';
import '../domain/order_group.dart';
import '../domain/vendor_order.dart';

class VendorOrderPage {
  const VendorOrderPage({required this.groups, required this.hasMore});

  final List<OrderGroup> groups;
  final bool hasMore;
}

class VendorOrderRepository {
  VendorOrderRepository(this.api);

  // The provided repository, or one sharing the order repository's client.
  factory VendorOrderRepository.of(BuildContext context) =>
      context.read<VendorOrderRepository?>() ??
      VendorOrderRepository(context.read<OrderRepository>().api);

  final ApiClient api;

  static String _query(Map<String, String?> values) {
    final parts = [
      for (final entry in values.entries)
        if (entry.value != null)
          '${entry.key}=${Uri.encodeQueryComponent(entry.value!)}',
    ];
    return parts.isEmpty ? '' : '?${parts.join('&')}';
  }

  // The stall's own items, for the Orders tab's item picker: (id, name),
  // A to Z.
  Future<List<(String, String)>> fetchItems() async {
    final data = await api.get('/api/listings/mine');
    final items = [
      for (final item in data['listings'] as List? ?? const [])
        if (item is Map<String, dynamic> && item['_id'] is String)
          (item['_id'] as String, item['title'] as String? ?? 'Item'),
    ];
    items.sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
    return items;
  }

  Future<VendorOrderPage> fetchGroups({
    VendorOrderTab tab = VendorOrderTab.upcoming,
    int page = 1,
    String? listingId,
  }) async {
    final data = await api.get(
      '/api/orders/vendor${_query({'tab': tab.name, 'page': '$page', 'listing': listingId})}',
    );
    return VendorOrderPage(
      groups: [
        for (final item in data['groups'] as List? ?? const [])
          OrderGroup.fromJson(item as Map<String, dynamic>),
      ],
      hasMore: data['hasMore'] as bool? ?? false,
    );
  }

  Future<TodaySummary> fetchSummary({String? listingId}) async {
    final data = await api.get(
      '/api/orders/vendor/summary${_query({'listing': listingId})}',
    );
    return TodaySummary.fromJson(data as Map<String, dynamic>);
  }

  // The order with the rest of its checkout from this stall.
  Future<OrderGroup> fetchGroup(String orderId) async {
    final data = await api.get('/api/orders/vendor/$orderId');
    return OrderGroup.fromJson(data['group'] as Map<String, dynamic>);
  }

  static List<VendorOrder> _orders(Object? items) => [
    for (final item in items as List? ?? const [])
      VendorOrder.fromJson(item as Map<String, dynamic>),
  ];

  Future<List<VendorOrder>> confirm(
    String orderId, {
    bool wholeGroup = false,
  }) async {
    final data = await api.post(
      '/api/orders/vendor/$orderId/confirm',
      body: {'wholeGroup': wholeGroup},
    );
    return _orders(data['confirmed']);
  }

  Future<List<VendorOrder>> confirmAll({String? listingId}) async {
    final data = await api.post(
      '/api/orders/vendor/confirm-all',
      body: {'listing': ?listingId},
    );
    return _orders(data['confirmed']);
  }

  // Cancel All on the Orders tab: every open order to collect today.
  Future<List<VendorOrder>> cancelAllToday({
    required VendorCancelReason reason,
    String? listingId,
  }) async {
    final data = await api.post(
      '/api/orders/vendor/cancel-all',
      body: {'reason': reason.value, 'listing': ?listingId},
    );
    return _orders(data['cancelled']);
  }

  Future<List<VendorOrder>> cancel(
    String orderId, {
    required VendorCancelReason reason,
    bool wholeGroup = false,
    bool alsoSameItem = false,
  }) async {
    final data = await api.post(
      '/api/orders/vendor/$orderId/cancel',
      body: {
        'reason': reason.value,
        'wholeGroup': wholeGroup,
        'alsoSameItem': alsoSameItem,
      },
    );
    return _orders(data['cancelled']);
  }
}
