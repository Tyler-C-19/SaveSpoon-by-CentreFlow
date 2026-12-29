// The pickup QR holds a link, so a phone camera opens the order in SaveSpoon,
// or savespoon.com/p/<code>, which says what the code is for, without it. Only the code is stored on the
// order: changing this one line changes every QR shown from then on.
// Android opens it in the app through App Links (docs/pickup-links.md).
const pickupLinkBase = 'https://savespoon.com/p/';

const pickupCodeLength = 6;

final _bareCode = RegExp(r'^[A-Za-z0-9]{6}$');

String pickupLink(String code) => '$pickupLinkBase$code';

// "K7MQ4P" -> "K7M Q4P", easier to read out and type.
String spacedPickupCode(String code) => code.length == pickupCodeLength
    ? '${code.substring(0, 3)} ${code.substring(3)}'
    : code;

// The code from a scanned QR or a typed code, or null if it isn't one.
// Used by the pickup scanner, which must never open the link: it only reads
// the code from the text, so scanning works even if savespoon.com is down.
// Any host is accepted, so older QRs keep working if the domain changes.
String? pickupCodeFromScan(String text) {
  final trimmed = text.trim();
  final typed = trimmed.replaceAll(RegExp(r'[\s-]'), '');
  if (_bareCode.hasMatch(typed)) return typed.toUpperCase();

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
    return null;
  }
  final parts = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if (parts.length != 2 || parts.first.toLowerCase() != 'p') return null;
  return _bareCode.hasMatch(parts.last) ? parts.last.toUpperCase() : null;
}
