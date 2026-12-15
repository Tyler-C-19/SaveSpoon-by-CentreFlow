import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Seller verification. Only a badge: a stall sells the same in every status.
enum VerificationStatus {
  waiting('waiting'),
  verified('verified'),
  rejected('rejected');

  const VerificationStatus(this.value);

  final String value;

  // A stall saved before verification existed has no status: it is waiting.
  static VerificationStatus from(Object? value) => VerificationStatus.values
      .firstWhere((status) => status.value == value, orElse: () => waiting);
}

// Reasons the vendor can fix by editing their stall details. For the others
// ("Not a campus food vendor", or a written reason) the app offers Re-verify
// if they think it's a mistake. Keep in step with the backend's
// verificationOptions.js.
const editableReasons = {
  'incomplete_details',
  'cannot_confirm_stall',
  'wrong_pin',
  'phone_not_working',
};

bool canFixByEditing(String? reasonCode) =>
    editableReasons.contains(reasonCode);

// What the Verification card says for each status: one short line on the
// card, and the full explanation in "What does this mean?".
class VerificationText {
  const VerificationText._();

  static const moreLabel = 'What does this mean?';

  static const verifiedTitle = 'Verified Vendor';
  static const verifiedShort =
      'Customers see a green badge next to your stall.';
  static const verifiedBody =
      "SaveSpoon checked your stall's name, pickup location and contact "
      'number. Customers see a green Verified badge next to your stall name.';
  static const verifiedLimits =
      "It isn't a check of food safety, hygiene, allergens or halal status. "
      'SaveSpoon can remove it if your details change, if your stall breaks '
      'the rules, or after reports about it are reviewed.';

  static const waitingTitle = 'Waiting for Verification';
  static const waitingShort =
      "We're checking your details. You may sell as usual.";
  static const waitingBody =
      "SaveSpoon checks each stall's name, pickup location and contact "
      "number. We'll notify you when it's done. You may sell as usual "
      'meanwhile.';

  static const rejectedTitle = 'Not Verified';
  static const rejectedShort = 'Update your details to be re-verified.';
  static const rejectedBody =
      'Update your stall name, pickup location or contact number in Vendor '
      'Details to be re-verified. If no changes are needed, for example '
      'because the issue has since been resolved, tap Re-verify to request '
      'another review. You may sell as usual meanwhile.';

  // For a reason editing can't fix.
  static const mistakeShort =
      'If you think this is a mistake, you can ask to be re-verified.';
  static const mistakeBody =
      "Editing your details won't change this reason. If you think it's a "
      'mistake, tap Re-verify and SaveSpoon will check your stall again. You '
      'may sell as usual meanwhile.';

  // Shown in every status's explanation.
  static const recheckNote =
      'Changing your stall name, pickup address, map pin or contact number '
      'means your stall is checked again.';

  static const editLabel = 'Edit Details';
  static const reverifyLabel = 'Re-verify';
  static const reverifyTitle = 'Ask to Be Re-verified?';
  static const reverifyBody =
      'SaveSpoon will check your stall again. You can ask once, then wait for '
      'the decision.';
  static const reverifyDone =
      'Your stall is back in the queue to be re-verified.';

  // What customers see when they tap the badge.
  static const customerTitle = 'Verified Vendor';
  static const customerBody =
      "SaveSpoon checked this stall's name, pickup location and contact "
      'number.';
  static const customerLimits =
      "This isn't a check of food safety, hygiene, allergens or halal status. "
      'Ask the vendor if you have an allergy or a dietary need.';

  // At the top of Vendor Details for a verified stall.
  static const reviewNote =
      'Your stall is verified. Changing its name, contact number, pickup '
      'address or pin removes the badge for a while, until SaveSpoon reviews '
      'the new details.';

  static const badgeChangeTitle = 'Confirm Change';
  static const badgeChangeBody =
      'Changing your stall name, contact number, pickup address or pin '
      'removes your Verified badge for a while, until SaveSpoon reviews the '
      'new details. You may sell as usual meanwhile.';
}

// Remembers on the phone which verification the vendor has already seen
// celebrated, so the animation plays once.
abstract class VerificationSeenStore {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureVerificationSeenStore implements VerificationSeenStore {
  const SecureVerificationSeenStore();

  static const _key = 'verified_celebrated';
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
}
