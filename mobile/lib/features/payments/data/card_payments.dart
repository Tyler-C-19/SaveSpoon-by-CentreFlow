import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/network/api_client.dart';
import '../../orders/domain/order.dart';
import '../domain/payment.dart';
import 'card_sheet.dart';
import 'payment_repository.dart';
import 'stripe_card_image.dart';

enum CardPaymentOutcome { paid, cancelled, failed, stillConfirming }

class CardPaymentResult {
  const CardPaymentResult(
    this.outcome, {
    this.orders = const [],
    this.message,
    this.tryAgain = false,
    this.held = false,
    this.declined = false,
    this.byCustomer = false,
    this.serverDown = false,
    this.refunded = false,
  });

  final CardPaymentOutcome outcome;
  // The placed orders, once paid.
  final List<Order> orders;
  // Shown to the customer when it isn't paid.
  final String? message;
  // The customer tapped Try Again on Payment Failed after the order's hold ran
  // out, so the order dialog opens again. While it is still held, Try Again
  // reopens the sheet for the same order.
  final bool tryAgain;
  // Not paid, but the orders are still held (the sheet was closed or the
  // card refused), so the same payment can be tried again. The
  // caller calls [CardPayments.release] if the customer gives up.
  final bool held;
  // A card was refused in the sheet.
  final bool declined;
  // The customer tapped Cancel Payment: not a failed try.
  final bool byCustomer;
  // SaveSpoon couldn't be reached when Pay was tapped, so nothing was
  // charged: not a failed try either.
  final bool serverDown;
  // Paid, but the order could no longer go ahead, so the money goes back.
  final bool refunded;
}

const String serverDownCancelled =
    "We can't reach SaveSpoon right now, so the payment was cancelled before "
    'your card was charged.';

const String paymentCancelledMessage =
    'Payment cancelled, so nothing was ordered.';
const String paymentStillConfirming =
    "Your payment is still being confirmed. Check My Orders in a minute; "
    "you'll be told when the stall confirms.";
const String paymentRefundedMessage =
    "This food is no longer available, so nothing was ordered. Your payment "
    'will be refunded to your card.';
const String paymentFailedMessage =
    "The payment didn't go through, so nothing was ordered.";

// Where the customer's last payment method is kept on this phone, so the next
// checkout starts on it. Tests use [MemoryMethodStore].
// The default method from My Profile > Payment is kept beside it.
abstract class MethodStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<String?> readDefault();
  Future<void> writeDefault(String value);
}

class MemoryMethodStore implements MethodStore {
  MemoryMethodStore([this._value, this._default]);

  String? _value;
  String? _default;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async => _value = value;

  @override
  Future<String?> readDefault() async => _default;

  @override
  Future<void> writeDefault(String value) async => _default = value;
}

class SecureMethodStore implements MethodStore {
  const SecureMethodStore();

  static const _key = 'last_payment_method';
  static const _defaultKey = 'default_payment_method';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      // Only a convenience; Pay at Pickup is the fallback.
    }
  }

  @override
  Future<String?> read() => _read(_key);

  @override
  Future<void> write(String value) => _write(_key, value);

  @override
  Future<String?> readDefault() => _read(_defaultKey);

  @override
  Future<void> writeDefault(String value) => _write(_defaultKey, value);
}

const String cardNotSavedMessage = "The card wasn't saved. Please try again.";

class CardSetupFailed implements Exception {
  const CardSetupFailed(this.message);

  final String message;

  @override
  String toString() => message;
}

// Card checkout in the app: Stripe's sheet, then the server's word
// that the orders are paid. The Order Placed page only opens once the server
// says so, asking for up to [waitFor].
class CardPayments {
  CardPayments({
    required this.sheet,
    required this.repository,
    MethodStore? store,
    this.waitFor = const Duration(seconds: 12),
    this.askEvery = const Duration(seconds: 1),
  }) : _store = store ?? MemoryMethodStore();

  final CardSheet sheet;
  final PaymentRepository repository;
  final Duration waitFor;
  final Duration askEvery;
  final MethodStore _store;

  PaymentMethod _last = PaymentMethod.payAtPickup;
  DefaultMethod _default = DefaultMethod.lastUsed;

  // The saved cards as last loaded, so My Profile and the Payment page show
  // them at once on the next visit while they refresh.
  List<SavedCard>? savedCards;
  int _account = 0;

  // On log-out, so the next customer on this phone never sees them, even if a
  // reply is still on its way.
  void forgetCards() {
    _account++;
    savedCards = null;
  }

  // Loads the saved cards and keeps them in [savedCards].
  Future<List<SavedCard>> loadCards() async {
    final account = _account;
    final cards = await repository.cards();
    if (account == _account) savedCards = cards;
    return cards;
  }

  // The method the customer used last on this phone.
  PaymentMethod get lastMethod => _last;

  // Chosen in My Profile > Payment.
  DefaultMethod get defaultMethod => _default;

  // What checkout starts on: the default, or the last method for Last used.
  PaymentMethod get startMethod => switch (_default) {
    DefaultMethod.lastUsed => _last,
    DefaultMethod.payAtPickup => PaymentMethod.payAtPickup,
    DefaultMethod.card => PaymentMethod.card,
  };

  Future<void> load() async {
    _last = paymentMethodFrom(await _store.read());
    _default = DefaultMethod.from(await _store.readDefault());
  }

  Future<void> setDefault(DefaultMethod method) async {
    _default = method;
    await _store.writeDefault(method.value);
  }

  // Adds a card through the sheet's setup mode: true once Stripe saved it,
  // false if the customer closed the sheet. Throws an [ApiException] when
  // the server can't start it, and [CardSetupFailed] for Stripe's errors.
  Future<bool> addCard() async {
    final setup = await repository.startCardSetup();
    CardSheetResult shown;
    try {
      shown = await sheet.presentSetup(setup);
    } catch (_) {
      shown = const CardSheetResult(CardSheetOutcome.failed);
    }
    return switch (shown.outcome) {
      CardSheetOutcome.completed => true,
      CardSheetOutcome.cancelled => false,
      CardSheetOutcome.failed => throw CardSetupFailed(
        shown.message ?? cardNotSavedMessage,
      ),
    };
  }

  Future<void> remember(PaymentMethod method) async {
    _last = method;
    await _store.write(method.value);
  }

  // [onSheetClosed] runs as soon as the customer has paid in the sheet, so the
  // app can show that it is confirming instead of looking frozen. When the
  // sheet closes unpaid the orders stay held (Try Again pays for the same order
  // instead of making a second one), so the caller either calls this again or
  // calls [release].
  // Once a card is chosen, [onCardChosen] shows it with the app's own Pay
  // button and answers true (Pay), false (Change Card: the sheet opens to pick
  // another) or null (Cancel). Nothing is charged before Pay, so closing the
  // sheet by tapping outside never pays. Without it the card is charged at
  // once.
  Future<CardPaymentResult> pay(
    PaymentStart start, {
    Future<bool?> Function(ChosenCard card)? onCardChosen,
    void Function()? onSheetClosed,
  }) async {
    CardSheetResult shown;
    var pick = false;
    // The saved cards, to know the chosen card's brand, loaded
    // while the sheet sets up.
    final cards = savedCards != null || onCardChosen == null
        ? Future<List<SavedCard>?>.value(savedCards)
        : loadCards().then<List<SavedCard>?>(
            (found) => found,
            onError: (Object _) => null,
          );
    while (true) {
      try {
        shown = await sheet.present(start, pick: pick);
      } catch (_) {
        // Every way out of the sheet cancels an unpaid payment.
        shown = const CardSheetResult(CardSheetOutcome.failed);
      }
      if (shown.outcome != CardSheetOutcome.completed) break;
      final choose = onCardChosen;
      final chosen = choose == null
          ? null
          : await _withBrand(
              shown.card ?? const ChosenCard(label: 'Card'),
              cards,
            );
      final decision = choose == null ? true : await choose(chosen!);
      // A brand Stripe refuses is never charged: back to the
      // sheet for another card. The Pay panel doesn't offer Pay for it.
      if (decision == true && cardBrandRefused(chosen?.brand)) {
        pick = true;
        continue;
      }
      if (decision == null) {
        // Cancel Payment: nothing to check with the server, the food stays
        // held until the caller lets it go.
        return const CardPaymentResult(
          CardPaymentOutcome.cancelled,
          message: paymentCancelledMessage,
          held: true,
          byCustomer: true,
        );
      }
      if (!decision) {
        pick = true;
        continue;
      }
      // If SaveSpoon can't be reached, the payment is
      // cancelled before the card is charged, so it never waits on a payment
      // the server can't confirm.
      try {
        final now = await repository.status(start.intentId);
        if (now.paid) {
          return CardPaymentResult(CardPaymentOutcome.paid, orders: now.orders);
        }
      } on ApiException catch (e) {
        final status = e.statusCode;
        if (status == null || status >= 500) {
          return const CardPaymentResult(
            CardPaymentOutcome.cancelled,
            message: serverDownCancelled,
            held: true,
            serverDown: true,
          );
        }
      }
      try {
        shown = await sheet.confirm();
      } catch (_) {
        shown = const CardSheetResult(CardSheetOutcome.failed);
      }
      break;
    }
    if (shown.outcome == CardSheetOutcome.completed) {
      onSheetClosed?.call();
      return _waitForPaid(start);
    }
    final cancelled = shown.outcome == CardSheetOutcome.cancelled;
    // Paid after all (the sheet closed as Stripe finished): nothing to retry.
    try {
      final now = await repository.status(start.intentId);
      if (now.paid) {
        return CardPaymentResult(CardPaymentOutcome.paid, orders: now.orders);
      }
      if (!now.waiting) {
        return const CardPaymentResult(
          CardPaymentOutcome.failed,
          message: paymentFailedMessage,
        );
      }
    } on ApiException {
      // Treated as still held; [release] settles it either way.
    }
    return CardPaymentResult(
      cancelled ? CardPaymentOutcome.cancelled : CardPaymentOutcome.failed,
      message: cancelled
          ? paymentCancelledMessage
          : shown.message ?? paymentFailedMessage,
      held: true,
      // Stripe's own message means the card was refused.
      declined: !cancelled && shown.message != null,
    );
  }

  // The customer gave up on a held payment: the server cancels the orders and
  // returns the stock. Paid if Stripe took the payment meanwhile.
  Future<CardPaymentResult> release(
    PaymentStart start, {
    bool declined = false,
  }) => _stop(
    start,
    paymentCancelledMessage,
    CardPaymentOutcome.cancelled,
    declined: declined,
  );

  Future<ChosenCard> _withBrand(
    ChosenCard card,
    Future<List<SavedCard>?> cards,
  ) async {
    final named = card.labelBrand;
    if (named != null) return card.withBrand(named);
    final last4 = card.last4;
    if (last4 == null) return card;
    List<SavedCard>? known;
    try {
      known = await cards.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      known = savedCards;
    }
    for (final saved in known ?? const <SavedCard>[]) {
      if (saved.last4 == last4) return card.withBrand(saved.brand);
    }
    // Not saved (typed in fresh, or remembered by Stripe on this phone):
    // read the brand from the shape of Stripe's picture.
    final read = await brandFromStripeImage(card.image);
    if (read != null) return card.withBrand(read);
    // The list may be from before this card was saved.
    try {
      final fresh = await loadCards().timeout(const Duration(seconds: 2));
      for (final saved in fresh) {
        if (saved.last4 == last4) return card.withBrand(saved.brand);
      }
    } on Object {
      // The plain card icon it is.
    }
    return card;
  }

  Future<CardPaymentResult> _waitForPaid(PaymentStart start) async {
    final deadline = DateTime.now().add(waitFor);
    var unreachable = 0;
    while (true) {
      try {
        final outcome = await repository.status(start.intentId);
        if (outcome.paid) {
          return CardPaymentResult(
            CardPaymentOutcome.paid,
            orders: outcome.orders,
          );
        }
        if (outcome.orders.any((order) => order.cancelledBySaveSpoon)) {
          return const CardPaymentResult(
            CardPaymentOutcome.failed,
            message: paymentRefundedMessage,
            refunded: true,
          );
        }
        if (!outcome.waiting) {
          return const CardPaymentResult(
            CardPaymentOutcome.failed,
            message: paymentFailedMessage,
          );
        }
      } on ApiException catch (e) {
        // Asked again below until the time is up, or three times in a row
        // when the server can't be reached at all.
        if (e.statusCode == null && ++unreachable >= 3) {
          return const CardPaymentResult(
            CardPaymentOutcome.stillConfirming,
            message: paymentStillConfirming,
          );
        }
      }
      if (!DateTime.now().isBefore(deadline)) {
        return const CardPaymentResult(
          CardPaymentOutcome.stillConfirming,
          message: paymentStillConfirming,
        );
      }
      await Future<void>.delayed(askEvery);
    }
  }

  // Closed without paying: the server cancels the orders and returns stock.
  Future<CardPaymentResult> _stop(
    PaymentStart start,
    String message,
    CardPaymentOutcome outcome, {
    bool declined = false,
  }) async {
    try {
      final after = await repository.cancel(start.intentId, declined: declined);
      if (after.paid) {
        return CardPaymentResult(CardPaymentOutcome.paid, orders: after.orders);
      }
    } on ApiException {
      // The server cancels it after 15 minutes anyway.
    }
    return CardPaymentResult(outcome, message: message);
  }
}
