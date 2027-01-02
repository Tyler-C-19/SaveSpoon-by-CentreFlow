import 'package:flutter/material.dart';

import '../../orders/domain/order.dart';
import '../data/card_payments.dart';
import '../domain/payment.dart';
import 'pages/payment_processing_page.dart';

// How many times one order's payment can be tried: after
// the third failed try the food is let go and the customer orders again.
const int maxPaymentTries = 3;

// Pays for orders the server just placed as awaiting payment. [processing] is
// the processing screen the caller opened the moment Pay Now was tapped (so
// nothing looks frozen while the order is made and the sheet opens); without it
// one opens here. Its timeline runs until the server says paid. Once paid,
// [onPaid] opens Order Placed under it and it fades away. A payment that
// doesn't go through shows in the same timeline. While the food is still held,
// Try Again there opens the sheet again for the same order (not a second one),
// three tries in all; Back lets the food go. Cancel Payment offers only Back. Once the hold has run out or the
// tries are used up, Try Again comes back as [CardPaymentResult.tryAgain] so
// the caller opens the order dialog again. The caller handles still-confirming.
Future<CardPaymentResult> payByCard(
  BuildContext context,
  CardPayments payments,
  PaymentStart start, {
  required void Function(List<Order> orders) onPaid,
  ProcessingOverlay? processing,
  bool fromCart = false,
  // Long enough for each icon change to be seen; All Done hands over to
  // Order Placed quickly.
  Duration placedPause = const Duration(milliseconds: 600),
  Duration sentPause = const Duration(milliseconds: 1100),
  Duration minConfirming = const Duration(milliseconds: 1200),
}) async {
  final screen = processing ?? ProcessingOverlay.show(context);
  var tries = 0;
  while (true) {
    tries++;
    // Keeps the estimate if the server gave no time.
    if (start.expiresAt case final held?) screen.heldUntil = held;
    screen.amount = start.amount;
    // The screen is drawn before the sheet opens over it.
    await WidgetsBinding.instance.endOfFrame;
    DateTime? confirmingSince;
    final result = await payments.pay(
      start,
      // The chosen card waits for the app's own Pay button.
      onCardChosen: (card) async {
        if (!screen.isOpen) return null;
        final pay = await screen.askToPay(card);
        if (pay == true && screen.isOpen) {
          screen.step.value = ProcessingStep.charging;
        } else if (pay == false && screen.isOpen) {
          // The panel stays, greyed, under the sheet, instead of vanishing
          // and coming back abruptly.
          screen.picking.value = true;
        }
        return pay;
      },
      onSheetClosed: () {
        confirmingSince = DateTime.now();
        if (screen.isOpen) screen.step.value = ProcessingStep.confirming;
      },
    );
    if (!context.mounted) {
      await screen.close();
      if (result.held) {
        await payments.release(start, declined: result.declined);
      }
      return result;
    }
    switch (result.outcome) {
      case CardPaymentOutcome.paid:
        // Each step is seen even when the server says paid at once (otherwise
        // Stripe's closing sheet covers the timeline, which then goes straight
        // from paying to All Done).
        final since = confirmingSince;
        if (since != null) {
          final left = minConfirming - DateTime.now().difference(since);
          if (left > Duration.zero) await Future<void>.delayed(left);
        }
        // One step at a time, so the line runs from point to point.
        screen.step.value = ProcessingStep.sent;
        await Future<void>.delayed(sentPause);
        screen.step.value = ProcessingStep.placed;
        await Future<void>.delayed(placedPause);
        if (context.mounted) onPaid(result.orders);
        // Order Placed slides in under the screen before it fades.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await screen.close();
        return result;
      case CardPaymentOutcome.cancelled:
      case CardPaymentOutcome.failed:
        // The customer's own Cancel, or the server being away, isn't a
        // failed try.
        final notATry = result.byCustomer || result.serverDown;
        if (notATry) tries--;
        final expires = start.expiresAt;
        final left = maxPaymentTries - tries;
        final stillHeld =
            result.held &&
            (expires == null || DateTime.now().isBefore(expires));
        // Only a payment that failed offers Try Again: a cancel just goes
        // back.
        final canRetry = stillHeld && left > 0 && !notATry;
        final again = await screen.fail(
          ProcessingFailure(
            title: result.refunded
                ? orderNotPlacedTitle
                : notATry
                ? paymentCancelledTitle
                : 'Payment Failed',
            label: result.refunded
                ? paymentRefundedLabel
                : notATry
                ? paymentCancelledTitle
                : paymentFailureLabel(result.declined ? 'declined' : 'closed'),
            reason: result.serverDown
                ? serverDownCancelled
                : result.byCustomer
                ? customerCancelledReason
                : result.outcome == CardPaymentOutcome.cancelled
                ? sheetClosedReason
                : result.message ?? paymentFailedMessage,
            heldUntil: canRetry ? expires : null,
            triesLeft: canRetry ? left : null,
            canRetry: canRetry,
            offersRetry: !notATry && !result.refunded,
            refunded: result.refunded,
            outOfTries: !notATry && result.held && left <= 0,
            fromCart: fromCart,
          ),
        );
        if (again && canRetry && context.mounted) {
          // The same screen goes back to its first step and the sheet opens
          // over it again.
          screen.retry();
          continue;
        }
        await screen.close();
        if (result.held) {
          final after = await payments.release(
            start,
            declined: result.declined,
          );
          if (after.outcome == CardPaymentOutcome.paid) {
            if (context.mounted) onPaid(after.orders);
            return after;
          }
        }
        return CardPaymentResult(
          result.outcome,
          message: result.message,
          tryAgain: again,
        );
      case CardPaymentOutcome.stillConfirming:
        await screen.close();
        return result;
    }
  }
}

// A payment method the customer can use now: their default (or last one for
// Last used), unless card can't pay for this order.
PaymentMethod startingMethod(CardPayments? payments, {required bool cardOk}) {
  final last = payments?.startMethod ?? PaymentMethod.payAtPickup;
  return last == PaymentMethod.card && !cardOk
      ? PaymentMethod.payAtPickup
      : last;
}
