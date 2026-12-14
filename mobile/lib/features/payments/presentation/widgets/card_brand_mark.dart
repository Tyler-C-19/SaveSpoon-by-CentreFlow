import 'package:flutter/material.dart';

import '../../domain/payment.dart';

// The card brand's own logo, from the brands'
// official artwork: Visa's Brand Mark (Visa Brand Center) and the Mastercard
// Symbol (Mastercard Brand Center), used unaltered and only to show which
// card was used. Brands whose logos are only given to contracted merchants
// (American Express, JCB, UnionPay) and any other brand show the plain card
// icon, as does a logo that fails to load.
const Map<String, String> cardLogoAssets = {
  'visa': 'assets/cards/visa.png',
  'mastercard': 'assets/cards/mastercard.png',
};

// The trademark credit shown with the logos (Payment page) and in the README.
const String cardLogoCredit =
    'Visa and Mastercard names and logos are trademarks of their owners, '
    'shown only to identify the card brand.';

bool hasCardLogo(String? brand) => cardLogoAssets.containsKey(brand);

class CardBrandMark extends StatelessWidget {
  const CardBrandMark({
    super.key,
    required this.brand,
    this.height = 32,
    this.tight = false,
  });

  final String? brand;
  // 32 keeps the Mastercard Symbol at its smallest supplied size (45 px wide).
  final double height;
  // Only as wide as the logo, for use inside a line of text.
  final bool tight;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      Icons.credit_card,
      key: const ValueKey('card-brand-fallback'),
      size: height * 0.75,
      color: Theme.of(context).colorScheme.primary,
    );
    final asset = cardLogoAssets[brand];
    final label = brandLabel(brand ?? 'card');
    if (tight) {
      return asset == null
          ? fallback
          : Image.asset(
              asset,
              key: ValueKey('card-brand-$brand'),
              height: height,
              fit: BoxFit.contain,
              semanticLabel: label,
              errorBuilder: (context, error, stack) => fallback,
            );
    }
    return SizedBox(
      height: height,
      width: height * 1.6,
      child: Center(
        child: asset == null
            ? fallback
            : Image.asset(
                asset,
                key: ValueKey('card-brand-$brand'),
                height: height,
                fit: BoxFit.contain,
                semanticLabel: label,
                errorBuilder: (context, error, stack) => fallback,
              ),
      ),
    );
  }
}

// The payment line with the card's logo in place of its name: "Paid · [VISA]
// •••• 4242". Without a logo (Pay at Pickup, older orders, Amex and other
// brands) it is the plain line, "Paid · American Express •••• 0005" or "Paid ·
// Card Payment". Screen readers hear the whole line in words.
class PaymentMethodText extends StatelessWidget {
  const PaymentMethodText({
    super.key,
    required this.method,
    required this.status,
    this.cardBrand,
    this.cardLast4,
    this.style,
    this.textAlign,
    this.maxLines,
    this.logoHeight = 20,
    this.showStatus = true,
  });

  final String? method;
  final String? status;
  final String? cardBrand;
  final String? cardLast4;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final double logoHeight;
  // False: only the card, "[VISA] •••• 4242", for Order Details where the
  // status has its own field.
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final words = paymentMethodLine(
      method,
      status,
      cardBrand: cardBrand,
      cardLast4: cardLast4,
    );
    final last4 = cardLast4;
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    if (method != PaymentMethod.card.value ||
        !hasCardLogo(cardBrand) ||
        last4 == null ||
        last4.isEmpty) {
      final cardOnly = !showStatus && method == PaymentMethod.card.value;
      final text = cardOnly ? cardLabel(cardBrand, last4) : words;
      return Text(
        keepCardDigits(text),
        semanticsLabel: text,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    final prefix = status == 'payment_failed' || !showStatus
        ? ''
        : '${paymentLabel(method, status)} · ';
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: prefix),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: CardBrandMark(
              brand: cardBrand,
              height: logoHeight,
              tight: true,
            ),
          ),
          TextSpan(text: ' ••••\u00A0$last4'),
        ],
      ),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      semanticsLabel: words,
    );
  }
}

// "•••• 4242" never splits across lines ("Paid · UnionPay ••••" would break
// before its digits on Order Placed); the line can still wrap before the dots.
String keepCardDigits(String line) => line.replaceAll('•••• ', '••••\u00A0');
