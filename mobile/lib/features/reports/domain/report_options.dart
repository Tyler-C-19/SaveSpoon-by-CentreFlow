// What can be reported and the reasons for each. The codes match the backend's
// reportOptions.js; keep the two in step.
enum ReportType {
  listing('listing', 'Report Listing', 'What is wrong with this listing?'),
  listingPhoto(
    'listing_photo',
    'Report Photo',
    'What is wrong with this photo?',
  ),
  vendor('vendor', 'Report Stall', 'What happened with this stall?'),
  user('user', 'Report Customer', 'What happened with this customer?');

  const ReportType(this.apiName, this.title, this.question);

  final String apiName;
  final String title;
  final String question;

  // The confirmation if the server sends none.
  String get sentMessage => switch (this) {
    ReportType.listing => 'Listing report sent.',
    ReportType.listingPhoto => 'Photo report sent.',
    ReportType.vendor => 'Stall report sent.',
    ReportType.user => 'Customer report sent.',
  };

  List<ReportReason> get reasons => switch (this) {
    ReportType.listing => const [
      ReportReason('not_as_described', 'Not as described'),
      ReportReason('unsafe_food', 'Unsafe or spoiled food'),
      ReportReason(
        'allergen_halal_wrong',
        'Allergen or halal information wrong',
      ),
      ReportReason('price_quantity_wrong', 'Price or quantity wrong'),
      ReportReason.other,
    ],
    ReportType.listingPhoto => const [
      ReportReason('wrong_food', "Doesn't show this food"),
      ReportReason('offensive', 'Offensive or inappropriate'),
      ReportReason.other,
    ],
    ReportType.vendor => const [
      ReportReason('closed_at_pickup', 'Stall was closed during pickup time'),
      ReportReason('rude_unsafe', 'Rude or unsafe'),
      ReportReason('fake_stall', 'Fake stall'),
      ReportReason('wrong_location', 'Wrong pickup location'),
      ReportReason.other,
    ],
    ReportType.user => const [
      ReportReason('did_not_collect', "Didn't collect"),
      ReportReason('rude_abusive', 'Rude or abusive'),
      ReportReason('fake_orders', 'Fake orders'),
      ReportReason.other,
    ],
  };
}

class ReportReason {
  const ReportReason(this.code, this.label);

  static const ReportReason other = ReportReason('other', 'Other');

  final String code;
  final String label;

  bool get needsDetails => code == other.code;
}

// The line under the sheet's title: the item and its stall, or just one.
String? reportSubject(String? title, String? stallName) {
  final parts = [
    for (final part in [title, stallName])
      if (part != null && part.trim().isNotEmpty) part.trim(),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

abstract final class ReportLimits {
  static const int detailsMax = 500;
}

// The codes the server sends with a 409 and a 429.
abstract final class ReportCodes {
  static const String alreadyReported = 'ALREADY_REPORTED';
  static const String limit = 'REPORT_LIMIT';
}
