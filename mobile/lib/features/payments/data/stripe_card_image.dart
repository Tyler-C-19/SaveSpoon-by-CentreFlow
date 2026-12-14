import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

// The brand of a card Stripe describes only with "···· 4444" and a picture: a
// card typed in fresh, or one Stripe remembers on the phone that isn't saved to
// the customer, so these show the app's own logo too. Stripe's picture is its
// brand mark in white, drawn for its dark card tiles, so the app reads the
// mark's shape instead of showing it. Measured on a test phone: Mastercard's
// two circles are about 1.6 times as wide as tall and 80% filled, with empty
// corners; the Visa wordmark is about 3.1 times as wide as tall and half
// filled. Anything else (Amex's box, other brands, a changed picture) reads as
// unknown and gets the plain card icon, never a guess.

// Stripe's picture as PNG bytes. Android sends its base64 with line breaks,
// sometimes as a data URL.
Uint8List? stripeImageBytes(String? image) {
  if (image == null || image.isEmpty) return null;
  var data = image;
  final comma = data.indexOf(',');
  if (data.startsWith('data:') && comma >= 0) data = data.substring(comma + 1);
  data = data.replaceAll(RegExp(r'\s'), '');
  try {
    return base64Decode(base64.normalize(data));
  } on FormatException {
    return null;
  }
}

// The brand ("mastercard", "visa", "unionpay", ...) or null, from the
// picture's pixels (RGBA, row by row).
String? brandFromPixels(Uint8List rgba, int width, int height) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return null;
  }
  bool on(int x, int y) => rgba[(y * width + x) * 4 + 3] > 128;
  var left = width, right = -1, top = height, bottom = -1, filled = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (!on(x, y)) continue;
      filled++;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  if (right < 0) return null;
  final boxWidth = right - left + 1;
  final boxHeight = bottom - top + 1;
  final aspect = boxWidth / boxHeight;
  final fill = filled / (boxWidth * boxHeight);

  // How much of the four corners (each a tenth of the box) is filled.
  final cornerWidth = (boxWidth / 10).ceil();
  final cornerHeight = (boxHeight / 10).ceil();
  var corner = 0, cornerTotal = 0;
  for (final (startX, startY) in [
    (left, top),
    (right - cornerWidth + 1, top),
    (left, bottom - cornerHeight + 1),
    (right - cornerWidth + 1, bottom - cornerHeight + 1),
  ]) {
    for (var y = startY; y < startY + cornerHeight; y++) {
      for (var x = startX; x < startX + cornerWidth; x++) {
        cornerTotal++;
        if (on(x, y)) corner++;
      }
    }
  }
  final cornerFill = corner / cornerTotal;

  // Limits kept tight around the measured shapes (light mode,
  // every card the same each time): Mastercard 1.62 / 0.80 / corners 0,
  // Visa 3.10 / 0.51. The nearest other brands: UnionPay 1.61 / 0.72 /
  // corners 0.47, JCB 1.33 / 0.75 / 0.79, Diners 1.15 / 0.37 / 0, Amex
  // 0.99 / 0.76 / 1.00, Discover 6.00 / 0.52. Each of those fails at least
  // two of the tests below.
  if (aspect >= 1.5 &&
      aspect <= 1.75 &&
      fill >= 0.76 &&
      fill <= 0.85 &&
      cornerFill < 0.1) {
    return 'mastercard';
  }
  if (aspect >= 2.8 && aspect <= 3.4 && fill >= 0.45 && fill <= 0.58) {
    return 'visa';
  }
  // The other brands, so UnionPay shows by name and the brands
  // Stripe refuses are stopped before Pay. Each range sits around the one
  // measured shape (UnionPay 1.61 / 0.72 / 0.47, JCB 1.33 / 0.75 / 0.79,
  // Amex 0.99 / 0.76 / 1.00, Diners 1.15 / 0.37 / 0, Discover 6.00 / 0.52).
  if (aspect >= 1.5 &&
      aspect <= 1.72 &&
      fill >= 0.68 &&
      fill <= 0.75 &&
      cornerFill >= 0.4 &&
      cornerFill <= 0.55) {
    return 'unionpay';
  }
  if (aspect >= 1.25 && aspect <= 1.42 && fill >= 0.71 && cornerFill >= 0.7) {
    return 'jcb';
  }
  if (aspect >= 0.9 && aspect <= 1.1 && fill >= 0.7 && cornerFill >= 0.9) {
    return 'amex';
  }
  if (aspect >= 1.05 &&
      aspect <= 1.25 &&
      fill >= 0.32 &&
      fill <= 0.42 &&
      cornerFill < 0.1) {
    return 'diners';
  }
  if (aspect >= 5.5 && aspect <= 6.5 && fill >= 0.47 && fill <= 0.58) {
    return 'discover';
  }
  return null;
}

// Decodes Stripe's picture and reads its brand; null if it can't tell.
Future<String?> brandFromStripeImage(String? image) async {
  final bytes = stripeImageBytes(image);
  if (bytes == null) return null;
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final picture = frame.image;
    final data = await picture.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = picture.width;
    final height = picture.height;
    picture.dispose();
    codec.dispose();
    if (data == null) return null;
    return brandFromPixels(data.buffer.asUint8List(), width, height);
  } on Object {
    return null;
  }
}
