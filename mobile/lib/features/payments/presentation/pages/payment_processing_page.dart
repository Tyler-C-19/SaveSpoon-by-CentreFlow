import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/utils/money_format.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../../orders/presentation/widgets/order_text.dart';
import '../../../orders/presentation/pages/order_cancelled_page.dart'
    show CrossMarkPainter;
import '../../data/card_sheet.dart' show ChosenCard;
import '../../domain/payment.dart';
import '../widgets/card_brand_mark.dart';

// The steps the processing screen walks through: waiting for the payment sheet
// (shown the moment Pay Now is tapped, so nothing looks frozen while the order
// is made and the sheet opens), charging the card the customer chose (the sheet
// only picks the card), then confirming, sent (the order has reached the stall)
// and placed. One step at a time, so the line visibly runs from point to point.
// [failed]: the card payment didn't go through, shown on this same screen.
// [ready]: a card is chosen and the app's own Pay button waits, so nothing is
// charged until it is tapped.
enum ProcessingStep {
  paying,
  ready,
  charging,
  confirming,
  sent,
  placed,
  failed,
}

const List<String> processingStepLabels = [
  'Payment Received',
  'Sending Your Order',
  'Order Placed',
];

// The second step once it is done.
const String processingSentLabel = 'Order Sent';

// The first step's label while the customer is still paying.
const String processingPayingLabel = 'Secure Card Payment';

// While the app charges the card chosen in the sheet.
const String processingChargingLabel = 'Charging Your Card';

// While the chosen card waits for Pay.
const String processingReadyLabel = 'Ready to Pay';

// While the order is made and the secure payment set up, so the wait
// before the sheet says what is happening.
const String processingPreparingText = 'Getting the secure payment ready…';

const String sheetClosedReason = 'The payment screen was closed before paying.';

// Why a card payment didn't go through, shown in the timeline
// (Payment Failed is not a page of its own).
class ProcessingFailure {
  const ProcessingFailure({
    required this.label,
    required this.reason,
    this.heldUntil,
    this.triesLeft,
    this.outOfTries = false,
    this.fromCart = false,
    this.canRetry = false,
    this.title = 'Payment Failed',
    this.offersRetry = true,
    this.refunded = false,
  });

  // The first step's new name: "Card Declined" or "Incomplete Payment".
  final String label;
  // "The payment screen was closed before paying.", or Stripe's own words
  // such as "Your card was declined."
  final String reason;
  // Until when the food is held for another try; null when it isn't.
  final DateTime? heldUntil;
  // Tries left for this order (three in all).
  final int? triesLeft;
  // The last try failed: the food is let go and Try Again becomes Order
  // Again, which opens the order dialog for a new order.
  final bool outOfTries;
  final bool fromCart;
  // Try Again pays for the same order while it is held.
  final bool canRetry;
  // The heading: "Payment Failed", or "Payment Cancelled" when the customer
  // cancelled it themselves.
  final String title;
  // False after Cancel Payment or when SaveSpoon couldn't be reached: only
  // Back.
  final bool offersRetry;
  // Paid, then refunded because the order could no longer go ahead.
  final bool refunded;
}

// Cancel Payment on the Pay panel, worded so it doesn't read like a failure.
const String paymentCancelledTitle = 'Payment Cancelled';
const String orderNotPlacedTitle = 'Order Not Placed';
const String paymentRefundedLabel = 'Payment Refunded';
const String customerCancelledReason = 'You cancelled the payment.';

// The processing screen laid over the whole app, above every page
// and the nav bar. Order Placed opens under it and is already in place when it
// fades away, so nothing flashes in between, and it stays put while the Stripe
// sheet opens on top of it. Back does nothing while it works; once a payment
// has failed, Back means Back.
class ProcessingOverlay {
  ProcessingOverlay._(this._overlay);

  static const Duration fade = Duration(milliseconds: 250);

  // How many are showing. Order Placed starts its tick once this is back to
  // 0, so it plays in view.
  static final ValueNotifier<int> showing = ValueNotifier(0);

  // Completes once no processing screen is showing (at once if none is).
  static Future<void> whenGone() {
    if (showing.value == 0) return Future<void>.value();
    final done = Completer<void>();
    void check() {
      if (showing.value == 0 && !done.isCompleted) {
        showing.removeListener(check);
        done.complete();
      }
    }

    showing.addListener(check);
    return done.future;
  }

  // Opens it at once, at the first step.
  static ProcessingOverlay show(BuildContext context) {
    final overlay = ProcessingOverlay._(Overlay.of(context, rootOverlay: true));
    overlay._open();
    return overlay;
  }

  final OverlayState _overlay;
  final ValueNotifier<ProcessingStep> step = ValueNotifier(
    ProcessingStep.paying,
  );
  final ValueNotifier<ProcessingFailure?> failure = ValueNotifier(null);
  // The chosen card waiting for Pay.
  final ValueNotifier<ChosenCard?> card = ValueNotifier(null);
  // Stripe's sheet is open to pick another card.
  final ValueNotifier<bool> picking = ValueNotifier(false);
  final ValueNotifier<bool> _visible = ValueNotifier(false);
  double _amount = 0;
  late final OverlayEntry _entry;
  // Shown with the timeline from the start:
  // the server's own time replaces this estimate once the order is made.
  DateTime? _heldUntil = DateTime.now().add(paymentHoldTime);
  Completer<bool>? _choice;
  Completer<bool?>? _pay;
  bool _closed = false;

  bool get isOpen => !_closed;

  set heldUntil(DateTime? value) {
    _heldUntil = value;
    if (!_closed) _entry.markNeedsBuild();
  }

  set amount(double value) {
    _amount = value;
    if (!_closed) _entry.markNeedsBuild();
  }

  // Shows the chosen card with the app's Pay button and waits for
  // Pay (true), Change Card (false) or Cancel / Back (null).
  Future<bool?> askToPay(ChosenCard chosen) {
    _answerPay(null);
    final answer = Completer<bool?>();
    _pay = answer;
    card.value = chosen;
    picking.value = false;
    step.value = ProcessingStep.ready;
    return answer.future;
  }

  void _answerPay(bool? pay) {
    final answer = _pay;
    _pay = null;
    if (answer != null && !answer.isCompleted) answer.complete(pay);
  }

  // Shows the failure in the timeline and waits for Try Again (true) or
  // Back (false).
  Future<bool> fail(ProcessingFailure why) {
    _choose(false);
    final choice = Completer<bool>();
    _choice = choice;
    failure.value = why;
    step.value = ProcessingStep.failed;
    return choice.future;
  }

  // Back to the first step for another try on the same order.
  void retry() {
    failure.value = null;
    step.value = ProcessingStep.paying;
  }

  void _choose(bool again) {
    final choice = _choice;
    _choice = null;
    if (choice != null && !choice.isCompleted) choice.complete(again);
  }

  void _open() {
    Widget page() => PaymentProcessingPage(
      step: step,
      heldUntil: _heldUntil,
      failure: failure,
      onChoice: _choose,
      card: card,
      picking: picking,
      amount: _amount,
      onPay: _answerPay,
    );
    _entry = OverlayEntry(
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: _visible,
        builder: (context, visible, child) => AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: fade,
          child: child,
        ),
        // The app's router sends Back here first. While working nothing
        // happens; after a failure it is the Back button.
        child: Router.maybeOf(context) == null
            ? page()
            : BackButtonListener(
                onBackButtonPressed: () async {
                  if (failure.value != null) _choose(false);
                  // Back while the card waits for Pay is Cancel.
                  if (step.value == ProcessingStep.ready) _answerPay(null);
                  return true;
                },
                child: page(),
              ),
      ),
    );
    _overlay.insert(_entry);
    showing.value++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_closed) _visible.value = true;
    });
  }

  // Fades it away and removes it.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _choose(false);
    _answerPay(null);
    _visible.value = false;
    // The page under it starts animating as this fades.
    showing.value--;
    await Future<void>.delayed(fade + const Duration(milliseconds: 50));
    _entry.remove();
    _entry.dispose();
    _visible.dispose();
    step.dispose();
    failure.dispose();
    card.dispose();
    picking.dispose();
  }
}

// Shown from the moment Pay Now is tapped until Order Placed opens. Laid out
// like Order Placed: a green ring where Order Placed's tick appears, the same
// heading, then the timeline in a card, moving from the card payment through
// Sending your order to Order placed. When the payment doesn't go through, the
// ring turns into a red X, the first step says what happened, the note and
// tries left show under the timeline and Try Again / Back sit at the bottom,
// all on this screen. The caller moves [step] on.
class PaymentProcessingPage extends StatelessWidget {
  const PaymentProcessingPage({
    super.key,
    required this.step,
    this.heldUntil,
    this.failure,
    this.onChoice,
    this.card,
    this.picking,
    this.amount = 0,
    this.onPay,
  });

  final ValueNotifier<ProcessingStep> step;
  // When the server lets go of the food if the payment never arrives.
  final DateTime? heldUntil;
  final ValueListenable<ProcessingFailure?>? failure;
  // Try Again (true) or Back (false) after a failure.
  final ValueChanged<bool>? onChoice;
  // The chosen card and the total, with Pay (true), Change Card (false) and
  // Cancel (null).
  final ValueListenable<ChosenCard?>? card;
  // Greys the Pay panel while Stripe's sheet picks another card.
  final ValueListenable<bool>? picking;
  final double amount;
  final ValueChanged<bool?>? onPay;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // The order is being confirmed; there is nothing to go back to.
      canPop: false,
      child: Scaffold(
        key: const ValueKey('payment-processing'),
        body: SafeArea(
          child: ValueListenableBuilder<ProcessingStep>(
            valueListenable: step,
            builder: (context, now, _) =>
                ValueListenableBuilder<ProcessingFailure?>(
                  valueListenable:
                      failure ??
                      const AlwaysStoppedAnimation<ProcessingFailure?>(null),
                  builder: (context, failed, _) => _body(
                    context,
                    now,
                    now == ProcessingStep.failed ? failed : null,
                  ),
                ),
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    ProcessingStep now,
    ProcessingFailure? failed,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final placed = now == ProcessingStep.placed;
    final ready = now == ProcessingStep.ready;
    final chosen = ready ? card?.value : null;
    final held = heldUntil;
    final heading = failed != null
        ? failed.title
        : placed
        ? 'All Done!'
        : 'Placing Your Order';
    final subtitle =
        failed?.reason ??
        (placed
            ? 'Opening your order…'
            : now == ProcessingStep.paying
            ? processingPreparingText
            : ready
            ? 'Check the card, then tap Pay.'
            : 'This only takes a few seconds.');
    // Under the timeline: the hold while working (fading in and out), or what
    // the failure means. At large text it goes above the timeline, so what
    // the failure means shows without scrolling.
    final large = LargeText.isLarge(context);
    final note = FoldSwitcher(
      child: failed != null
          ? _FailureNote(key: const ValueKey('failed'), why: failed)
          : held != null && !placed && chosen == null
          ? Padding(
              key: const ValueKey('held'),
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                'Your food is held for you until '
                '${_time(context, held)}.',
                key: const ValueKey('payment-held-until'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            )
          : const SizedBox(key: ValueKey('not-held'), width: double.infinity),
    );
    return Column(
      children: [
        Expanded(
          child: ScrollEdgeFade(
            maskKey: const ValueKey('payment-failed-fade'),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                SizedBox(
                  height: LargeText.isCompact(context) ? 0 : AppSpacing.lg,
                ),
                // Where Order Placed's tick pops in once this fades away; a
                // red X when the payment failed.
                Center(
                  child: SizedBox.square(
                    dimension: 80,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: failed != null
                          ? const _FailMark(
                              key: ValueKey('payment-failed-mark'),
                            )
                          : _Ring(step: now),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Column(
                    key: ValueKey('$now'),
                    children: [
                      Text(
                        heading,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle,
                        key: failed == null
                            ? null
                            : const ValueKey('payment-failed-reason'),
                        textAlign: TextAlign.center,
                        // The same size as a failure's reason, so the
                        // screen keeps its height when it switches; grey
                        // unless a payment failed.
                        style:
                            failed == null ||
                                failed.title == paymentCancelledTitle
                            ? theme.textTheme.bodyLarge?.copyWith(
                                color: AppColors.textMuted,
                              )
                            : theme.textTheme.bodyLarge,
                      ),
                    ],
                  ),
                ),
                if (large) note,
                const SizedBox(height: AppSpacing.lg),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: ProcessingTimeline(
                    done: switch (now) {
                      ProcessingStep.paying ||
                      ProcessingStep.ready ||
                      ProcessingStep.charging ||
                      ProcessingStep.failed => 0,
                      ProcessingStep.confirming => 1,
                      ProcessingStep.sent => 2,
                      ProcessingStep.placed => 3,
                    },
                    firstLabel: switch (now) {
                      ProcessingStep.paying => processingPayingLabel,
                      ProcessingStep.ready => processingReadyLabel,
                      ProcessingStep.charging => processingChargingLabel,
                      _ => null,
                    },
                    failedLabel: failed?.label,
                  ),
                ),
                if (!large) note,
              ],
            ),
          ),
        ),
        // Pay with the chosen card, or Try Again and Back once it failed. They
        // fade in and out while the space grows or shrinks, instead of popping,
        // and scroll on their own if a small screen with large text can't fit
        // them.
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: ScrollEdgeFade(
            maskKey: const ValueKey('payment-buttons-fade'),
            child: SingleChildScrollView(
              // The buttons fold open from the bottom edge as they fade in,
              // and fold away the same way.
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
                switchInCurve: Curves.easeInOutCubic,
                switchOutCurve: Curves.easeInOutCubic,
                layoutBuilder: (current, previous) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...previous, ?current],
                ),
                transitionBuilder: (child, animation) => SizeTransition(
                  sizeFactor: animation,
                  alignment: Alignment.bottomCenter,
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: failed != null
                    ? KeyedSubtree(
                        key: const ValueKey('area-failed'),
                        child: _FailureButtons(why: failed, onChoice: onChoice),
                      )
                    : chosen != null
                    ? KeyedSubtree(
                        key: const ValueKey('area-pay'),
                        // Follows the chosen card itself, so a card picked with
                        // Change shows at once, as Stripe charges the new one.
                        child: ValueListenableBuilder<ChosenCard?>(
                          valueListenable:
                              card ??
                              AlwaysStoppedAnimation<ChosenCard?>(chosen),
                          builder: (context, now, _) =>
                              ValueListenableBuilder<bool>(
                                valueListenable:
                                    picking ??
                                    const AlwaysStoppedAnimation(false),
                                builder: (context, busy, _) => _PayPanel(
                                  card: now ?? chosen,
                                  amount: amount,
                                  onPay: onPay,
                                  busy: busy,
                                  heldUntil: held,
                                ),
                              ),
                        ),
                      )
                    : const SizedBox(
                        key: ValueKey('area-none'),
                        width: double.infinity,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _time(BuildContext context, DateTime time) => keepTimes(
  MaterialLocalizations.of(context)
      .formatTimeOfDay(TimeOfDay.fromDateTime(time)),
);

// The ring above the heading: it spins while the app works,
// with an icon for each step: a card while waiting for Pay, a paper plane
// while the order is sent, the stall once it has it, then a full ring and a
// tick as Order Placed takes over.
class _Ring extends StatelessWidget {
  const _Ring({required this.step});

  final ProcessingStep step;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placed = step == ProcessingStep.placed;
    // No spinner while the secure payment gets ready or the card
    // waits for Pay (it vanished before going round once).
    final still = step == ProcessingStep.paying || step == ProcessingStep.ready;
    final icon = switch (step) {
      ProcessingStep.paying || ProcessingStep.ready => Icons.credit_card,
      ProcessingStep.confirming => Icons.send_rounded,
      ProcessingStep.sent => Icons.storefront_rounded,
      _ => null,
    };
    return Stack(
      key: const ValueKey('processing-ring'),
      fit: StackFit.expand,
      children: [
        // Pale while it works; once placed, the solid green circle Order
        // Placed's tick is drawn on, so the tick takes over in place.
        AnimatedContainer(
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
          decoration: BoxDecoration(
            color: placed ? colors.primary : AppColors.primaryPale,
            shape: BoxShape.circle,
          ),
        ),
        AnimatedOpacity(
          opacity: still || placed ? 0 : 1,
          duration: const Duration(milliseconds: 350),
          child: CircularProgressIndicator(
            strokeWidth: 6,
            color: colors.primary,
          ),
        ),
        // Clipped inside the ring, so the paper plane flies in and out
        // without leaving the circle.
        Padding(
          padding: const EdgeInsets.all(6),
          child: ClipOval(
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 550),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  // The paper plane flies in from the lower left and out to the
                  // upper right.
                  if (child.key == const ValueKey(Icons.send_rounded)) {
                    return _Flight(animation: animation, child: child);
                  }
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.7, end: 1.0).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: icon == null
                    ? const SizedBox(key: ValueKey('no-icon'))
                    : icon == Icons.send_rounded
                    // Pointing to the top right; the glyph's weight sits left of
                    // its box, so it is nudged to look centred.
                    ? Transform.translate(
                        key: ValueKey(icon),
                        offset: const Offset(3, -3),
                        child: Transform.rotate(
                          angle: -0.785398,
                          child: Icon(icon, size: 34, color: colors.primary),
                        ),
                      )
                    : Icon(
                        icon,
                        key: ValueKey(icon),
                        size: 34,
                        color: colors.primary,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// Moves the paper plane in from the lower left as it appears and on to the
// upper right as it leaves, fading at both ends.
class _Flight extends StatelessWidget {
  const _Flight({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final away = 1 - animation.value;
      final leaving = animation.status == AnimationStatus.reverse;
      // Leaving: on towards the top right; arriving: from the bottom left.
      final offset = leaving
          ? Offset(away * 26, -away * 26)
          : Offset(-away * 26, away * 26);
      return Opacity(
        opacity: animation.value.clamp(0.0, 1.0),
        child: Transform.translate(offset: offset, child: child),
      );
    },
  );
}

// The chosen card with the app's own Pay button (Stripe's card list has no
// button, and tapping outside it would still pay): the brand's own logo, Change
// beside the card (the card itself can be tapped too), and a red outlined
// Cancel Payment. [busy] greys it while Stripe's sheet picks another card.
class _PayPanel extends StatefulWidget {
  const _PayPanel({
    required this.card,
    required this.amount,
    required this.onPay,
    this.busy = false,
    this.heldUntil,
  });

  final ChosenCard card;
  final double amount;
  final ValueChanged<bool?>? onPay;
  final bool busy;
  // Shown over the card, so it is never lost under the page's fade.
  final DateTime? heldUntil;

  @override
  State<_PayPanel> createState() => _PayPanelState();
}

class _PayPanelState extends State<_PayPanel> {
  bool _chosen = false;

  void _answer(bool? pay) {
    if (_chosen || widget.busy) return;
    setState(() => _chosen = true);
    widget.onPay?.call(pay);
  }

  @override
  void didUpdateWidget(_PayPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new card from Change Card, or the sheet closed again.
    if (!identical(oldWidget.card, widget.card) ||
        (oldWidget.busy && !widget.busy)) {
      _chosen = false;
    }
  }

  Widget _mark(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final brand = widget.card.brand;
    if (hasCardLogo(brand)) {
      return CardBrandMark(
        brand: brand,
        height: LargeText.icon(context, 28),
        tight: true,
      );
    }
    // A brand the app can't tell gets the plain card icon, so the logos are the
    // same everywhere, never Stripe's white picture.
    return Icon(
      Icons.credit_card,
      key: const ValueKey('card-pay-plain-mark'),
      color: colors.primary,
    );
  }

  // The logo and the digits, with Change beside them; at large text Change
  // goes under them, so the digits never break inside the number.
  Widget _cardRow(BuildContext context, String label, bool off) {
    final theme = Theme.of(context);
    final card = Row(
      children: [
        SizedBox(
          height: LargeText.icon(context, 32),
          child: Center(child: _mark(context)),
        ),
        SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
        Expanded(
          child: Text(
            label,
            key: const ValueKey('card-pay-label'),
            semanticsLabel: widget.card.label,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final change = TextButton(
      key: const ValueKey('card-change'),
      onPressed: off ? null : () => _answer(false),
      child: const Text('Change', textAlign: TextAlign.center),
    );
    if (LargeText.isLarge(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: card,
          ),
          Align(alignment: Alignment.centerRight, child: change),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: card),
        change,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final off = _chosen || widget.busy;
    final brand = widget.card.brand;
    final last4 = widget.card.last4;
    // The logo names the brand, so only the digits beside it; other brands
    // are named ("UnionPay •••• 0005").
    final label = last4 == null
        ? widget.card.label
        : hasCardLogo(brand)
        ? '••••\u00a0$last4'
        : brand != null && brand != 'card'
        ? '${brandLabel(brand)} ••••\u00a0$last4'
        : widget.card.label;
    // A brand Stripe refuses: no Pay, only Change or Cancel.
    final refused = cardBrandRefused(brand);
    return Padding(
      key: const ValueKey('card-pay-panel'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.heldUntil case final held?)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                'Your food is held for you until ${_time(context, held)}.',
                key: const ValueKey('payment-held-until'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('card-pay-card'),
              borderRadius: BorderRadius.circular(AppRadius.lg),
              onTap: off ? null : () => _answer(false),
              child: Ink(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.xs,
                  AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: KeyedSubtree(
                    key: ValueKey(widget.card.label),
                    child: _cardRow(context, label, off),
                  ),
                ),
              ),
            ),
          ),
          // Left aligned and small, under the card. It
          // opens and closes with a fade, so changing to an accepted card
          // doesn't make the buttons jump.
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SizeTransition(
                sizeFactor: animation,
                alignment: Alignment.topCenter,
                child: child,
              ),
            ),
            child: refused
                ? Padding(
                    key: const ValueKey('card-brand-refused-note'),
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.xs,
                      AppSpacing.xs,
                      AppSpacing.xs,
                      0,
                    ),
                    child: Text(
                      cardBrandRefusedText,
                      key: const ValueKey('card-brand-refused'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  )
                : const SizedBox(
                    key: ValueKey('card-brand-accepted'),
                    width: double.infinity,
                  ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            key: const ValueKey('card-pay'),
            label: 'Pay ${formatMoney(widget.amount)}',
            onPressed: off || refused ? null : () => _answer(true),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            key: const ValueKey('card-cancel'),
            // The same size as Pay.
            style: AppButtonStyles.danger(context).copyWith(
              minimumSize: const WidgetStatePropertyAll(Size.fromHeight(56)),
              textStyle: WidgetStatePropertyAll(
                theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            onPressed: off ? null : () => _answer(null),
            child: const Text('Cancel Payment', textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

// Payment Failed's red X, drawn in like Order Cancelled's.
class _FailMark extends StatefulWidget {
  const _FailMark({super.key});

  @override
  State<_FailMark> createState() => _FailMarkState();
}

class _FailMarkState extends State<_FailMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();
  late final Animation<double> _circle = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.55, curve: Curves.elasticOut),
  );
  late final Animation<double> _cross = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.45, 1, curve: Curves.easeOut),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ScaleTransition(
      scale: _circle,
      child: AnimatedBuilder(
        animation: _cross,
        builder: (context, _) => CustomPaint(
          size: const Size.square(80),
          painter: CrossMarkPainter(
            progress: _cross.value,
            circleColor: colors.error,
            crossColor: colors.onError,
          ),
        ),
      ),
    );
  }
}

// What a failed payment means for the order: still held (with the tries
// left on their own line), let go after three tries, or nothing
// was ordered.
class _FailureNote extends StatelessWidget {
  const _FailureNote({super.key, required this.why});

  final ProcessingFailure why;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: AppColors.textMuted);
    final cart = why.fromCart ? " Your cart hasn't changed." : '';
    final held = why.heldUntil;
    final note = why.refunded
        ? 'Refunds usually take 5-10 working days to show.$cart'
        : why.outOfTries
        ? 'Payment attempts exceeded, so your food is no longer held. You '
              'can order again to start a new payment.$cart'
        : held == null
        ? '$paymentFailedNote$cart'
        : "Your card wasn't charged. Your food is held for you until "
              '${_time(context, held)}.';
    final left = why.canRetry ? why.triesLeft : null;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            note,
            key: const ValueKey('payment-failed-note'),
            textAlign: TextAlign.center,
            style: muted,
          ),
          if (left != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              left == 1
                  ? 'You can try 1 more time.'
                  : 'You can try $left more times.',
              key: const ValueKey('payment-failed-tries'),
              textAlign: TextAlign.center,
              // The key retry fact: full-strength text.
              style: muted?.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FailureButtons extends StatefulWidget {
  const _FailureButtons({required this.why, required this.onChoice});

  final ProcessingFailure why;
  final ValueChanged<bool>? onChoice;

  @override
  State<_FailureButtons> createState() => _FailureButtonsState();
}

class _FailureButtonsState extends State<_FailureButtons> {
  bool _chosen = false;

  void _choose(bool again) {
    if (_chosen) return;
    setState(() => _chosen = true);
    widget.onChoice?.call(again);
  }

  @override
  void didUpdateWidget(_FailureButtons oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.why, widget.why)) _chosen = false;
  }

  @override
  Widget build(BuildContext context) {
    final why = widget.why;
    return Padding(
      key: const ValueKey('payment-failed'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Only after a payment that failed.
          if (why.offersRetry) ...[
            AppButton(
              key: const ValueKey('payment-failed-try-again'),
              label: why.outOfTries ? 'Order Again' : 'Try Again',
              onPressed: _chosen ? null : () => _choose(true),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          // Outlined beside a filled Try Again, the same pairing as Pay /
          // Cancel Payment, and when it is the only button.
          OutlinedButton(
            key: const ValueKey('payment-failed-back'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: _chosen ? null : () => _choose(false),
            // Just Back from Order Now.
            child: Text(why.fromCart ? 'Back to Cart' : 'Back'),
          ),
        ],
      ),
    );
  }
}

// Three steps joined by a line. [done] steps are ticked; the next one is
// working, with the line above it filling as it goes. [firstLabel] renames
// the first step while it works; [failedLabel] marks it failed.
class ProcessingTimeline extends StatelessWidget {
  const ProcessingTimeline({
    super.key,
    required this.done,
    this.firstLabel,
    this.failedLabel,
  });

  final int done;
  final String? firstLabel;
  final String? failedLabel;

  @override
  Widget build(BuildContext context) {
    final failed = failedLabel;
    return Column(
      children: [
        for (var i = 0; i < processingStepLabels.length; i++) ...[
          if (i > 0)
            _Connector(filled: failed == null && i <= done, working: i == done),
          _StepRow(
            // The line down to the next step starts beside a label on two
            // lines, so it never floats with a gap.
            lineBelow: i < processingStepLabels.length - 1
                ? failed == null && i + 1 <= done
                : null,
            label: i == 0 && failed != null
                ? failed
                : i == 0 && done == 0
                ? firstLabel ?? processingPayingLabel
                : i == 1 && failed == null && done > 1
                ? processingSentLabel
                : processingStepLabels[i],
            state: i == 0 && failed != null
                ? _StepState.failed
                : failed != null
                ? _StepState.waiting
                : i < done
                ? _StepState.done
                : i == done
                ? _StepState.working
                : _StepState.waiting,
          ),
        ],
      ],
    );
  }
}

enum _StepState { done, working, waiting, failed }

const double _dotBase = 28;

double _dot(BuildContext context) => LargeText.icon(context, _dotBase);

class _StepRow extends StatelessWidget {
  const _StepRow({required this.label, required this.state, this.lineBelow});

  final String label;
  final _StepState state;
  // Whether the line on to the next step is filled; null on the last step.
  final bool? lineBelow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final Widget dot = switch (state) {
      _StepState.done => Container(
        key: const ValueKey('step-done'),
        decoration: BoxDecoration(
          color: colors.primary,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.check,
          size: LargeText.icon(context, 18),
          color: colors.onPrimary,
        ),
      ),
      _StepState.working => Padding(
        key: const ValueKey('step-working'),
        padding: const EdgeInsets.all(3),
        child: CircularProgressIndicator(strokeWidth: 3, color: colors.primary),
      ),
      _StepState.waiting => Container(
        key: const ValueKey('step-waiting'),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: colors.outlineVariant, width: 2),
        ),
      ),
      _StepState.failed => Container(
        key: const ValueKey('step-failed'),
        decoration: BoxDecoration(color: colors.error, shape: BoxShape.circle),
        child: Icon(
          Icons.close,
          size: LargeText.icon(context, 18),
          color: colors.onError,
        ),
      ),
    };
    final size = _dot(context);
    final textStyle = theme.textTheme.titleMedium ?? const TextStyle();
    // The dot sits level with the label's first line.
    final firstLine = (TextPainter(
      text: TextSpan(text: 'A', style: textStyle),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout()).height;
    final below = lineBelow;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: size,
            child: Column(
              children: [
                SizedBox(
                  height: firstLine > size ? firstLine : size,
                  child: Center(
                    child: SizedBox.square(
                      dimension: size,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(scale: animation, child: child),
                        child: dot,
                      ),
                    ),
                  ),
                ),
                if (below != null)
                  Expanded(
                    child: Container(
                      width: 3,
                      color: below ? colors.primary : colors.outlineVariant,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.md)),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 250),
              style: (theme.textTheme.titleMedium ?? const TextStyle())
                  .copyWith(
                    color: switch (state) {
                      _StepState.waiting => AppColors.textMuted,
                      _StepState.failed => colors.error,
                      _ => colors.onSurface,
                    },
                    fontWeight: state == _StepState.waiting
                        ? FontWeight.w500
                        : FontWeight.w700,
                  ),
              child: Text(label),
            ),
          ),
        ],
      ),
    );
  }
}

// The line between two steps. It fills from the top once the step below it
// starts, so the timeline visibly moves on.
class _Connector extends StatelessWidget {
  const _Connector({required this.filled, required this.working});

  final bool filled;
  final bool working;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: _dot(context),
        height: 28,
        child: Center(
          child: Container(
            width: 3,
            decoration: BoxDecoration(
              color: colors.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
            alignment: Alignment.topCenter,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: filled ? 1 : 0),
              duration: Duration(milliseconds: working ? 600 : 300),
              curve: Curves.easeOut,
              builder: (context, value, _) => FractionallySizedBox(
                heightFactor: value,
                widthFactor: 1,
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
