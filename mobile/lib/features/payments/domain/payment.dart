// Payment methods and statuses. Every stall takes Pay at Pickup;
// card is the stall's choice and is paid in the app through Stripe.
enum PaymentMethod {
  payAtPickup('pay_at_pickup', 'Pay at Pickup'),
  card('card', 'Card Payment');

  const PaymentMethod(this.value, this.label);

  final String value;
  final String label;
}

// Which method checkout starts on, chosen in My Profile > Payment. Last used is
// the default: the method paid with last time.
enum DefaultMethod {
  lastUsed('last_used', 'Last used'),
  payAtPickup('pay_at_pickup', 'Pay at Pickup'),
  card('card', 'Card Payment');

  const DefaultMethod(this.value, this.label);

  final String value;
  final String label;

  static DefaultMethod from(String? value) => DefaultMethod.values.firstWhere(
    (method) => method.value == value,
    orElse: () => DefaultMethod.lastUsed,
  );
}

// A card saved in Stripe for this customer. SaveSpoon only ever sees the
// brand, last 4 digits and expiry.
class SavedCard {
  const SavedCard({
    required this.id,
    required this.brand,
    required this.last4,
    this.expMonth,
    this.expYear,
  });

  factory SavedCard.fromJson(Map<String, dynamic> json) => SavedCard(
    id: json['id'] as String,
    brand: json['brand'] as String? ?? 'card',
    last4: json['last4'] as String? ?? '',
    expMonth: json['expMonth'] as int?,
    expYear: json['expYear'] as int?,
  );

  final String id;
  final String brand;
  final String last4;
  final int? expMonth;
  final int? expYear;

  // "Visa •••• 4242".
  String get title => '${brandLabel(brand)} •••• $last4';

  // "Expires 12/34".
  String? get expiry {
    final month = expMonth;
    final year = expYear;
    if (month == null || year == null) return null;
    final yy = (year % 100).toString().padLeft(2, '0');
    return 'Expires ${month.toString().padLeft(2, '0')}/$yy';
  }
}

// The card brands SaveSpoon's Stripe account takes; only these three are
// accepted (in test mode, American Express, Discover, JCB and Diners Club come
// back "Your card is not supported").
const Set<String> acceptedCardBrands = {'visa', 'mastercard', 'unionpay'};

// A card the app knows Stripe would refuse. An unknown brand (null) isn't
// refused here; Stripe itself still declines it if it isn't one of the three.
bool cardBrandRefused(String? brand) =>
    brand != null && brand != 'card' && !acceptedCardBrands.contains(brand);

const String cardBrandRefusedText =
    'SaveSpoon only takes Visa, Mastercard and UnionPay cards. Tap Change to '
    'use another card.';

String brandLabel(String brand) => switch (brand) {
  'visa' => 'Visa',
  'mastercard' => 'Mastercard',
  'amex' => 'American Express',
  'discover' => 'Discover',
  'jcb' => 'JCB',
  'unionpay' => 'UnionPay',
  'diners' => 'Diners Club',
  _ => 'Card',
};

// What the server answers to start adding a card: a SetupIntent for the
// payment sheet's setup mode.
class CardSetup {
  const CardSetup({
    required this.setupIntentId,
    required this.clientSecret,
    required this.customerId,
    this.ephemeralKey,
  });

  factory CardSetup.fromJson(Map<String, dynamic> json) => CardSetup(
    setupIntentId: json['setupIntentId'] as String,
    clientSecret: json['clientSecret'] as String,
    customerId: json['customerId'] as String,
    ephemeralKey: json['ephemeralKey'] as String?,
  );

  final String setupIntentId;
  final String clientSecret;
  final String customerId;
  final String? ephemeralKey;
}

// How long the server holds the food for a card payment (its 15 minutes).
const Duration paymentHoldTime = Duration(minutes: 15);

// Stripe's smallest charge in ringgit.
const double minCardTotal = 2;

const String cardMinimumNote = 'Card payments start from RM 2.00.';

const String noPaymentTaken =
    'No payment was taken, as this order was pay at pickup.';

// How an order's payment reads on order screens: "Paid", "Pay at Pickup",
// "Refund Pending", "Refunded" or "Payment Failed". Older orders have neither
// field and count as Pay at Pickup.
String paymentLabel(String? method, String? status) {
  if (method != PaymentMethod.card.value) {
    return PaymentMethod.payAtPickup.label;
  }
  return switch (status) {
    'refund_pending' => 'Refund Pending',
    'refunded' => 'Refunded',
    'payment_failed' => 'Payment Failed',
    'awaiting_payment' => 'Awaiting Payment',
    _ => 'Paid',
  };
}

// The paying card, "Visa •••• 4242", or "Card Payment" when
// the server doesn't know it (older orders, or Stripe didn't say).
String cardLabel(String? brand, String? last4) => last4 == null || last4.isEmpty
    ? PaymentMethod.card.label
    : '${brandLabel(brand ?? 'card')} •••• $last4';

// The payment line: "Pay at Pickup", or "Paid · Visa •••• 4242" / "Refunded ·
// Card Payment". A failed payment reads only the method, as the card says why
// elsewhere.
String paymentMethodLine(
  String? method,
  String? status, {
  String? cardBrand,
  String? cardLast4,
}) {
  if (method != PaymentMethod.card.value) {
    return PaymentMethod.payAtPickup.label;
  }
  final card = cardLabel(cardBrand, cardLast4);
  if (status == 'payment_failed') return card;
  return '${paymentLabel(method, status)} · $card';
}

// What happened to a card payment that failed, from the server's
// `paymentFailure`. Closed and older failed orders (with none) read as
// Incomplete Payment.
String paymentFailureLabel(String? failure) => switch (failure) {
  'declined' => 'Card Declined',
  'timed_out' => 'Payment Timed Out',
  _ => 'Incomplete Payment',
};

const String paymentFailedNote =
    "The order didn't go through and your card wasn't charged.";

PaymentMethod paymentMethodFrom(String? value) =>
    value == PaymentMethod.card.value
    ? PaymentMethod.card
    : PaymentMethod.payAtPickup;

// A card order that was paid, whether or not it has been refunded since.
bool wasPaidByCard(String? method, String? status) =>
    method == PaymentMethod.card.value &&
    const ['paid', 'refund_pending', 'refunded'].contains(status);

// "RM 9.00 will be refunded to your card."
String refundSentence(double amount) =>
    'RM ${amount.toStringAsFixed(2)} will be refunded to your card.';

// What the server answers about a card payment the app started.
class PaymentStart {
  const PaymentStart({
    required this.intentId,
    required this.clientSecret,
    required this.amount,
    this.expiresAt,
    this.customerId,
    this.ephemeralKey,
  });

  factory PaymentStart.fromJson(Map<String, dynamic> json) => PaymentStart(
    intentId: json['intentId'] as String,
    clientSecret: json['clientSecret'] as String,
    amount: (json['amount'] as num).toDouble(),
    expiresAt: json['expiresAt'] == null
        ? null
        : DateTime.parse(json['expiresAt'] as String).toLocal(),
    customerId: json['customerId'] as String?,
    ephemeralKey: json['ephemeralKey'] as String?,
  );

  final String intentId;
  final String clientSecret;
  final double amount;
  final DateTime? expiresAt;
  // The customer's Stripe customer and a short-lived key, so the sheet shows
  // and saves their cards. Null when the server couldn't set them up.
  final String? customerId;
  final String? ephemeralKey;
}
