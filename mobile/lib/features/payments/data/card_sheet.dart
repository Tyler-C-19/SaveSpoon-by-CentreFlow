import 'dart:ui' show Color;

import 'package:flutter_stripe/flutter_stripe.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/payment.dart';

// The Stripe test-mode publishable key, passed with
// --dart-define=STRIPE_PUBLISHABLE_KEY=pk_test_... (the Payments launchers read
// it from backend/.env). Without it the app offers Pay at Pickup only.
const String stripePublishableKey = String.fromEnvironment(
  'STRIPE_PUBLISHABLE_KEY',
);

enum CardSheetOutcome { completed, cancelled, failed }

class CardSheetResult {
  const CardSheetResult(this.outcome, {this.message, this.card});

  final CardSheetOutcome outcome;
  final String? message;
  // The card picked in the sheet, when one was.
  final ChosenCard? card;
}

// The card the customer will pay with, as Stripe describes it: its label
// ("•••• 4242") and its brand image (base64 PNG), shown with the app's own
// Pay button.
class ChosenCard {
  const ChosenCard({required this.label, this.image, this.brand});

  final String label;
  final String? image;
  // "visa", from Stripe's label or the matching saved card, so the
  // app shows the brand's own logo.
  final String? brand;

  // The label's last 4 digits, wherever they are: Stripe's label can end in
  // characters that aren't spaces.
  String? get last4 {
    final groups = RegExp(r'\d{4}').allMatches(label);
    return groups.isEmpty ? null : groups.last.group(0);
  }

  // The brand named in Stripe's label, e.g. "Visa •••• 4242".
  String? get labelBrand {
    final words = label.toLowerCase();
    if (words.contains('visa')) return 'visa';
    if (words.contains('mastercard')) return 'mastercard';
    if (words.contains('amex') || words.contains('american express')) {
      return 'amex';
    }
    if (words.contains('unionpay')) return 'unionpay';
    if (words.contains('discover')) return 'discover';
    if (words.contains('jcb')) return 'jcb';
    if (words.contains('diners')) return 'diners';
    return null;
  }

  ChosenCard withBrand(String? value) =>
      ChosenCard(label: label, image: image, brand: value);
}

// Stripe's Android SDK sometimes fails to turn the chosen card's picture into
// an image ("Failed to process payment option image"). Nothing has been
// charged then, so [again] runs up to [tries] times in all; if it still fails
// it is a plain failure, never a refused card.
const String _cardPictureError = 'Failed to process payment option image';

Future<CardSheetResult> retryCardPicture(
  Future<CardSheetResult> Function() first, {
  required Future<CardSheetResult> Function() again,
  int tries = 3,
}) async {
  bool pictureFailed(CardSheetResult result) =>
      result.outcome == CardSheetOutcome.failed &&
      (result.message?.startsWith(_cardPictureError) ?? false);
  var result = await first();
  for (var i = 1; i < tries && pictureFailed(result); i++) {
    result = await again();
  }
  return pictureFailed(result)
      ? const CardSheetResult(CardSheetOutcome.failed)
      : result;
}

// Shows Stripe's payment sheet for a PaymentIntent, or in setup mode to save a
// card without paying. Tests use a fake.
//
// The sheet only picks or takes the card (its button reads Continue), [present]
// completing once one is chosen; [confirm] then charges it, so a refused card
// closes the sheet and comes back to the app at once. Nothing is charged until
// the app's own Pay button is tapped, and a saved card is used without opening
// the sheet at all unless [pick] (Change Card) asks for it.
abstract class CardSheet {
  Future<CardSheetResult> present(PaymentStart start, {bool pick = false});

  // Charges the card chosen in [present]: completed once paid, failed with
  // Stripe's words when the card was refused.
  Future<CardSheetResult> confirm();

  Future<CardSheetResult> presentSetup(CardSetup setup);
}

// The same look for paying and for adding a card: Malaysia, no address form,
// no Link.
const BillingDetails _malaysia = BillingDetails(
  address: Address(
    city: null,
    country: 'MY',
    line1: null,
    line2: null,
    postalCode: null,
    state: null,
  ),
);
const BillingDetailsCollectionConfiguration _noAddress =
    BillingDetailsCollectionConfiguration(
      address: AddressCollectionMode.never,
      attachDefaultsToPaymentMethod: true,
    );
const LinkDisplayParams _noLink = LinkDisplayParams(
  linkDisplay: LinkDisplay.never,
);
// Light like the app, set colour by colour (the light style alone doesn't take
// on Android, so the sheet stays dark).
// Only Visa, Mastercard and UnionPay are taken. Stripe's sheet groups UnionPay
// with Discover, JCB and Diners Club ("discover"), so the sheet blocks American
// Express and every other brand, and the Pay panel stops the other three
// (cardBrandRefused). Stripe's account declines them too.
const CardBrandAcceptance _acceptedBrands = CardBrandAcceptance.allowed(
  brands: [
    CardBrandCategory.visa,
    CardBrandCategory.mastercard,
    CardBrandCategory.discover,
  ],
);

const PaymentSheetAppearance _appearance = PaymentSheetAppearance(
  colors: PaymentSheetAppearanceColors(
    primary: AppColors.primary,
    background: AppColors.page,
    componentBackground: AppColors.page,
    componentBorder: Color(0xFFD0D5DD),
    componentDivider: Color(0xFFE4E7EC),
    componentText: Color(0xFF101828),
    primaryText: Color(0xFF101828),
    secondaryText: AppColors.textMuted,
    placeholderText: Color(0xFF98A2B3),
    icon: AppColors.textMuted,
    error: Color(0xFFB42318),
  ),
);

Future<CardSheetResult> _show(Future<void> Function() open) =>
    _stripe(() async {
      await open();
      await Stripe.instance.presentPaymentSheet();
    });

Future<CardSheetResult> _stripe(Future<void> Function() run) =>
    _stripeOption(() async {
      await run();
      return null;
    }, needsCard: false);

// [needsCard]: completed only with a card chosen; none means it was closed.
Future<CardSheetResult> _stripeOption(
  Future<PaymentSheetPaymentOption?> Function() run, {
  bool needsCard = true,
}) async {
  try {
    final option = await run();
    if (!needsCard) return const CardSheetResult(CardSheetOutcome.completed);
    if (option == null) {
      return const CardSheetResult(CardSheetOutcome.cancelled);
    }
    return CardSheetResult(
      CardSheetOutcome.completed,
      card: ChosenCard(label: option.label, image: option.image),
    );
  } on StripeException catch (e) {
    if (e.error.code == FailureCode.Canceled) {
      return const CardSheetResult(CardSheetOutcome.cancelled);
    }
    return CardSheetResult(
      CardSheetOutcome.failed,
      message: e.error.localizedMessage ?? e.error.message,
    );
  } on StripeConfigException catch (e) {
    return CardSheetResult(CardSheetOutcome.failed, message: e.message);
  } catch (e) {
    // Any other way out of the sheet still cancels the payment.
    return const CardSheetResult(CardSheetOutcome.failed);
  }
}

// The card details go straight from the sheet to Stripe; the app and our
// server never see them. The sheet's custom flow picks the card and
// the app charges it, so a declined card closes the sheet.
class StripeCardSheet implements CardSheet {
  const StripeCardSheet();

  @override
  Future<CardSheetResult> present(PaymentStart start, {bool pick = false}) {
    final saved = start.customerId != null && start.ephemeralKey != null;
    Future<PaymentSheetPaymentOption?> setUp() =>
        Stripe.instance.initPaymentSheet(
          paymentSheetParameters: SetupPaymentSheetParameters(
            customFlow: true,
            paymentIntentClientSecret: start.clientSecret,
            merchantDisplayName: 'SaveSpoon',
            // Saved cards: the sheet lists them and offers
            // "Save this card" for next time.
            customerId: saved ? start.customerId : null,
            customerEphemeralKeySecret: saved ? start.ephemeralKey : null,
            billingDetails: _malaysia,
            billingDetailsCollectionConfiguration: _noAddress,
            linkDisplayParams: _noLink,
            appearance: _appearance,
            cardBrandAcceptance: _acceptedBrands,
            // Light like the app (otherwise Stripe draws its sheet dark, so the
            // card image it hands back is white and vanishes on the Pay panel).
            // If the app ever gets a dark theme, revisit this.
            style: .light,
          ),
        );
    return retryCardPicture(
      () => _stripeOption(() async {
        final ready = await setUp();
        // A saved card is ready to pay with straight away (the wait
        // for the sheet, and its button-less card list, are skipped).
        if (ready != null && !pick) return ready;
        return Stripe.instance.presentPaymentSheet();
      }),
      // Setting the sheet up again gives the card already chosen, without
      // opening the sheet a second time.
      again: () => _stripeOption(setUp),
    );
  }

  @override
  Future<CardSheetResult> confirm() =>
      _stripe(Stripe.instance.confirmPaymentSheetPayment);

  // Setup mode saves the card to the customer without charging it.
  @override
  Future<CardSheetResult> presentSetup(CardSetup setup) => _show(
    () => Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        setupIntentClientSecret: setup.clientSecret,
        merchantDisplayName: 'SaveSpoon',
        customerId: setup.customerId,
        customerEphemeralKeySecret: setup.ephemeralKey,
        primaryButtonLabel: 'Save Card',
        billingDetails: _malaysia,
        billingDetailsCollectionConfiguration: _noAddress,
        linkDisplayParams: _noLink,
        appearance: _appearance,
        cardBrandAcceptance: _acceptedBrands,
        // Light like the app (otherwise Stripe draws its sheet dark, so the
        // card image it hands back is white and vanishes on the Pay panel).
        // If the app ever gets a dark theme, revisit this.
        style: .light,
      ),
    ),
  );
}
