import '../../orders/domain/order.dart';
import '../../payments/domain/payment.dart';

enum VendorOrderTab {
  all('All'),
  upcoming('Upcoming'),
  history('History');

  const VendorOrderTab(this.label);

  final String label;
}

enum VendorCancelReason {
  soldOut('sold_out', 'Sold Out'),
  closingEarly('closing_early', 'Stall Closing Early'),
  other('other', 'Other');

  const VendorCancelReason(this.value, this.label);

  final String value;
  final String label;
}

// How a customer's cancel reason reads to the stall.
const Map<String, String> customerReasonText = {
  'changed_mind': 'Changed their mind',
  'ordered_by_mistake': 'Ordered by mistake',
  'cannot_make_pickup': "Can't make the pickup time",
  'other': 'Other',
};

const Map<String, String> stallReasonText = {
  'sold_out': 'Sold out',
  'closing_early': 'Stall closing early',
  'other': 'Other',
};

// One order as the stall sees it.
class VendorOrder {
  const VendorOrder({
    required this.id,
    required this.ref,
    required this.itemName,
    required this.quantity,
    required this.totalPrice,
    required this.pickupStart,
    required this.pickupEnd,
    required this.status,
    this.listingId,
    this.checkoutId,
    this.category,
    this.imageThumbUrl,
    this.unitPrice,
    this.createdAt,
    this.confirmedAt,
    this.cancelledAt,
    this.cancelledBy,
    this.cancelReason,
    this.cancelNote,
    this.arriveAround,
    this.canConfirm = false,
    this.canCancel = false,
    this.otherOpenForItem = 0,
    this.paymentMethod,
    this.paymentStatus,
  });

  factory VendorOrder.fromJson(Map<String, dynamic> json) => VendorOrder(
    id: json['_id'] as String,
    ref: json['ref'] as String? ?? '',
    listingId: json['listing'] as String?,
    checkoutId: json['checkoutId'] as String?,
    itemName: json['itemName'] as String,
    category: json['category'] as String?,
    imageThumbUrl: json['imageThumbUrl'] as String?,
    quantity: json['quantity'] as int,
    unitPrice: (json['unitPrice'] as num?)?.toDouble(),
    totalPrice: (json['totalPrice'] as num).toDouble(),
    pickupStart: DateTime.parse(json['pickupStart'] as String).toLocal(),
    pickupEnd: DateTime.parse(json['pickupEnd'] as String).toLocal(),
    status: json['status'] as String,
    createdAt: _date(json['createdAt']),
    confirmedAt: _date(json['confirmedAt']),
    cancelledAt: _date(json['cancelledAt']),
    cancelledBy: json['cancelledBy'] as String?,
    cancelReason: json['cancelReason'] as String?,
    cancelNote: json['cancelNote'] as String?,
    arriveAround: _date(json['arriveAround']),
    canConfirm: json['canConfirm'] as bool? ?? false,
    canCancel: json['canCancel'] as bool? ?? false,
    otherOpenForItem: json['otherOpenForItem'] as int? ?? 0,
    paymentMethod: json['paymentMethod'] as String?,
    paymentStatus: json['paymentStatus'] as String?,
  );

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toLocal();

  final String id;
  final String ref;
  final String? listingId;
  final String? checkoutId;
  final String itemName;
  final String? category;
  final String? imageThumbUrl;
  final int quantity;
  final double? unitPrice;
  final double totalPrice;
  final DateTime pickupStart;
  final DateTime pickupEnd;
  final String status;
  final DateTime? createdAt;
  final DateTime? confirmedAt;
  final DateTime? cancelledAt;
  final String? cancelledBy;
  final String? cancelReason;
  // Why SaveSpoon removed the listing, when it cancelled the order with it.
  final String? cancelNote;
  final DateTime? arriveAround;
  final bool canConfirm;
  final bool canCancel;
  // Other open orders for this item in the same pickup round.
  final int otherOpenForItem;
  // `pay_at_pickup` or `card`; null for older orders.
  final String? paymentMethod;
  final String? paymentStatus;

  String get paymentLabelText => paymentLabel(paymentMethod, paymentStatus);

  bool get paidByCard => wasPaidByCard(paymentMethod, paymentStatus);

  bool get isOpen => status == 'pending' || status == 'confirmed';

  bool get cancelledByStall => cancelledBy == 'vendor';

  bool get cancelledBySaveSpoon => cancelledBy == 'admin';

  bool isActiveAt(DateTime now) => isOpen && pickupEnd.isAfter(now);

  bool canConfirmAt(DateTime now) =>
      canConfirm && status == 'pending' && pickupEnd.isAfter(now);

  bool canCancelAt(DateTime now) => canCancel && isActiveAt(now);

  // Mark Collected works on any open order, even once its pickup
  // has ended (the dialog then warns).
  bool get canCollect => isOpen;

  OrderStage stageAt(DateTime now) {
    switch (status) {
      case 'completed':
        return OrderStage.completed;
      case 'cancelled':
        return OrderStage.cancelled;
    }
    if (!pickupEnd.isAfter(now)) return OrderStage.pickupEnded;
    return status == 'confirmed' ? OrderStage.confirmed : OrderStage.pending;
  }

  // "Reason: Changed their mind", "Sold out", or null when none was given.
  String? reasonText() {
    final reason = cancelReason;
    if (status != 'cancelled' || reason == null) return null;
    if (cancelledBySaveSpoon) return cancelNote;
    return cancelledByStall
        ? stallReasonText[reason]
        : customerReasonText[reason];
  }
}
