import '../../payments/domain/payment.dart';

enum OrderTab {
  all('All'),
  upcoming('Upcoming'),
  history('History'),
  cancelled('Cancelled');

  const OrderTab(this.label);

  final String label;
}

// What the customer sees on the status chip. `paymentFailed`: a card checkout
// that was never paid.
enum OrderStage {
  pending,
  confirmed,
  completed,
  cancelled,
  pickupEnded,
  paymentFailed,
}

enum CancelReason {
  changedMind('changed_mind', 'Changed My Mind'),
  orderedByMistake('ordered_by_mistake', 'Ordered by Mistake'),
  cannotMakePickup('cannot_make_pickup', "Can't Make the Pickup Time"),
  other('other', 'Other');

  const CancelReason(this.value, this.label);

  final String value;
  final String label;
}

// Another open order from the same checkout, shown when cancelling.
class CheckoutItem {
  const CheckoutItem({
    required this.id,
    required this.itemName,
    required this.quantity,
    required this.stallName,
    required this.canCancel,
  });

  factory CheckoutItem.fromJson(Map<String, dynamic> json) => CheckoutItem(
    id: json['_id'] as String,
    itemName: json['itemName'] as String,
    quantity: json['quantity'] as int,
    stallName: json['stallName'] as String,
    canCancel: json['canCancel'] as bool? ?? false,
  );

  final String id;
  final String itemName;
  final int quantity;
  final String stallName;
  final bool canCancel;
}

// One item a pickup QR covers.
class QrItem {
  const QrItem({required this.itemName, required this.quantity});

  factory QrItem.fromJson(Map<String, dynamic> json) => QrItem(
    itemName: json['itemName'] as String,
    quantity: json['quantity'] as int,
  );

  final String itemName;
  final int quantity;
}

// What a cancel means for payment: "RM 9.00 will be refunded to your
// card." for orders paid by card, otherwise that nothing was paid.
String cancelPaymentNote(List<Order> orders) {
  final paid = [
    for (final order in orders)
      if (order.paidByCard) order,
  ];
  if (paid.isNotEmpty) {
    return refundSentence(
      paid.fold<double>(0, (sum, order) => sum + order.totalPrice),
    );
  }
  return orders.length > 1
      ? 'No payment was taken, as these orders were pay at pickup.'
      : noPaymentTaken;
}

class Order {
  const Order({
    required this.id,
    required this.itemName,
    required this.stallName,
    required this.quantity,
    required this.totalPrice,
    required this.pickupStart,
    required this.pickupEnd,
    required this.status,
    this.unitPrice,
    this.createdAt,
    this.checkoutId,
    this.cancelledAt,
    this.cancelUntil,
    this.otherCancellable = 0,
    this.checkoutOrders = const [],
    this.pickupAddress,
    this.category,
    this.imageThumbUrl,
    this.cancelledBy,
    this.cancelReason,
    this.cancelNote,
    this.arriveAround,
    this.arrivalSavesLeft = 0,
    this.pickupCode,
    this.sameQrItems = const [],
    this.paymentMethod,
    this.paymentStatus,
    this.paymentFailure,
    this.refundedAt,
    this.cardBrand,
    this.cardLast4,
    this.listingId,
    this.rating,
    this.rateUntil,
  });

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['_id'] as String,
    itemName: json['itemName'] as String,
    stallName: json['stallName'] as String,
    pickupAddress: json['pickupAddress'] as String?,
    category: json['category'] as String?,
    imageThumbUrl: json['imageThumbUrl'] as String?,
    quantity: json['quantity'] as int,
    unitPrice: (json['unitPrice'] as num?)?.toDouble(),
    totalPrice: (json['totalPrice'] as num).toDouble(),
    pickupStart: DateTime.parse(json['pickupStart'] as String).toLocal(),
    pickupEnd: DateTime.parse(json['pickupEnd'] as String).toLocal(),
    status: json['status'] as String,
    createdAt: _date(json['createdAt']),
    checkoutId: json['checkoutId'] as String?,
    cancelledAt: _date(json['cancelledAt']),
    cancelUntil: _date(json['cancelUntil']),
    otherCancellable: json['otherCancellable'] as int? ?? 0,
    checkoutOrders: [
      for (final item in json['checkoutOrders'] as List? ?? const [])
        CheckoutItem.fromJson(item as Map<String, dynamic>),
    ],
    cancelledBy: json['cancelledBy'] as String?,
    cancelReason: json['cancelReason'] as String?,
    cancelNote: json['cancelNote'] as String?,
    arriveAround: _date(json['arriveAround']),
    arrivalSavesLeft: json['arrivalSavesLeft'] as int? ?? 0,
    pickupCode: json['pickupCode'] as String?,
    sameQrItems: [
      for (final item in json['sameQrOrders'] as List? ?? const [])
        QrItem.fromJson(item as Map<String, dynamic>),
    ],
    paymentMethod: json['paymentMethod'] as String?,
    paymentStatus: json['paymentStatus'] as String?,
    paymentFailure: json['paymentFailure'] as String?,
    refundedAt: _date(json['refundedAt']),
    cardBrand: json['cardBrand'] as String?,
    cardLast4: json['cardLast4'] as String?,
    listingId: json['listingId'] as String?,
    rating: json['rating'] as int?,
    rateUntil: _date(json['rateUntil']),
  );

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toLocal();

  final String id;
  final String itemName;
  final String stallName;
  final String? pickupAddress;
  final String? category;
  final String? imageThumbUrl;
  final int quantity;
  final double? unitPrice;
  final double totalPrice;
  final DateTime pickupStart;
  final DateTime pickupEnd;
  final String status;
  final DateTime? createdAt;
  final String? checkoutId;
  final DateTime? cancelledAt;
  // Sent with a single order only; null when it can't be cancelled.
  final DateTime? cancelUntil;
  final int otherCancellable;
  final List<CheckoutItem> checkoutOrders;
  final String? cancelledBy;
  final String? cancelReason;
  // Why SaveSpoon removed the listing, when it cancelled the order with it.
  final String? cancelNote;
  // When the customer said they'd arrive, inside the pickup window.
  final DateTime? arriveAround;
  // Sent with a single order only.
  final int arrivalSavesLeft;
  // One code per checkout per stall; the server sends it only while the order is open.
  final String? pickupCode;
  // Sent with a single order only: the other open items the same QR covers.
  final List<QrItem> sameQrItems;

  // Every item the QR covers, this one first.
  List<QrItem> get qrItems => [
    QrItem(itemName: itemName, quantity: quantity),
    ...sameQrItems,
  ];

  // `pay_at_pickup` or `card`; null for older orders.
  final String? paymentMethod;
  final String? paymentStatus;
  // Why a card payment failed: `declined`, `closed` or `timed_out`.
  final String? paymentFailure;
  // The paying card's brand ("visa") and last 4 digits, once paid.
  final String? cardBrand;
  final String? cardLast4;
  final DateTime? refundedAt;
  // The listing the order was for, to open its stall.
  final String? listingId;
  // The customer's stars for the stall, once rated.
  final int? rating;
  // Until when the stars can be given; null when never.
  final DateTime? rateUntil;

  // "Card Declined", "Payment Timed Out" or "Incomplete Payment".
  String get paymentFailureText => paymentFailureLabel(paymentFailure);

  // "Paid", "Pay at Pickup", "Refund Pending", "Refunded" or "Payment Failed".
  String get paymentLabelText => paymentLabel(paymentMethod, paymentStatus);

  // "Pay at Pickup" or "Paid · Visa •••• 4242".
  String get paymentLineText => paymentMethodLine(
    paymentMethod,
    paymentStatus,
    cardBrand: cardBrand,
    cardLast4: cardLast4,
  );

  bool get paidByCard => wasPaidByCard(paymentMethod, paymentStatus);

  // A card checkout the customer never paid for.
  bool get paymentFailed =>
      status == 'cancelled' &&
      (cancelledBy == 'system' || paymentStatus == 'payment_failed');

  bool get isOpen => status == 'pending' || status == 'confirmed';

  bool get cancelledByStall => status == 'cancelled' && cancelledBy == 'vendor';

  bool get cancelledBySaveSpoon =>
      status == 'cancelled' && cancelledBy == 'admin';

  // "Sold out", "Vendor closing early", or null for no reason.
  String? get stallReasonLabel => switch (cancelReason) {
    'sold_out' => 'Sold out',
    'closing_early' => 'Vendor closing early',
    _ => null,
  };

  bool canSetArrivalAt(DateTime now) => isOpen && pickupEnd.isAfter(now);

  bool showsPickupQrAt(DateTime now) =>
      pickupCode != null && isOpen && pickupEnd.isAfter(now);

  Order withArrival(DateTime? time, int savesLeft) => Order(
    id: id,
    itemName: itemName,
    stallName: stallName,
    quantity: quantity,
    totalPrice: totalPrice,
    pickupStart: pickupStart,
    pickupEnd: pickupEnd,
    status: status,
    unitPrice: unitPrice,
    createdAt: createdAt,
    checkoutId: checkoutId,
    cancelledAt: cancelledAt,
    cancelUntil: cancelUntil,
    otherCancellable: otherCancellable,
    checkoutOrders: checkoutOrders,
    pickupAddress: pickupAddress,
    category: category,
    imageThumbUrl: imageThumbUrl,
    cancelledBy: cancelledBy,
    cancelReason: cancelReason,
    cancelNote: cancelNote,
    arriveAround: time,
    arrivalSavesLeft: savesLeft,
    pickupCode: pickupCode,
    sameQrItems: sameQrItems,
    paymentMethod: paymentMethod,
    paymentStatus: paymentStatus,
    paymentFailure: paymentFailure,
    refundedAt: refundedAt,
    cardBrand: cardBrand,
    cardLast4: cardLast4,
    listingId: listingId,
    rating: rating,
    rateUntil: rateUntil,
  );

  Order withRating(int stars) => Order(
    id: id,
    itemName: itemName,
    stallName: stallName,
    quantity: quantity,
    totalPrice: totalPrice,
    pickupStart: pickupStart,
    pickupEnd: pickupEnd,
    status: status,
    unitPrice: unitPrice,
    createdAt: createdAt,
    checkoutId: checkoutId,
    cancelledAt: cancelledAt,
    cancelUntil: cancelUntil,
    otherCancellable: otherCancellable,
    checkoutOrders: checkoutOrders,
    pickupAddress: pickupAddress,
    category: category,
    imageThumbUrl: imageThumbUrl,
    cancelledBy: cancelledBy,
    cancelReason: cancelReason,
    cancelNote: cancelNote,
    arriveAround: arriveAround,
    arrivalSavesLeft: arrivalSavesLeft,
    pickupCode: pickupCode,
    sameQrItems: sameQrItems,
    paymentMethod: paymentMethod,
    paymentStatus: paymentStatus,
    paymentFailure: paymentFailure,
    refundedAt: refundedAt,
    cardBrand: cardBrand,
    cardLast4: cardLast4,
    listingId: listingId,
    rating: stars,
    rateUntil: rateUntil,
  );

  bool canCancelAt(DateTime now) {
    final until = cancelUntil;
    return isOpen && until != null && now.isBefore(until);
  }

  // Shown while pickup is running and cancelling has closed; finished and
  // ended orders show nothing.
  String? cancelClosedReason(DateTime now) {
    if (!isOpen || canCancelAt(now) || !pickupEnd.isAfter(now)) return null;
    return 'Pickup has started, so this order can no longer be cancelled.';
  }

  // A pending or confirmed order whose pickup window has passed shows as
  // Pickup Ended until vendors can mark orders collected.
  OrderStage stageAt(DateTime now) {
    switch (status) {
      case 'completed':
        return OrderStage.completed;
      case 'cancelled':
        return paymentFailed ? OrderStage.paymentFailed : OrderStage.cancelled;
    }
    if (!pickupEnd.isAfter(now)) return OrderStage.pickupEnded;
    return status == 'confirmed' ? OrderStage.confirmed : OrderStage.pending;
  }
}
