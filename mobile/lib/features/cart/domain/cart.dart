import '../../seller_profile/domain/geo_point.dart';
import '../../seller_profile/domain/vendor_info.dart';

class CartItem {
  const CartItem({
    required this.listingId,
    required this.itemName,
    required this.stallName,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    required this.available,
    required this.notices,
    this.reason,
    this.category,
    this.imageThumbUrl,
    this.pickupAddress,
    this.stockLeft,
    this.pickupStart,
    this.pickupEnd,
    this.pickupLocation,
    this.pickupPlaceId,
    this.acceptsCard = false,
  });

  factory CartItem.fromJson(Map<String, dynamic> json) => CartItem(
    listingId: json['listingId'] as String,
    itemName: json['itemName'] as String,
    stallName: json['stallName'] as String,
    quantity: json['quantity'] as int,
    unitPrice: (json['unitPrice'] as num).toDouble(),
    lineTotal: (json['lineTotal'] as num).toDouble(),
    available: json['available'] as bool,
    reason: json['reason'] as String?,
    notices: [for (final item in json['notices'] as List) item as String],
    category: json['category'] as String?,
    imageThumbUrl: json['imageThumbUrl'] as String?,
    pickupAddress: json['pickupAddress'] as String?,
    stockLeft: json['stockLeft'] as int?,
    pickupStart: json['pickupStart'] == null
        ? null
        : DateTime.parse(json['pickupStart'] as String).toLocal(),
    pickupEnd: json['pickupEnd'] == null
        ? null
        : DateTime.parse(json['pickupEnd'] as String).toLocal(),
    pickupLocation: geoPointFrom(json['pickupLocation']),
    pickupPlaceId: json['pickupPlaceId'] as String?,
    acceptsCard: json['acceptsCard'] == true,
  );

  final String listingId;
  final String itemName;
  final String stallName;
  final int quantity;
  final double unitPrice;
  final double lineTotal;
  final bool available;
  final String? reason;
  final List<String> notices;
  final String? category;
  final String? imageThumbUrl;
  final String? pickupAddress;
  final int? stockLeft;
  final DateTime? pickupStart;
  final DateTime? pickupEnd;
  final GeoPoint? pickupLocation;
  final String? pickupPlaceId;
  // The item's stall takes card payments.
  final bool acceptsCard;
}

class Cart {
  const Cart({
    required this.items,
    required this.total,
    required this.warnings,
    this.cardAvailable = false,
    this.cardNote,
    this.maxItems = defaultMaxItems,
  });

  // The server's limit before it says otherwise.
  static const int defaultMaxItems = 10;

  factory Cart.fromJson(Map<String, dynamic> json) => Cart(
    items: [
      for (final item in json['items'] as List)
        CartItem.fromJson(item as Map<String, dynamic>),
    ],
    total: (json['total'] as num).toDouble(),
    warnings: [for (final item in json['warnings'] as List) item as String],
    cardAvailable: json['cardAvailable'] == true,
    cardNote: json['cardNote'] as String?,
    maxItems: json['maxItems'] as int? ?? defaultMaxItems,
  );

  final List<CartItem> items;
  final double total;
  final List<String> warnings;
  // Card can pay for the whole cart: every stall takes it and the
  // total is at least RM 2.00. Otherwise [cardNote] says why not.
  final bool cardAvailable;
  final String? cardNote;
  // The most the cart holds, counting each item's quantity.
  final int maxItems;

  int get quantityTotal => items.fold(0, (sum, item) => sum + item.quantity);

  // How high [item]'s quantity can go before the cart is full; never below
  // what it has now, so a cart filled before the limit can still go down.
  int maxQuantityOf(CartItem item) {
    final room = maxItems - quantityTotal;
    return room > 0 ? item.quantity + room : item.quantity;
  }

  List<CartItem> get availableItems => [
    for (final item in items)
      if (item.available) item,
  ];

  bool get hasUnavailable => items.any((item) => !item.available);

  Map<String, List<CartItem>> get itemsByStall {
    final groups = <String, List<CartItem>>{};
    for (final item in items) {
      (groups[item.stallName] ??= []).add(item);
    }
    return groups;
  }
}
